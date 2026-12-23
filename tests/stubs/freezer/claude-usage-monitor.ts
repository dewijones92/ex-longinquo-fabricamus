import { appendFileSync, existsSync, readFileSync } from "node:fs";
import { join } from "node:path";

const recordDir: string | undefined = process.env["STUB_RECORD_DIR"];
const modeFile: string | undefined = recordDir === undefined ? undefined : join(recordDir, "freezer-mode");
const mode: string =
  modeFile !== undefined && existsSync(modeFile) ? readFileSync(modeFile, "utf8").trim() : "done";
const asked: string = process.env["CLAUDE_USAGE_MONITOR_PAUSE_PERCENT"] ?? "99";

const keyNames = [
  "ANTHROPIC_API_KEY",
  "ANTHROPIC_AUTH_TOKEN",
  "CLAUDE_CODE_OAUTH_TOKEN",
  "GEMINI_API_KEY",
  "GOOGLE_API_KEY",
  "OPENAI_API_KEY",
];

function say(level: string, line: string): void {
  const clock = new Date().toISOString().slice(11, 19);
  process.stderr.write(`${clock} ${level.padEnd(5)} monitor ${line}\n`);
}

const hold: string | undefined = process.argv.find((argument) => argument.startsWith("--hold="));
if (recordDir !== undefined) appendFileSync(join(recordDir, "freezer-args"), `${process.argv.slice(2).join(" ")}\n`);
if (hold !== undefined) {
  await new Promise((resolve) => setTimeout(resolve, Number(hold.slice(7)) * 1_000));
  process.exit(0);
}

if (recordDir !== undefined) {
  const entry = {
    mode,
    pausePercent: process.env["CLAUDE_USAGE_MONITOR_PAUSE_PERCENT"] ?? null,
    pauseWhenBlind: process.env["CLAUDE_USAGE_MONITOR_PAUSE_WHEN_BLIND"] ?? null,
    cacheHome: process.env["XDG_CACHE_HOME"] ?? null,
    keys: keyNames.filter((name) => name in process.env),
  };
  appendFileSync(join(recordDir, "freezer-ticks.jsonl"), `${JSON.stringify(entry)}\n`);
}

const threshold: string = mode === "threshold-99" ? "99" : mode === "threshold-980" ? "980" : asked;
if (mode !== "no-threshold") {
  say("info", `tick.start monitor tick starting dryRun=false pid=${String(process.pid)} pauseThreshold=${threshold}`);
}

if (mode === "hang") {
  setInterval(() => undefined, 1_000);
} else if (mode === "crash") {
  throw new Error("stub freezer crashed");
} else if (mode === "crash-after-done") {
  say("info", "tick.done monitor tick complete highestPercent=12");
  process.exitCode = 3;
} else if (mode === "paused" || mode === "pause-failed") {
  say("warn", "kill.breach limit at or over kill threshold threshold=98");
  say("warn", `freeze.done Claude processes paused affected=0 cgroups=0 unchanged=1 fallback=0 failed=${mode === "paused" ? "0" : "1"} pids=[]`);
  say("info", "tick.done monitor tick complete highestPercent=99");
} else if (mode === "no-usage") {
  say("info", "tick.done monitor tick complete highestPercent=null");
} else if (mode === "released") {
  say("info", "thaw.done Claude processes released affected=1 cgroups=0 unchanged=0 fallback=1 failed=0 pids=[1]");
  say("error", "tick.skipped usage reading unavailable; tripwire and restore both idle error=token expired");
} else if (mode === "skipped") {
  say("error", "tick.skipped usage reading unavailable; tripwire and restore both idle error=not signed in");
} else if (mode !== "silent") {
  say("info", "tick.done monitor tick complete highestPercent=12");
}
