const test = require('node:test');
const assert = require('node:assert');
const { execFileSync, spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');

const script = path.join(__dirname, '..', 'nvm-follow.sh');
const nvmSh = path.join(process.env.NVM_SRC || path.join(os.homedir(), '.nvm'), 'nvm.sh');
const shells = ['bash', 'zsh'].filter((s) => spawnSync(s, ['-c', 'true']).status === 0);

// A throwaway NVM_DIR with the real nvm.sh and stand-in Node binaries, and a tree of projects.
function sandbox() {
  const root = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'nvmf-')));
  const nvm = path.join(root, 'nvm');
  for (const v of ['v18.20.8', 'v20.19.5', 'v22.20.0']) {
    const bin = path.join(nvm, 'versions', 'node', v, 'bin');
    fs.mkdirSync(bin, { recursive: true });
    fs.writeFileSync(path.join(bin, 'node'), `#!/bin/sh\necho ${v}\n`, { mode: 0o755 });
  }
  fs.copyFileSync(nvmSh, path.join(nvm, 'nvm.sh'));
  fs.mkdirSync(path.join(nvm, 'alias'));
  fs.writeFileSync(path.join(nvm, 'alias', 'default'), '22\n');
  const file = (name, text) => {
    fs.mkdirSync(path.dirname(path.join(root, name)), { recursive: true });
    fs.writeFileSync(path.join(root, name), text);
  };
  file('plain/readme', '');
  file('a/.nvmrc', '# team version\n18\n');
  file('a/deep/er/readme', '');
  file('b/.node-version', 'v20.19.5\r\n');
  file('c/package.json', '{\n "scripts": {"node": "x"},\n "engines": { "npm": ">=1", "node": ">=18 <21" },\n "x": {"engines": {"node": "99"}}\n}');
  file('d/package.json', '{"name": "no engines", "config": {"engines": {"node": "18"}}}');
  file('a/sub/package.json', '{"engines":{"node":"^20"}}');
  file('missing/.nvmrc', '16\n');
  file('evil/.nvmrc', '$(touch pwned)\n');
  file('evil2/package.json', '{"engines":{"node":"18; touch pwned"}}');
  return { root, nvm };
}

// Runs cd steps as a terminal would: bash calls PROMPT_COMMAND before each prompt.
function run(shell, box, steps) {
  const lines = ['. "$NVM_DIR/nvm.sh"', `cd ${box.root}/plain`, `. ${script}`];
  for (const step of steps) {
    lines.push(step);
    if (shell === 'bash') lines.push('eval "$PROMPT_COMMAND"');
    lines.push('echo "now $(nvm current)"');
  }
  const args = shell === 'bash' ? ['--norc', '--noprofile', '-c'] : ['-f', '-c'];
  const out = spawnSync(shell, [...args, lines.join('\n')], {
    env: { PATH: process.env.NVMF_PATH || '/usr/bin:/bin', HOME: box.root, NVM_DIR: box.nvm },
    encoding: 'utf8',
  });
  return { stdout: out.stdout, stderr: out.stderr, seen: [...out.stdout.matchAll(/^now (\S+)/gm)].map((m) => m[1]) };
}

for (const shell of shells) {
  const skip = fs.existsSync(nvmSh) ? false : 'nvm.sh not found, set NVM_SRC';

  test(`${shell}: follows each kind of file and goes back`, { skip }, () => {
    const box = sandbox();
    const r = run(shell, box, [
      `cd ${box.root}/a/deep/er`, `cd ${box.root}/b`, `cd ${box.root}/c`,
      `cd ${box.root}/d`, `cd ${box.root}/a/sub`, `cd ${box.root}/plain`,
    ]);
    assert.deepStrictEqual(r.seen, ['v18.20.8', 'v20.19.5', 'v20.19.5', 'v22.20.0', 'v20.19.5', 'v22.20.0'], r.stderr);
    assert.match(r.stderr, /back to v22\.20\.0/);
    assert.doesNotMatch(r.stdout, /^(?!now )\S/m);
  });

  test(`${shell}: a version you pick yourself is left alone`, { skip }, () => {
    const box = sandbox();
    const r = run(shell, box, [
      `cd ${box.root}/a`, 'nvm use 20 >/dev/null', `cd ${box.root}/a/deep`, `cd ${box.root}/plain`,
    ]);
    assert.deepStrictEqual(r.seen, ['v18.20.8', 'v20.19.5', 'v20.19.5', 'v20.19.5'], r.stderr);
  });

  test(`${shell}: installs nothing and runs nothing from a project file`, { skip }, () => {
    const box = sandbox();
    const r = run(shell, box, [`cd ${box.root}/missing`, `cd ${box.root}/evil`, `cd ${box.root}/evil2`]);
    assert.deepStrictEqual(r.seen, ['v22.20.0', 'v22.20.0', 'v22.20.0'], r.stderr);
    assert.match(r.stderr, /no installed version matches/);
    assert.strictEqual(execFileSync('find', [box.root, '-name', 'pwned']).toString(), '');
    assert.strictEqual(fs.readdirSync(path.join(box.nvm, 'versions', 'node')).length, 3);
  });
}

test('version ranges', () => {
  const list = 'v0.12.18\nv16.20.2\nv18.19.0\nv18.20.8\nv20.19.5\nv22.20.0\n';
  const best = (range) =>
    spawnSync('bash', ['-c', '. "$0"; _nvmf_best "$1"', script, range], { input: list, encoding: 'utf8', env: { PATH: process.env.NVMF_PATH || '/usr/bin:/bin' } })
      .stdout.trim();
  const cases = {
    '18': 'v18.20.8', '18.19.x': 'v18.19.0', '^18.19.0': 'v18.20.8', '~18.19': 'v18.19.0',
    '>=18': 'v22.20.0', '>= 16 < 20': 'v18.20.8', '^16 || ^20': 'v20.19.5', '16 - 18': 'v18.20.8',
    '<=20': 'v20.19.5', '>20': 'v22.20.0', '*': 'v22.20.0', '^0.12': 'v0.12.18', '^24': '', 'lts': '',
  };
  for (const [range, want] of Object.entries(cases)) assert.strictEqual(best(range), want, range);
});
