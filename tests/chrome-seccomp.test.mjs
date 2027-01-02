import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import { test } from "node:test";

const NEWTIME = 0x00000080;
const NEWNS = 0x00020000;
const NEWCGROUP = 0x02000000;
const NEWUTS = 0x04000000;
const NEWIPC = 0x08000000;
const NEWUSER = 0x10000000;
const NEWPID = 0x20000000;
const NEWNET = 0x40000000;
const DOCKER_DEFAULT = "3e30a4b18c1cab37399d130ba2abfbaa15827f1db45c451253314c635f57907d";

const profile = JSON.parse(readFileSync(new URL("../host/chrome-seccomp.json", import.meta.url), "utf8"));
const isOurs = (rule) => rule.comment?.startsWith("Chrome sandbox: ") ?? false;
const ours = profile.syscalls.filter(isOurs);

const holds = {
  SCMP_CMP_EQ: (flags, arg) => flags === arg.value,
  SCMP_CMP_MASKED_EQ: (flags, arg) => (flags & arg.value) === arg.valueTwo,
};

function allows(name, flags) {
  return ours.some(
    (rule) =>
      rule.names.includes(name) &&
      (rule.args ?? []).every((arg) => holds[arg.op](flags, arg)),
  );
}

test("without the rules for Chrome's sandbox, the filter is Docker's own", () => {
  const rest = { ...profile, syscalls: profile.syscalls.filter((rule) => !isOurs(rule)) };
  assert.equal(createHash("sha256").update(JSON.stringify(rest)).digest("hex"), DOCKER_DEFAULT);
});

test("the filter adds only the calls that Chrome's sandbox makes", () => {
  assert.deepEqual(ours.flatMap((rule) => rule.names).sort(), ["chroot", "clone", "unshare"]);
  assert.ok(allows("clone", NEWUSER | NEWPID | NEWNET));
  assert.ok(allows("clone", NEWPID));
  assert.ok(allows("unshare", NEWUSER));
});

test("the filter still refuses new mount, cgroup, UTS, IPC and time namespaces", () => {
  for (const flag of [NEWNS, NEWCGROUP, NEWUTS, NEWIPC]) {
    assert.ok(!allows("clone", NEWUSER | flag));
    assert.ok(!allows("unshare", NEWUSER | flag));
  }
  for (const flag of [NEWPID, NEWNET, NEWTIME]) {
    assert.ok(!allows("unshare", NEWUSER | flag));
  }
});
