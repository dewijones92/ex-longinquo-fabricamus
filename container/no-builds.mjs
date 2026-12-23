import { readFileSync } from "node:fs";

const REASON =
  "🚫 No builds, tests or linting on this Raspberry Pi: it is too slow. Push your branch and let GitHub Actions do it, then read the result with `gh pr checks` and `gh run view --log-failed`.";

const TOOLS =
  "gradlew?|vitest|jest|mocha|eslint|tsc|prettier|biome|playwright|vite|webpack|turbo|pytest|ruff|mypy|preflight\\.py|flutter|dart|make|cmake|cargo|go|detekt|ktlint|shellcheck|hadolint|actionlint";
const PATH = "(?:[\\w.~$/-]*/)?";
const TOOL = new RegExp(`^${PATH}(?:${TOOLS})(?=\\s|$)`);
const TOOL_ANYWHERE = new RegExp(`(?:^|\\s)${PATH}(?:${TOOLS})(?=[\\s@]|$)`);
const PACKAGE_MANAGER = /^(?:npm|pnpm|yarn)(?=\s|$)/;
const ONLY_READS = /^\w+\s+(?:view|info|show|outdated|ls|list|why|audit|config|help|-v|--version|--help)(?=\s|$)/;
const ONLY_LOCKFILE = /\s--(?:package-lock-only|lockfile-only)(?=\s|$)/;
const RUNNER = /^(?:npx|bunx|node|python3?)(?=\s|$)/;
const BEFORE = /^(?:[({!]|(?:do|then|else|time|nohup|exec|command|env|sudo)(?=\s)|timeout(?:\s+-\S+)*\s+[\d.]+[smhd]?(?=\s)|[A-Za-z_]\w*=\S*(?=\s))\s*/;

function readInput() {
  try {
    return JSON.parse(readFileSync(0, "utf8"));
  } catch {
    return {};
  }
}

function commandsIn(line) {
  return line
    .replace(/<<-?\s*(['"]?)(\w+)\1[\s\S]*?\n\s*\2(?=\n|$)/g, " ")
    .replace(/'[^']*'|"(?:\\.|[^"\\])*"/g, "''")
    .split(/[;\n]|&&|\|\|?|&(?!\d|>)/)
    .map((part) => {
      let command = part.trim();
      while (BEFORE.test(command)) command = command.replace(BEFORE, "");
      return command;
    });
}

function isBuild(command) {
  if (TOOL.test(command)) return true;
  if (PACKAGE_MANAGER.test(command)) return !ONLY_READS.test(command) && !ONLY_LOCKFILE.test(command) && /\s/.test(command);
  if (!RUNNER.test(command)) return false;
  return /^node\s(?:.*\s)?--test(?=\s|$)/.test(command) || /\s-m\s+unittest(?=\s|$)/.test(command) || TOOL_ANYWHERE.test(command);
}

const input = readInput();
const line = input.tool_input?.command ?? input.toolCall?.args?.CommandLine ?? "";
const refused = typeof line === "string" ? commandsIn(line).find(isBuild) : undefined;
if (refused) console.error(`dewidebug no-builds: refused ${refused.split(/\s+/).slice(0, 3).join(" ")}`);
if (input.hookEventName) console.log(JSON.stringify(refused ? { decision: "deny", reason: REASON } : {}));
else if (refused)
  console.log(JSON.stringify({ hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: REASON } }));
