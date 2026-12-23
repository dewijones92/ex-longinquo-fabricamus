import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";

const read = (name) => readFileSync(new URL(`../${name}`, import.meta.url), "utf8");
const dockerfile = read("Dockerfile");
const renovate = JSON.parse(read("renovate.json"));

function matchesFor(depName) {
  const manager = renovate.customManagers.find((entry) => entry.depNameTemplate === depName);
  assert.ok(manager, `renovate.json has no custom manager for ${depName}`);
  const patterns = manager.managerFilePatterns.map((pattern) => new RegExp(pattern.slice(1, -1)));
  assert.ok(patterns.some((pattern) => pattern.test("Dockerfile")), `${depName} does not look at the Dockerfile`);
  return manager.matchStrings.flatMap((source) =>
    [...dockerfile.matchAll(new RegExp(source, "g"))].map((match) => ({ text: match[0], ...match.groups })),
  );
}

const exact = /^\d+\.\d+\.\d+$/;

for (const depName of ["pingdotgg/t3code", "@anthropic-ai/claude-code"]) {
  test(`Renovate reads exactly one pin for ${depName}`, () => {
    const found = matchesFor(depName);
    assert.equal(found.length, 1);
    assert.match(found[0].currentValue, exact);
  });
}

test("Renovate reads one Antigravity pin and checksum per architecture, at one version", () => {
  const found = matchesFor("google-antigravity/antigravity-cli");
  assert.equal(found.length, 2);
  assert.deepEqual(
    found.map((match) => /AGY_(X64|ARM64)_VERSION/.exec(match.text)?.[1]).sort(),
    ["ARM64", "X64"],
  );
  for (const match of found) {
    assert.match(match.currentValue, exact);
    assert.match(match.currentDigest, /^[a-f0-9]{64}$/);
  }
  assert.equal(found[0].currentValue, found[1].currentValue);
  assert.notEqual(found[0].currentDigest, found[1].currentDigest);
});

test("Renovate reads the freezer's commit once, and follows main", () => {
  const found = matchesFor("dewijones92/claude-tools");
  assert.equal(found.length, 1);
  assert.match(found[0].currentDigest, /^[a-f0-9]{40}$/);
  const manager = renovate.customManagers.find((entry) => entry.depNameTemplate === "dewijones92/claude-tools");
  assert.equal(manager.currentValueTemplate, "main");
});

test("every version pin in the Dockerfile is read by a custom manager", () => {
  const pins = [...dockerfile.matchAll(/^ARG (\w+_(?:VERSION|SHA))=/gm)].map((match) => match[1]);
  const covered = renovate.customManagers
    .flatMap((manager) => matchesFor(manager.depNameTemplate))
    .map((match) => /ARG (\w+_(?:VERSION|SHA))=/.exec(match.text)?.[1]);
  assert.deepEqual(covered.sort(), pins.sort());
});

test("the base image is pinned by digest, once", () => {
  const external = [...dockerfile.matchAll(/^FROM (\S+)/gm)]
    .map((match) => match[1])
    .filter((name) => name.includes(":"));
  assert.equal(external.length, 1);
  assert.match(external[0], /^node:\d+-\w+-slim@sha256:[a-f0-9]{64}$/);
});
