import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { chmodSync, existsSync, mkdtempSync, readFileSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { after, test } from 'node:test';
import { setTimeout as wait } from 'node:timers/promises';
import { fileURLToPath } from 'node:url';

const container = fileURLToPath(new URL('../container/', import.meta.url));
const PASSWORD = 'four random words here';
const FAKE_SSH = '#!/usr/bin/env bash\nprintf "%s\\n" "$*" >>"$FAKE_SSH_LOG"\n[ -z "${FAKE_SSH_REFUSES:-}" ] || exit 255\necho "the-pi"\n';
const sandboxes = [];

after(() => {
  for (const { env } of sandboxes) spawnSync('pkill', ['-f', `ssh-agent -a ${env.PI_KEY_SOCKET}`]);
});

function sandbox(settings = {}) {
  const folder = mkdtempSync(join(tmpdir(), 'pi-key-'));
  writeFileSync(join(folder, 'ssh'), FAKE_SSH);
  chmodSync(join(folder, 'ssh'), 0o755);
  writeFileSync(join(folder, 'route'), 'Iface\tDestination\tGateway\neth0\t000012AC\t00000000\neth0\t00000000\t010012AC\n');
  const box = {
    key: join(folder, '.ssh/raspberry-pi'),
    log: join(folder, 'ssh.log'),
    env: {
      PATH: `${folder}:${process.env.PATH}`,
      HOME: folder,
      LANG: 'C.UTF-8',
      FAKE_SSH_LOG: join(folder, 'ssh.log'),
      PI_KEY_SOCKET: join(folder, 'holder/agent'),
      ROUTES_FILE: join(folder, 'route'),
      ...settings,
    },
  };
  sandboxes.push(box);
  return box;
}

function run({ env }, script, ...args) {
  return spawnSync(join(container, script), args, { env, encoding: 'utf8' });
}

function inTerminal({ env }, answers) {
  return new Promise((resolve) => {
    const child = spawn('script', ['-qec', join(container, 'unlock-pi.sh'), '/dev/null'], { env });
    const left = [...answers];
    let shown = '';
    let read = 0;
    child.stdout.on('data', (data) => {
      shown += data;
      const prompt = /(passphrase|again)[^\n]*: ?$/i.exec(shown.slice(read));
      if (!prompt || left.length === 0) return;
      read = shown.length;
      child.stdin.write(`${left.shift()}\n`);
    });
    child.on('close', (status) => resolve({ status, shown, unanswered: left.length }));
  });
}

test('while it is locked, nothing reaches the Pi and the agent is told what to ask for', () => {
  const box = sandbox();
  const { status, stderr } = run(box, 'on-pi.sh', 'docker ps');
  assert.equal(status, 77);
  assert.match(stderr, /ask them to open the terminal in T3 and type: unlock-pi/);
  assert.equal(existsSync(box.log), false);
});

test('an agent cannot start the unlocking, because it has no terminal', () => {
  const box = sandbox();
  const { status, stderr } = run(box, 'unlock-pi.sh');
  assert.equal(status, 1);
  assert.match(stderr, /needs a person and a terminal/);
  assert.equal(existsSync(box.key), false);
});

test('the first time it makes a scrambled key, then unlocks, runs a command and locks again', async () => {
  const box = sandbox();
  const { status, shown } = await inTerminal(box, [PASSWORD, PASSWORD, PASSWORD]);
  assert.equal(status, 0, shown);
  assert.match(shown, /Unlocked for 60 minutes/);
  assert.match(shown, /Connected to the-pi/);
  assert.doesNotMatch(shown, new RegExp(PASSWORD));
  assert.notEqual(spawnSync('ssh-keygen', ['-y', '-P', '', '-f', box.key]).status, 0);
  assert.equal(spawnSync('ssh-keygen', ['-y', '-P', PASSWORD, '-f', box.key]).status, 0);

  assert.equal(run(box, 'on-pi.sh', 'docker ps').stdout, 'the-pi\n');
  assert.match(readFileSync(box.log, 'utf8'), /pi@172\.18\.0\.1 docker ps\n$/);

  assert.equal(run(box, 'unlock-pi.sh', '--lock').status, 0);
  assert.equal(run(box, 'on-pi.sh', 'docker ps').status, 77);
});

test('it locks itself again when the time is up', async () => {
  const box = sandbox({ PI_UNLOCKED_SECONDS: '3' });
  const { status, shown } = await inTerminal(box, [PASSWORD, PASSWORD, PASSWORD]);
  assert.equal(status, 0, shown);
  await wait(4000);
  assert.equal(run(box, 'on-pi.sh', 'docker ps').status, 77);
});

test('a key without a password is refused and not kept', async () => {
  const box = sandbox();
  const { status, shown } = await inTerminal(box, ['', '']);
  assert.equal(status, 1);
  assert.match(shown, /would always be unlocked/);
  assert.equal(existsSync(box.key), false);
  assert.equal(existsSync(`${box.key}.new`), false);
});

test('while the Pi does not know the key, it always prints the line that lets it in from here only', async () => {
  const box = sandbox({ FAKE_SSH_REFUSES: 'yes' });
  const line = /from="172\.18\.0\.0\/16",no-agent-forwarding,no-port-forwarding,no-X11-forwarding ssh-ed25519 /;
  for (const answers of [[PASSWORD, PASSWORD, PASSWORD], [PASSWORD]]) {
    const { status, shown } = await inTerminal(box, answers);
    assert.equal(status, 1);
    assert.match(shown, line);
  }
});

test('a wrong password while it is open does not claim that it is locked', async () => {
  const box = sandbox();
  await inTerminal(box, [PASSWORD, PASSWORD, PASSWORD]);
  const { status, shown } = await inTerminal(box, ['a wrong one', '']);
  assert.equal(status, 1);
  assert.match(shown, /still open from the last time/);
  assert.equal(run(box, 'on-pi.sh', 'docker ps').status, 0);
});

test('a wrong password leaves it locked', async () => {
  const box = sandbox();
  await inTerminal(box, [PASSWORD, PASSWORD, PASSWORD]);
  run(box, 'unlock-pi.sh', '--lock');
  const { status, shown } = await inTerminal(box, ['a wrong one', '']);
  assert.equal(status, 1);
  assert.match(shown, /still locked/);
  assert.equal(run(box, 'on-pi.sh', 'docker ps').status, 77);
});
