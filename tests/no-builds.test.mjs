import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const script = fileURLToPath(new URL("../container/no-builds.mjs", import.meta.url));

function run(input) {
  const { status, stdout } = spawnSync(process.execPath, [script], { input: typeof input === "string" ? input : JSON.stringify(input), encoding: "utf8" });
  assert.equal(status, 0);
  return stdout.trim() ? JSON.parse(stdout) : null;
}

const claude = (command) => run({ hook_event_name: "PreToolUse", tool_name: "Bash", tool_input: { command } })?.hookSpecificOutput;
const antigravity = (command) => run({ hookEventName: "PreToolUse", toolCall: { name: "run_command", args: { CommandLine: command, Cwd: "/home/dewi/code/make" } } });

const refused = [
  "./gradlew test",
  "cd app && ./gradlew :app:assembleDebug",
  "gradle build",
  "npm test",
  "npm ci",
  "npm run lint 2>&1 | tail -5",
  "CI=1 pnpm e2e",
  "pnpm quick",
  "yarn build",
  "npx vitest run",
  "npx --yes eslint .",
  "npx -p typescript tsc --noEmit",
  "node --test tests/*.test.mjs",
  "node ./node_modules/.bin/vitest run",
  "node_modules/.bin/eslint src",
  "timeout 60 npm test",
  "timeout --signal=KILL 5m pytest -q",
  "python3 -m pytest tests",
  "python3 tools/ci/preflight.py",
  "./tools/ci/preflight.py",
  "flutter analyze",
  "ruff check .",
  "make",
  "for d in a b; do npm test; done",
  "git add . ; (cd web && npm run build)",
  "git push\nnpm test",
  "if npm test; then echo ok; fi",
  "while ! npm test; do sleep 5; done",
  "out=$(npm test 2>&1)",
  'out="$(cd web && npm test 2>&1)"; echo "$out"',
  "echo `make`",
  "(cd app && make)",
  "(cd web && pytest)",
  "bash -lc 'npm test'",
  'sh -c "cd web && npm run lint"',
  "timeout 60 bash -c 'if make; then echo ok; fi'",
  "bash -euo pipefail -c 'npm test | tail -5'",
  "bash --login -c 'npm test'",
  "npm \\\n  test",
  ".venv/bin/python -m pytest tests",
  "/usr/bin/python3 -m unittest",
  "python3.11 -m pytest",
  "/usr/local/bin/node --test",
  "yarn",
  "cd web && yarn",
  "npm audit fix",
];

const allowed = [
  "git commit -m 'npm test passes now'",
  'git commit -m "fix: x\n\nnpm test && ./gradlew test were red"',
  "git commit -F - <<'EOF'\nfix: x\n\nnpm test\nEOF",
  "git push -u origin feat/x",
  "gh pr checks 87",
  "gh run view 1 --log-failed | grep -i eslint",
  "grep -rn 'npm test' docs",
  "rg gradlew",
  "cat app/build.gradle.kts",
  "ls node_modules/.bin/eslint",
  "sed -n 1,20p Makefile",
  "npm view vitest version",
  "npm --version",
  "npm install --package-lock-only",
  "pnpm install --lockfile-only",
  "node tools/pr-quality.mjs",
  "python3 scripts/make_index.py",
  "review-pr 87",
  "npm audit",
  "npm audit fix --package-lock-only",
  "npm pkg set scripts.lint='eslint .'",
  "npm whoami",
  "grep -rn foo\\|make docs",
  "git commit -m \"docs: say when bash -c 'npm test' is refused\"",
  "git commit -m 'fix: (npm test) no longer hangs'",
  "echo \"$(git log -1) make\"",
  "# Read the docs (make targets)\nsed -n 1,20p README.md",
  "count=\"$(grep -cE 'npm test|pnpm quick' README.md)\"",
  "",
];

test("builds, tests and linters are refused in Claude and Antigravity", () => {
  for (const command of refused) {
    assert.equal(claude(command)?.permissionDecision, "deny", command);
    assert.match(claude(command).permissionDecisionReason, /GitHub/);
    assert.equal(antigravity(command)?.decision, "deny", command);
    assert.match(antigravity(command).reason, /GitHub/);
  }
});

test("editing, reading, Git and lockfile updates are left alone", () => {
  for (const command of allowed) {
    assert.equal(claude(command), undefined, command);
    assert.deepEqual(antigravity(command), {}, command);
  }
});

test("input it does not understand never stops an agent", () => {
  assert.equal(run("not json"), null);
  assert.equal(run({ hook_event_name: "PreToolUse", tool_name: "Bash" }), null);
  assert.deepEqual(run({ hookEventName: "PreToolUse", toolCall: { name: "run_command" } }), {});
});

test("both agents ask it before every command", () => {
  const read = (name) => JSON.parse(readFileSync(new URL(`../agents/${name}`, import.meta.url), "utf8"));
  const hook = [{ type: "command", command: "node /opt/ex-longinquo/bin/no-builds.mjs", timeout: 10 }];
  assert.deepEqual(read("claude-managed-settings.json").hooks.PreToolUse, [{ matcher: "Bash", hooks: hook }]);
  assert.deepEqual(read("antigravity-hooks.json")["no-builds"].PreToolUse, [{ matcher: "run_command", hooks: hook }]);
});
