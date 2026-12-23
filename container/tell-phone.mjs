import { mkdirSync, readFileSync, renameSync, rmSync, writeFileSync } from "node:fs";
import { basename, join } from "node:path";

const HOME = process.env.HOME ?? "/home/dewi";
const OUTBOX = process.env.PHONE_OUTBOX ?? join(HOME, ".phone-outbox");
const QUIET_SECONDS = Number(process.env.PHONE_QUIET_SECONDS ?? 60);
const MAX_WORDS = 140;

function readInput() {
  try {
    return JSON.parse(readFileSync(0, "utf8"));
  } catch {
    return {};
  }
}

function shortened(text) {
  const request = /<(\w*request)>([\s\S]*?)<\/\1>/i.exec(text ?? "")?.[2] ?? text ?? "";
  const line = request.replace(/\s+/g, " ").trim();
  return line.length > MAX_WORDS ? `${line.slice(0, MAX_WORDS)}…` : line;
}

function startedFile(id) {
  return join(OUTBOX, "started", String(id).replace(/[^\w-]/g, "_"));
}

function noteStart(id, asked) {
  mkdirSync(join(OUTBOX, "started"), { recursive: true });
  writeFileSync(startedFile(id), JSON.stringify({ at: Date.now(), asked: shortened(asked) }));
}

function readStart(id) {
  try {
    const start = JSON.parse(readFileSync(startedFile(id), "utf8"));
    return Number.isFinite(start?.at) ? start : null;
  } catch {
    return null;
  }
}

function takeStart(id) {
  const start = readStart(id);
  rmSync(startedFile(id), { force: true });
  return start;
}

function send(text) {
  mkdirSync(OUTBOX, { recursive: true });
  const name = `${String(Date.now())}-${String(process.pid)}`;
  writeFileSync(join(OUTBOX, `${name}.part`), `${text}\n`);
  renameSync(join(OUTBOX, `${name}.part`), join(OUTBOX, `${name}.txt`));
}

function duration(milliseconds) {
  const minutes = Math.round(milliseconds / 60000);
  return minutes < 60 ? `${String(minutes)} min` : `${String(Math.floor(minutes / 60))} h ${String(minutes % 60)} min`;
}

function finished(who, id, project, { asked = "", failed = false } = {}) {
  const start = takeStart(id);
  const took = start ? Date.now() - start.at : 0;
  if (!failed && took < QUIET_SECONDS * 1000) return;
  const what = shortened(asked) || start?.asked || "";
  const outcome = failed ? "❌ stopped with an error" : `✅ finished after ${duration(took)}`;
  send(`🤖 ${who} ${outcome} in ${basename(project ?? "") || "a thread"}${what ? `: ${what}` : ""}`);
}

function claude(input) {
  const id = input.session_id;
  if (input.hook_event_name === "UserPromptSubmit") {
    const fromBackground = /^\s*<task-notification>[\s\S]*<\/task-notification>\s*$/.test(input.prompt ?? "");
    if (!fromBackground) noteStart(id, input.prompt);
    else if (!readStart(id)) noteStart(id, "");
  }
  else if (input.hook_event_name === "Stop" && !input.background_tasks?.length) finished("Claude", id, input.cwd);
  else if (input.hook_event_name === "StopFailure") finished("Claude", id, input.cwd, { failed: true });
  else if (input.hook_event_name === "Notification")
    send(`🙋 Claude needs you in ${basename(input.cwd ?? "") || "a thread"}: ${shortened(input.message)}`);
}

function antigravity(input) {
  const id = input.conversationId;
  if (input.rootConversationId && input.rootConversationId !== id) return;
  if (input.hookEventName === "PreInvocation") {
    if (!input.invocationNum && input.lastUserInput) noteStart(id, input.lastUserInput);
  } else if (input.hookEventName === "Stop" && input.fullyIdle && input.terminationReason !== "USER_CANCELED")
    finished("Antigravity", id, input.cwd, {
      asked: input.lastUserInput,
      failed: input.terminationReason === "ERROR",
    });
}

const input = readInput();
try {
  if (input.hook_event_name) claude(input);
  else if (input.hookEventName) antigravity(input);
} catch (error) {
  console.error(`dewidebug tell-phone: ${error.message}`);
}
if (input.hookEventName) console.log("{}");
