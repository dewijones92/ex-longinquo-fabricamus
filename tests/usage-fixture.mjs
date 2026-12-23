import { mkdirSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const percent = Number(process.argv[2]);
const kind = process.argv[3];
const ageMinutes = Number(process.argv[4]);
const at = (minutes) => new Date(Date.now() + minutes * 60_000).toISOString();
const claude = join(homedir(), ".claude");
const cache = join(homedir(), ".cache", "claude-usage");
mkdirSync(claude, { recursive: true });
mkdirSync(cache, { recursive: true });
writeFileSync(
  join(claude, ".credentials.json"),
  JSON.stringify({ claudeAiOauth: { accessToken: "not-a-real-token", expiresAt: Date.now() + 3_600_000 } }),
  { mode: 0o600 },
);
writeFileSync(
  join(cache, "plan-limits.json"),
  JSON.stringify({
    last_attempt_at: at(0),
    last_error: null,
    data: {
      as_of: at(-ageMinutes),
      plan: null,
      limits: [
        { kind, scope: null, percent_used: percent, severity: null, resets_at: at(60), is_active: true },
      ],
      extra_usage_credits: null,
    },
  }),
);
