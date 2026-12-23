import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, readFileSync, readdirSync, rmSync, writeFileSync } from "node:fs";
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

function run(name, input, quiet = "0") {
  const env = { ...process.env, PHONE_OUTBOX: outbox, PHONE_QUIET_SECONDS: quiet };
  const result = spawnSync(process.execPath, [script(name)], { input, env, encoding: "utf8" });
  assert.equal(result.status, 0, result.stderr);
  return result.stdout;
}

const tell = (event, quiet) => run("tell-phone.mjs", JSON.stringify(event), quiet);
const drain = () => run("drain-phone-outbox.mjs", "").split("\n").filter(Boolean);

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

test("both hook files call the script that ships in the image", () => {
  for (const name of ["claude-managed-settings.json", "antigravity-hooks.json"]) {
    const text = readFileSync(new URL(`../agents/${name}`, import.meta.url), "utf8");
    const commands = [...text.matchAll(/"command": "(node [^"]+)"/g)].map((match) => match[1]);
    assert.ok(commands.length > 0);
    assert.deepEqual([...new Set(commands)], ["node /opt/ex-longinquo/bin/tell-phone.mjs"]);
  }
});
