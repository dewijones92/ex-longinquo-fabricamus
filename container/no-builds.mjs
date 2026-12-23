import { readFileSync } from "node:fs";

const REASON =
  "🚫 No builds, tests or linting on this Raspberry Pi: it is too slow. Push your branch and let GitHub Actions do it, then read the result with `gh pr checks` and `gh run view --log-failed`.";

const TOOLS =
  "gradlew?|vitest|jest|mocha|eslint|tsc|prettier|biome|playwright|vite|webpack|turbo|pytest|ruff|mypy|preflight\\.py|flutter|dart|make|cmake|cargo|go|detekt|ktlint|shellcheck|hadolint|actionlint";
const PATH = "(?:[\\w.~$/-]*/)?";
const TOOL = new RegExp(`^${PATH}(?:${TOOLS})(?=\\s|$)`);
const TOOL_ANYWHERE = new RegExp(`(?:^|\\s)${PATH}(?:${TOOLS})(?=[\\s@]|$)`);
const PACKAGE_MANAGER = /^(?:npm|pnpm|yarn)(?=\s|$)/;
const LIGHT = /^\w+\s+(?:view|info|show|outdated|ls|list|why|audit(?!\s(?:.*\s)?fix(?:\s|$))|config|pkg|root|prefix|whoami|search|ping|help|-v|--version|--help)(?=\s|$)/;
const ONLY_LOCKFILE = /\s--(?:package-lock-only|lockfile-only)(?=\s|$)/;
const RUNNER = new RegExp(`^${PATH}(?:npx|bunx|node|python[\\d.]*)(?=\\s|$)`);
const NODE_TESTS = /^\S*node\s(?:.*\s)?--test(?=\s|$)/;
const PYTHON_TESTS = /\s-m\s+unittest(?=\s|$)/;
const BEFORE = /^(?:[{!]|(?:if|elif|while|until|do|then|else|time|nohup|exec|command|env|sudo)(?=\s)|timeout(?:\s+-\S+)*\s+[\d.]+[smhd]?(?=\s)|[A-Za-z_]\w*=\S*(?=\s))\s*/;
const QUOTED = /'[^']*'|"(?:\\[\s\S]|[^"\\])*"/g;
const SHELL_SCRIPT_NEXT = /(?:^|[\s;|&(/])(?:ba|z)?sh\s+(?:--?[\w-]+\s+(?:pipefail\s+)?)*-\w*c\s+$/;

function readInput() {
  try {
    return JSON.parse(readFileSync(0, "utf8"));
  } catch {
    return {};
  }
}

function withoutQuotes(text) {
  return text.replace(QUOTED, (quoted, start) => {
    const inside = quoted.slice(1, -1);
    if (SHELL_SCRIPT_NEXT.test(text.slice(0, start))) return `\n${withoutQuotes(inside)}\n`;
    const substitutions = quoted.startsWith('"') ? [...inside.matchAll(/\$\(([^)]*)\)/g)].map((match) => `\n${withoutQuotes(match[1])}\n`) : [];
    return `''${substitutions.join("")}`;
  });
}

function commandsIn(line) {
  return withoutQuotes(line.replace(/<<-?\s*(['"]?)(\w+)\1[\s\S]*?\n\s*\2(?=\n|$)/g, " "))
    .replace(/\\[\s\S]/g, " ")
    .replace(/(^|\s)#[^\n]*/g, "$1")
    .split(/[;\n()`]|&&|\|\|?|&(?!\d|>)/)
    .map((part) => {
      let command = part.trim();
      while (BEFORE.test(command)) command = command.replace(BEFORE, "");
      return command;
    });
}

function isBuild(command) {
  if (TOOL.test(command)) return true;
  if (PACKAGE_MANAGER.test(command)) return !LIGHT.test(command) && !ONLY_LOCKFILE.test(command) && (/\s/.test(command) || command === "yarn");
  if (!RUNNER.test(command)) return false;
  return NODE_TESTS.test(command) || PYTHON_TESTS.test(command) || TOOL_ANYWHERE.test(command);
}

const input = readInput();
const line = input.tool_input?.command ?? input.toolCall?.args?.CommandLine ?? "";
const refused = typeof line === "string" ? commandsIn(line).find(isBuild) : undefined;
if (refused) console.error(`dewidebug no-builds: refused ${refused.split(/\s+/).slice(0, 3).join(" ")}`);
if (input.hookEventName) console.log(JSON.stringify(refused ? { decision: "deny", reason: REASON } : {}));
else if (refused)
  console.log(JSON.stringify({ hookSpecificOutput: { hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: REASON } }));
