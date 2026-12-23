import { readFileSync, readdirSync, rmSync } from "node:fs";
import { join } from "node:path";

const OUTBOX = process.env.PHONE_OUTBOX ?? join(process.env.HOME ?? "/home/dewi", ".phone-outbox");
const MOST = 10;
const LONGEST = 400;

function waiting() {
  try {
    return readdirSync(OUTBOX).filter((name) => name.endsWith(".txt")).sort();
  } catch {
    return [];
  }
}

const names = waiting();
for (const name of names.slice(0, MOST)) {
  const text = readFileSync(join(OUTBOX, name), "utf8").replace(/\s+/g, " ").trim();
  if (text) console.log([...text].slice(0, LONGEST).join(""));
}
if (names.length > MOST) console.log(`🤖 and ${String(names.length - MOST)} more, see T3`);
for (const name of names) rmSync(join(OUTBOX, name));
