import { readFileSync, readdirSync, renameSync, rmSync } from "node:fs";
import { basename, join } from "node:path";

const OUTBOX = process.env.PHONE_OUTBOX ?? join(process.env.HOME ?? "/home/dewi", ".phone-outbox");
const MOST = 10;
const LONGEST = 400;
const USUAL_NAME = /^[\w-]+\.txt$/;

function remove(name) {
  rmSync(join(OUTBOX, basename(name)), { recursive: true, force: true });
}

function waiting() {
  try {
    return readdirSync(OUTBOX).filter((name) => name.endsWith(".txt")).sort();
  } catch {
    return [];
  }
}

function read(name) {
  try {
    if (!USUAL_NAME.test(name)) throw new Error("it has an unusual name");
    return readFileSync(join(OUTBOX, name), "utf8").replace(/[\s\p{Cc}]+/gu, " ").trim();
  } catch (error) {
    console.error(`dewidebug drain-phone-outbox: kept ${name} aside, it cannot be read: ${error.message}`);
    renameSync(join(OUTBOX, name), join(OUTBOX, `${name}.unreadable`));
    return null;
  }
}

if (process.argv[2] === "--sent") {
  for (const name of (process.argv[3] ?? "").split(",")) if (name.endsWith(".txt")) remove(name);
} else {
  const messages = [];
  for (const name of waiting()) {
    const text = read(name);
    if (text) messages.push({ name, text });
    else if (text === "") remove(name);
  }
  for (const { name, text } of messages.slice(0, MOST)) console.log(`${name}\t${[...text].slice(0, LONGEST).join("")}`);
  const rest = messages.slice(MOST).map(({ name }) => name);
  if (rest.length > 0) console.log(`${rest.join(",")}\t🤖 and ${String(rest.length)} more, see T3`);
}
