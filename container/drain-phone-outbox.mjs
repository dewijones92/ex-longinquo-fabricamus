import { randomUUID } from "node:crypto";
import { lstatSync, readFileSync, readdirSync, renameSync, rmSync } from "node:fs";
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

function setAside(name, why) {
  const aside = `${randomUUID()}.unreadable`;
  try {
    renameSync(join(OUTBOX, name), join(OUTBOX, aside));
    console.error(`dewidebug drain-phone-outbox: cannot send ${JSON.stringify(name)}, kept as ${aside}: ${why}`);
  } catch (error) {
    console.error(`dewidebug drain-phone-outbox: cannot send ${JSON.stringify(name)} or move it: ${why}; ${error.message}`);
  }
}

function read(name) {
  try {
    if (!USUAL_NAME.test(name)) throw new Error("it has an unusual name");
    if (!lstatSync(join(OUTBOX, name)).isFile()) throw new Error("it is not a file");
    return readFileSync(join(OUTBOX, name), "utf8").replace(/[\s\p{Cc}]+/gu, " ").trim();
  } catch (error) {
    setAside(name, error.message);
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
