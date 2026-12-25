import assert from 'node:assert/strict';
import { spawn } from 'node:child_process';
import { chmodSync, mkdirSync, mkdtempSync, readdirSync, readFileSync, writeFileSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { fileURLToPath } from 'node:url';

const root = fileURLToPath(new URL('../', import.meta.url));
const VIDEO = 'Haf69Fjzq4I';
const SOUND = Buffer.concat([Buffer.from('1a45dfa3', 'hex'), Buffer.from('webm'), Buffer.from([0, 255, 10, 13, 128])]);

async function sandbox(t, { jobs = [], ends = 'done', refuses = false, sound = SOUND } = {}) {
  const home = mkdtempSync(join(tmpdir(), 'totum-audio-'));
  const calls = [];
  const server = createServer((request, response) => {
    calls.push(`${request.method} ${request.url}`);
    const answer = (code, body) => response.writeHead(code).end(body);
    if (request.method === 'POST') {
      let body = '';
      request.on('data', (data) => (body += data));
      request.on('end', () => {
        if (refuses) return answer(507, '{"error":"❌ Not enough space at home"}');
        const { item, audioOnly } = JSON.parse(body);
        assert.equal(audioOnly, true);
        jobs.push({ item, state: 'downloading', polls: 0 });
        return answer(202, '{"ok":true}');
      });
    } else if (request.method === 'DELETE') {
      jobs = jobs.filter(({ item }) => !request.url.endsWith(item.itemId));
      answer(200, '{"ok":true}');
    } else if (request.url === '/jobs') {
      for (const job of jobs) if ('polls' in job && ++job.polls > 1) Object.assign(job, { state: ends, error: 'gone from YouTube' });
      answer(200, JSON.stringify({ jobs }));
    } else {
      answer(200, sound);
    }
  });
  await new Promise((ready) => server.listen(0, '127.0.0.1', ready));
  t.after(() => server.close());
  const script = (name, text) => {
    writeFileSync(join(home, name), text);
    chmodSync(join(home, name), 0o755);
  };
  mkdirSync(join(home, 'out'));
  mkdirSync(join(home, '.ssh'));
  writeFileSync(join(home, '.ssh/raspberry-pi'), '');
  writeFileSync(join(home, 'route'), 'eth0\t00000000\t010012AC\n');
  script('ssh', '#!/usr/bin/env bash\n[ -z "${LOCKED:-}" ] || { echo "type: unlock-pi" >&2; exit 77; }\nexec bash -c "${!#}"\n');
  script('docker', '#!/usr/bin/env bash\n[ "$1 $2 $3" = "exec -i totum-fetch" ] || exit 9\nshift 3\nexec "$@"\n');
  script('ffmpeg', '#!/usr/bin/env bash\nprintf "\\x1a\\x45\\xdf\\xa3 %s" "$*"\n');
  const env = {
    PATH: `${home}:${process.env.PATH}`,
    HOME: home,
    LANG: 'C.UTF-8',
    ROUTES_FILE: join(home, 'route'),
    TOTUM_URL: `http://127.0.0.1:${server.address().port}`,
    TOTUM_AUDIO_PAUSE_S: '0.01',
  };
  const out = join(home, 'out');
  const run = (args, extra = {}) =>
    new Promise((resolve) => {
      const child = spawn(join(root, 'container/totum-audio.sh'), args, { cwd: out, env: { ...env, ...extra } });
      const result = { stdout: '', stderr: '' };
      for (const name of ['stdout', 'stderr']) child[name].on('data', (data) => (result[name] += data));
      child.on('close', (status) => resolve({ ...result, status }));
    });
  return { run, out, calls, files: () => readdirSync(out), jobs: () => jobs };
}

test('it brings the sound here unchanged and removes the copy on the Pi', async (t) => {
  const box = await sandbox(t);
  const { status, stdout, stderr } = await box.run([`https://www.youtube.com/watch?v=${VIDEO}`]);
  assert.equal(status, 0, stderr);
  assert.equal(stdout, `${join(box.out, `${VIDEO}.webm`)}\n`);
  assert.deepEqual(readFileSync(stdout.trim()), SOUND);
  assert.deepEqual(box.jobs(), []);
});

test("the sound is taken out of the owner's video, which stays", async (t) => {
  const box = await sandbox(t, { jobs: [{ item: { itemId: VIDEO }, state: 'done', audioOnly: false }] });
  const { status, stdout, stderr } = await box.run([VIDEO]);
  assert.equal(status, 0, stderr);
  assert.equal(stdout, `${join(box.out, `${VIDEO}.mka`)}\n`);
  assert.match(readFileSync(stdout.trim(), 'latin1'), new RegExp(`files\\?id=${VIDEO} -map 0:a:0 -c copy`));
  assert.deepEqual(box.calls, ['GET /jobs']);
});

test('a folder is not a file to write to', async (t) => {
  const box = await sandbox(t);
  mkdirSync(join(box.out, 'here'));
  assert.equal((await box.run([VIDEO, 'here'])).status, 2);
  assert.deepEqual([readdirSync(join(box.out, 'here')), box.calls], [[], []]);
});

test('a download the owner already had is copied and stays', async (t) => {
  const box = await sandbox(t, { jobs: [{ item: { itemId: VIDEO }, state: 'done', audioOnly: true }] });
  const { status, stderr } = await box.run([VIDEO, 'mine.webm']);
  assert.equal(status, 0, stderr);
  assert.deepEqual(box.files(), ['mine.webm']);
  assert.deepEqual(box.calls, ['GET /jobs', `GET /files?id=${VIDEO}`]);
});

test("the owner's unfinished download is left alone", async (t) => {
  const box = await sandbox(t, { jobs: [{ item: { itemId: VIDEO }, state: 'failed' }] });
  const { status, stderr } = await box.run([VIDEO]);
  assert.equal(status, 1);
  assert.match(stderr, /left alone/);
  assert.deepEqual(box.calls, ['GET /jobs']);
});

test('a failed download says why, leaves no file here and nothing on the Pi', async (t) => {
  const box = await sandbox(t, { ends: 'failed' });
  const { status, stderr } = await box.run([VIDEO]);
  assert.equal(status, 1);
  assert.match(stderr, /gone from YouTube/);
  assert.deepEqual([box.files(), box.jobs()], [[], []]);
});

test('a refusal is passed on, and nothing is removed', async (t) => {
  const box = await sandbox(t, { refuses: true });
  const { status, stderr } = await box.run([VIDEO]);
  assert.equal(status, 1);
  assert.match(stderr, /507.*Not enough space/);
  assert.deepEqual(box.calls, ['GET /jobs', 'POST /jobs']);
});

test('an empty answer is not a success', async (t) => {
  const box = await sandbox(t, { sound: '' });
  assert.equal((await box.run([VIDEO])).status, 1);
  assert.deepEqual(box.files(), []);
});

test('while the Pi is locked it says what to ask for and leaves no file', async (t) => {
  const box = await sandbox(t);
  const { status, stderr } = await box.run([VIDEO], { LOCKED: '1' });
  assert.equal(status, 77);
  assert.match(stderr, /type: unlock-pi/);
  assert.deepEqual([box.files(), box.calls], [[], []]);
});

test('it reads every kind of link to one video, and nothing else', async (t) => {
  const box = await sandbox(t, { jobs: [{ item: { itemId: VIDEO }, state: 'done', audioOnly: true }] });
  for (const link of [
    `https://youtu.be/${VIDEO}?si=abc`,
    `https://m.youtube.com/watch?app=desktop&v=${VIDEO}&t=3s`,
    `https://music.youtube.com/watch?v=${VIDEO}`,
    `https://www.youtube.com/shorts/${VIDEO}`,
  ]) {
    assert.equal((await box.run([link, 'x'])).status, 0, link);
  }
  for (const link of ['', 'https://example.com/watch?v=Haf69Fjzq4I', 'https://www.youtube.com/@someone', `${VIDEO};id`, `https://youtu.be/${VIDEO}x`]) {
    assert.equal((await box.run([link])).status, 2, link);
  }
});
