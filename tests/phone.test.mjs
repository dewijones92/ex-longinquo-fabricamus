import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { afterEach, beforeEach, test } from "node:test";

const script = (name) => new URL(`../container/${name}`, import.meta.url).pathname;
let outbox;

beforeEach(() => {
  outbox = mkdtempSync(join(tmpdir(), "phone-"));
});
afterEach(() => {
  rmSync(outbox, { recursive: true });
});

function run(name, input, quiet = "0", args = []) {
  const env = { ...process.env, PHONE_OUTBOX: outbox, PHONE_QUIET_SECONDS: quiet };
  const result = spawnSync(process.execPath, [script(name), ...args], { input, env, encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  return result.stdout;
}

const tell = (event, quiet) => run("tell-phone.mjs", JSON.stringify(event), quiet);
const waiting = () =>
  run("drain-phone-outbox.mjs", "")
    .split("\n")
    .filter(Boolean)
    .map((line) => line.split("\t"));
const sent = (names) => run("drain-phone-outbox.mjs", "", "0", ["--sent", names]);
const drain = () => waiting().map(([names, text]) => (sent(names), text));

const claude = { session_id: "s1", cwd: "/home/dewi/code/piano" };
const agy = { conversationId: "c1", rootConversationId: "c1", cwd: "/home/dewi/code/totum" };
const agyStop = { ...agy, hookEventName: "Stop", fullyIdle: true, terminationReason: "COMPLETED", lastUserInput: "Fix the lint" };

test("a finished Claude turn says what was asked, once", () => {
  tell({ ...claude, hook_event_name: "UserPromptSubmit", prompt: "Fix the tests" });
  tell({ ...claude, hook_event_name: "Stop" });
  assert.deepEqual(drain(), ["🤖 Claude ✅ finished after 0 min in piano: Fix the tests"]);
  assert.deepEqual(drain(), []);
});

test("a quick turn, and one with work still in the background, stay quiet", () => {
  tell({ ...claude, hook_event_name: "UserPromptSubmit", prompt: "Hi" });
  tell({ ...claude, hook_event_name: "Stop", background_tasks: [{ id: 1 }] });
  assert.deepEqual(drain(), []);
  tell({ ...claude, hook_event_name: "Stop" }, "60");
  assert.deepEqual(drain(), []);
});

test("a message stays until it is marked as sent", () => {
  tell({ ...claude, hook_event_name: "StopFailure" });
  const [[names, text]] = waiting();
  assert.deepEqual(waiting(), [[names, text]]);
  sent(names);
  assert.deepEqual(waiting(), []);
});

test("something unreadable does not block the messages after it", () => {
  mkdirSync(join(outbox, "0.txt"));
  tell({ ...claude, hook_event_name: "StopFailure" });
  assert.equal(drain().length, 1);
  assert.match(readdirSync(outbox).join(), /^[\w-]+\.unreadable$/);
});

test("a named pipe does not hold up the messages after it", () => {
  assert.equal(spawnSync("mkfifo", [join(outbox, "0.txt")]).status, 0);
  tell({ ...claude, hook_event_name: "StopFailure" });
  assert.equal(drain().length, 1);
});

test("a damaged start time is replaced", () => {
  const started = join(outbox, "started", "s1");
  mkdirSync(join(outbox, "started"));
  for (const damaged of ["", "null", "{}"]) {
    writeFileSync(started, damaged);
    tell({ ...claude, hook_event_name: "UserPromptSubmit", prompt: "<task-notification>x</task-notification>" });
    assert.ok(JSON.parse(readFileSync(started, "utf8")).at > 0);
  }
});

test("a file with an unusual name or no real text cannot be sent for ever", () => {
  writeFileSync(join(outbox, "a,b.txt"), "Again and again");
  writeFileSync(join(outbox, "c\td.txt"), "Again and again");
  writeFileSync(join(outbox, `${"long ".repeat(49)}.txt`), "Again and again");
  writeFileSync(join(outbox, "e.txt"), "\0\u0007\n");
  assert.deepEqual(waiting(), []);
  assert.equal(readdirSync(outbox).filter((name) => /^[\w-]+\.unreadable$/.test(name)).length, 3);
  assert.equal(readdirSync(outbox).length, 3);
});

test("background work that ends does not restart the clock or replace what was asked", () => {
  const ended = "<task-notification> <task-id>b1</task-id> done </task-notification>";
  tell({ ...claude, hook_event_name: "UserPromptSubmit", prompt: "Run the swarm" });
  const started = join(outbox, "started", claude.session_id);
  writeFileSync(started, JSON.stringify({ ...JSON.parse(readFileSync(started, "utf8")), at: Date.now() - 300000 }));
  tell({ ...claude, hook_event_name: "Stop", background_tasks: [{ id: "b1" }] });
  tell({ ...claude, hook_event_name: "UserPromptSubmit", prompt: ended });
  tell({ ...claude, hook_event_name: "Stop" });
  assert.deepEqual(drain(), ["🤖 Claude ✅ finished after 5 min in piano: Run the swarm"]);
  tell({ ...claude, hook_event_name: "UserPromptSubmit", prompt: ended });
  tell({ ...claude, hook_event_name: "Stop" });
  assert.deepEqual(drain(), ["🤖 Claude ✅ finished after 0 min in piano"]);
  tell({ ...claude, hook_event_name: "UserPromptSubmit", prompt: `${ended} Explain this` });
  tell({ ...claude, hook_event_name: "Stop" });
  assert.match(drain()[0], /Explain this$/);
});

test("an error and a question always reach the phone", () => {
  tell({ ...claude, hook_event_name: "StopFailure" }, "60");
  tell({ ...claude, hook_event_name: "Notification", message: "Claude needs permission to use Bash" }, "60");
  assert.deepEqual(drain(), [
    "🤖 Claude ❌ stopped with an error in piano",
    "🙋 Claude needs you in piano: Claude needs permission to use Bash",
  ]);
});

test("Antigravity gets its empty answer, and T3's own instructions are left out", () => {
  const asked = "T3 rules here <user_request>Count the files</user_request> more rules";
  assert.equal(tell({ ...agy, hookEventName: "PreInvocation", invocationNum: 0, lastUserInput: asked }).trim(), "{}");
  assert.equal(tell({ ...agyStop, lastUserInput: asked }).trim(), "{}");
  assert.deepEqual(drain(), ["🤖 Antigravity ✅ finished after 0 min in totum: Count the files"]);
});

test("swarm helpers, unfinished stops and cancelled turns stay quiet", () => {
  tell({ ...agyStop, conversationId: "helper" });
  tell({ ...agyStop, fullyIdle: false });
  tell({ ...agyStop, terminationReason: "USER_CANCELED" });
  assert.deepEqual(drain(), []);
});

test("text that is not JSON does nothing", () => {
  assert.equal(run("tell-phone.mjs", "nonsense"), "");
  assert.deepEqual(readdirSync(outbox), []);
});

test("a flood is cut to ten and a summary, and each message stays one short line", () => {
  for (let n = 10; n < 25; n += 1) writeFileSync(join(outbox, `${n}.txt`), `message ${n}\nsecond line ${"x".repeat(600)}\n`);
  const lines = drain();
  assert.equal(lines.length, 11);
  assert.ok(lines[0].startsWith("message 10 second line"));
  assert.equal([...lines[0]].length, 400);
  assert.equal(lines[10], "🤖 and 5 more, see T3");
});

test("a project cannot move Claude to a paid key or another provider", () => {
  const settings = JSON.parse(readFileSync(new URL("../agents/claude-managed-settings.json", import.meta.url), "utf8"));
  assert.equal(settings.forceLoginMethod, "claudeai");
  for (const provider of ["BEDROCK", "VERTEX", "FOUNDRY", "MANTLE", "ANTHROPIC_AWS", "ANTHROPIC_GOOGLE_CLOUD", "GATEWAY"]) assert.equal(settings.env[`CLAUDE_CODE_USE_${provider}`], "");
  for (const route of ["BASE_URL", "CUSTOM_HEADERS", "UNIX_SOCKET"]) assert.equal(settings.env[`ANTHROPIC_${route}`], "");
  for (const account of ["PROFILE", "CONFIG_DIR", "FEDERATION_RULE_ID", "ORGANIZATION_ID"])
    assert.equal(settings.env[`ANTHROPIC_${account}`], "");
});

test("Claude does not download the skills and plugins of the account it is signed in to", () => {
  const settings = JSON.parse(readFileSync(new URL("../agents/claude-managed-settings.json", import.meta.url), "utf8"));
  assert.equal(settings.syncClaudeAiSkills, false);
  assert.equal(settings.syncClaudeAiPlugins, false);
});

test("both hook files call the scripts that ship in the image", () => {
  for (const name of ["claude-managed-settings.json", "antigravity-hooks.json"]) {
    const text = readFileSync(new URL(`../agents/${name}`, import.meta.url), "utf8");
    const commands = [...text.matchAll(/"command": "(node [^"]+)"/g)].map((match) => match[1]);
    assert.ok(commands.length > 0);
    assert.deepEqual([...new Set(commands)].sort(), ["node /opt/ex-longinquo/bin/no-builds.mjs", "node /opt/ex-longinquo/bin/tell-phone.mjs"]);
  }
});
