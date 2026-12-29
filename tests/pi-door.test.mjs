import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { createHmac } from 'node:crypto';
import { chmodSync, existsSync, mkdtempSync, readFileSync, statSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { setTimeout as wait } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const door = join(root, 'host/pi-door.py');
const FAKE_SSH = `#!/usr/bin/env bash
printf '%s\\n' "$*" >>"$HOME/ssh.log"
[ -z "\${FAKE_SSH_REFUSES:-}" ] || exit 255
SSH_ORIGINAL_COMMAND="\${!#}" exec "${door}"
`;
const LETTERS = 'ABCDEFGHIJKLMNOPQRSTUVWXYZ234567';

function codeAt(secret, step) {
  const bits = [...secret].map((letter) => LETTERS.indexOf(letter).toString(2).padStart(5, '0')).join('');
  const key = Buffer.from(bits.match(/.{8}/g).map((byte) => parseInt(byte, 2)));
  const counter = Buffer.alloc(8);
  counter.writeBigUInt64BE(BigInt(step));
  const digest = createHmac('sha1', key).update(counter).digest();
  return String((digest.readUInt32BE(digest[19] & 15) & 0x7fffffff) % 1_000_000).padStart(6, '0');
}

function sandbox(settings = {}, { setUp = true } = {}) {
  const home = mkdtempSync(join(tmpdir(), 'pi-door-'));
  const script = (name, text) => {
    writeFileSync(join(home, name), text);
    chmodSync(join(home, name), 0o755);
    return join(home, name);
  };
  script('ssh', FAKE_SSH);
  writeFileSync(join(home, 'route'), 'Iface\tDestination\tGateway\neth0\t000012AC\t00000000\neth0\t00000000\t010012AC\n');
  const env = {
    PATH: `${home}:${process.env.PATH}`,
    HOME: home,
    LANG: 'C.UTF-8',
    ROUTES_FILE: join(home, 'route'),
    PI_DOOR_FOLDER: join(home, 'door'),
    PI_DOOR_NOTIFY: script('notify', `#!/usr/bin/env bash\nprintf '%s\\n' "$1" >>"${home}/told"\n`),
    ...settings,
  };
  const box = { home, env, key: join(home, '.ssh/raspberry-pi') };
  if (setUp) box.secret = /secret=([A-Z2-7]{32})&/.exec(spawnSync(door, ['setup'], { env, encoding: 'utf8' }).stdout)[1];
  return box;
}

const run = ({ env }, script, ...args) => spawnSync(join(root, 'container', script), args, { env, encoding: 'utf8' });
const freshCode = ({ secret }, ahead = 0) => codeAt(secret, Math.floor(Date.now() / 30_000) + ahead);
const wrongCode = (box) => {
  const near = [-2, -1, 0, 1, 2].map((ahead) => freshCode(box, ahead));
  return ['111111', '222222', '333333', '444444', '555555', '666666'].find((code) => !near.includes(code));
};

function unlock({ env }, code) {
  return new Promise((resolve) => {
    const child = spawn('script', ['-qec', join(root, 'container/unlock-pi.sh'), '/dev/null'], { env });
    let shown = '';
    let asked = false;
    child.stdout.on('data', (data) => {
      shown += data;
      if (asked || !shown.includes('authenticator app: ')) return;
      asked = true;
      child.stdin.write(`${code}\n`);
    });
    child.on('close', (status) => resolve({ status, shown }));
  });
}

async function told({ home }, pattern) {
  for (let i = 0; i < 40; i++) {
    if (existsSync(join(home, 'told')) && pattern.test(readFileSync(join(home, 'told'), 'utf8'))) return true;
    await wait(50);
  }
  return false;
}

test('the test works codes out as the standard does', () => {
  assert.equal(codeAt('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ', 1), '287082');
  assert.equal(codeAt('GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ', Math.floor(2_000_000_000 / 30)), '279037');
});

test('a code opens the Pi, tells the owner, runs commands, and it can be locked again', async () => {
  const box = sandbox();
  assert.equal(run(box, 'on-pi.sh', 'touch opened').status, 77);
  const { status, shown } = await unlock(box, freshCode(box));
  assert.equal(status, 0, shown);
  assert.match(shown, /open for 24 hours/);
  assert.equal(await told(box, /open to the agents in T3 for 24 hours/), true);

  const done = run(box, 'on-pi.sh', 'echo "a  b" | tr a-z A-Z; exit 3');
  assert.deepEqual([done.stdout, done.status], ['A  B\n', 3]);
  assert.match(readFileSync(join(box.home, 'ssh.log'), 'utf8'), /pi@172\.18\.0\.1 echo/);

  assert.equal(run(box, 'unlock-pi.sh', '--lock').status, 0);
  const { status: after, stderr } = run(box, 'on-pi.sh', 'touch opened');
  assert.equal(after, 77);
  assert.match(stderr, /ask them to open the terminal in T3 and type: unlock-pi/);
  assert.equal(existsSync(join(box.home, 'opened')), false);
});

test('it locks itself when the time is up, and after a restart of the Pi', async () => {
  const box = sandbox({ PI_DOOR_OPEN_SECONDS: '2' });
  await unlock(box, freshCode(box));
  assert.equal(run(box, 'on-pi.sh', 'true').status, 0);
  await wait(2100);
  assert.equal(run(box, 'on-pi.sh', 'true').status, 77);

  const other = sandbox();
  await unlock(other, freshCode(other));
  const file = join(other.home, 'door/state.json');
  const state = JSON.parse(readFileSync(file, 'utf8'));
  writeFileSync(file, JSON.stringify({ ...state, open: { ...state.open, boot: 'another boot' } }));
  assert.equal(run(other, 'on-pi.sh', 'true').status, 77);
});

test('a code opens it for a day, and a shorter time is said in minutes', async () => {
  const box = sandbox();
  await unlock(box, freshCode(box));
  const until = JSON.parse(readFileSync(join(box.home, 'door/state.json'), 'utf8')).open.until;
  const left = until - Number(readFileSync('/proc/uptime', 'utf8').split(' ')[0]);
  assert.ok(left > 86_300 && left <= 86_401, `${left} s left`);

  const short = sandbox({ PI_DOOR_OPEN_SECONDS: '3600' });
  assert.match((await unlock(short, freshCode(short))).shown, /open for 60 minutes/);
});

test('a code works once', async () => {
  const box = sandbox();
  const code = freshCode(box);
  assert.equal((await unlock(box, code)).status, 0);
  run(box, 'unlock-pi.sh', '--lock');
  const { status, shown } = await unlock(box, code);
  assert.equal(status, 1);
  assert.match(shown, /used before/);
  assert.equal(run(box, 'on-pi.sh', 'true').status, 77);
  assert.equal((await unlock(box, freshCode(box, 1))).status, 0);
});

test('after five wrong codes even a right one has to wait, and the owner hears about it', async () => {
  const box = sandbox();
  const guess = (code) => spawnSync(door, { env: { ...box.env, SSH_ORIGINAL_COMMAND: 'pi-door unlock' }, input: `${code}\n`, encoding: 'utf8' });
  for (let i = 0; i < 4; i++) assert.match(guess(wrongCode(box)).stderr, /Wrong code/);
  assert.match(guess(wrongCode(box)).stderr, /5 wrong codes in a row\. No code works for the next 15 minutes/);
  assert.match(guess(freshCode(box)).stderr, /Try again in 15 minutes/);
  assert.equal(run(box, 'on-pi.sh', 'true').status, 77);
  assert.equal(await told(box, /5 wrong codes in a row/), true);
  for (let i = 0; i < 3; i++) guess(wrongCode(box));
  await wait(300);
  assert.equal(readFileSync(join(box.home, 'told'), 'utf8').match(/wrong codes in a row/g).length, 1);

  const file = join(box.home, 'door/state.json');
  writeFileSync(file, JSON.stringify({ ...JSON.parse(readFileSync(file, 'utf8')), wait_until: 0 }));
  assert.match(guess(wrongCode(box)).stderr, /next 30 minutes/);
});

test('when the phone cannot be told, it says so and still says that the Pi is open', async () => {
  const box = sandbox({ PI_DOOR_NOTIFY: '/nowhere/notify' });
  const { status, shown } = await unlock(box, freshCode(box));
  assert.equal(status, 0, shown);
  assert.match(shown, /could not be told/);
  assert.match(shown, /open for 24 hours/);
});

test('the log has the whole of a long command', () => {
  const lines = spawnSync('python3', ['-c', `
import importlib.machinery, importlib.util, sys
loader = importlib.machinery.SourceFileLoader("door", sys.argv[1])
door = importlib.util.module_from_spec(importlib.util.spec_from_loader("door", loader))
sys.argv = ["pi-door", "help"]
try:
    loader.exec_module(door)
except SystemExit:
    pass
door.syslog.syslog = print
door.log_command("run", "echo start; " + "x" * 5000 + "; echo THE END")
`, door], { env: { ...process.env, PYTHONDONTWRITEBYTECODE: '1', PI_DOOR_FOLDER: mkdtempSync(join(tmpdir(), 'pi-door-')) }, encoding: 'utf8' }).stdout.trim().split('\n');
  assert.ok(lines.length > 3 && lines.every((line) => line.length < 1000), String(lines.length));
  assert.match(lines[0], /run \[1\/\d+\].*echo start/);
  assert.match(lines.at(-1), /THE END/);
});

test('what is not a code opens nothing and counts for nothing', () => {
  const box = sandbox();
  for (const input of ['', '12345', '1234567', 'abcdef', '１２３４５６', '-12345']) {
    const { status, stderr } = spawnSync(door, { env: { ...box.env, SSH_ORIGINAL_COMMAND: 'pi-door unlock' }, input: `${input}\n`, encoding: 'utf8' });
    assert.equal(status, 1);
    assert.match(stderr, /not a code/);
  }
  assert.equal(existsSync(join(box.home, 'door/state.json')) && JSON.parse(readFileSync(join(box.home, 'door/state.json'), 'utf8')).wrong, 0);
});

test('an agent without a terminal cannot start the unlocking', () => {
  const box = sandbox();
  const { status, stderr } = run(box, 'unlock-pi.sh');
  assert.equal(status, 1);
  assert.match(stderr, /needs a person and a terminal/);
});

test('the secret is for one user only, and is not replaced by accident', () => {
  const box = sandbox();
  assert.equal(statSync(join(box.home, 'door/secret')).mode & 0o777, 0o600);
  assert.equal(statSync(join(box.home, 'door')).mode & 0o777, 0o700);
  const again = spawnSync(door, ['setup'], { env: box.env, encoding: 'utf8' });
  assert.equal(again.status, 1);
  assert.equal(again.stdout, '');
  assert.match(readFileSync(join(box.home, 'door/secret'), 'utf8'), new RegExp(box.secret));
});

test('a Pi without a secret, or that does not know the container, says what to do', async () => {
  const none = sandbox({}, { setUp: false });
  assert.match((await unlock(none, '123456')).shown, /no authenticator code set up yet/);
  const unknown = sandbox({ FAKE_SSH_REFUSES: 'yes' });
  const { status, shown } = await unlock(unknown, '123456');
  assert.equal(status, 255);
  assert.match(shown, /restrict,from="172\.18\.0\.0\/16",command="\/usr\/local\/bin\/pi-door" ssh-ed25519 /);
});
