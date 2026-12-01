import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync, spawnSync } from 'node:child_process';

const repoDir = path.resolve(import.meta.dirname, '../..');
const cliPath = path.join(repoDir, 'bin/omarchy-taskbar');

function cleanEnv(extra = {}) {
  const env = { ...process.env };
  delete env.OMARCHY_TASKBAR_BACKEND;
  delete env.HYPRLAND_INSTANCE_SIGNATURE;
  delete env.NIRI_SOCKET;
  delete env.SWAYSOCK;
  delete env.I3SOCK;
  delete env.WAYLAND_DISPLAY;
  return { ...env, ...extra };
}

test('CLI --help and --version expose documented interface matching manifest version', () => {
  const manifest = JSON.parse(fs.readFileSync(path.join(repoDir, 'manifest.json'), 'utf8'));

  const helpOut = execFileSync(cliPath, ['--help'], { encoding: 'utf8' });
  assert.match(helpOut, /Usage: omarchy-taskbar/);
  assert.match(helpOut, /doctor/);
  assert.match(helpOut, /install-plugin/);

  const verOut = execFileSync(cliPath, ['--version'], { encoding: 'utf8' }).trim();
  assert.equal(verOut, manifest.version);
});

test('CLI doctor honors backend overrides and auto-detects compositor socket signatures', () => {
  const cases = [
    { env: { OMARCHY_TASKBAR_BACKEND: 'hyprland' }, expected: 'hyprland' },
    { env: { OMARCHY_TASKBAR_BACKEND: 'niri' }, expected: 'niri' },
    { env: { OMARCHY_TASKBAR_BACKEND: 'sway' }, expected: 'sway' },
    { env: { OMARCHY_TASKBAR_BACKEND: 'wayland' }, expected: 'wayland' },
    { env: { OMARCHY_TASKBAR_BACKEND: 'i3' }, expected: 'sway' },
    { env: { OMARCHY_TASKBAR_BACKEND: 'generic' }, expected: 'wayland' },
    { env: { HYPRLAND_INSTANCE_SIGNATURE: 'sig-1', NIRI_SOCKET: '/tmp/niri' }, expected: 'hyprland' },
    { env: { NIRI_SOCKET: '/tmp/niri', SWAYSOCK: '/tmp/sway' }, expected: 'niri' },
    { env: { SWAYSOCK: '/tmp/sway' }, expected: 'sway' },
    { env: { I3SOCK: '/tmp/i3' }, expected: 'sway' },
    { env: { WAYLAND_DISPLAY: 'wayland-0' }, expected: 'wayland' },
    { env: {}, expected: 'wayland' }
  ];

  for (const c of cases) {
    const out = execFileSync(cliPath, ['doctor'], {
      env: cleanEnv(c.env),
      encoding: 'utf8'
    });
    assert.match(out, new RegExp(`Detected compositor backend: ${c.expected}\\b`));
  }
});

test('CLI invalid subcommands and missing flag values exit non-zero with clear stderr messages', () => {
  const invalidCalls = [
    ['nonexistent-command'],
    ['run', '--backend'],
    ['run', '--bogus-flag'],
    ['install-plugin', '--dest'],
    ['install-plugin', '--bogus']
  ];

  for (const args of invalidCalls) {
    const res = spawnSync(cliPath, args, { encoding: 'utf8' });
    assert.notEqual(res.status, 0, `Expected non-zero exit for args: ${args.join(' ')}`);
    assert.match(res.stderr, /omarchy-taskbar:/);
  }
});

test('CLI doctor cleanly handles isolated XDG_CONFIG_HOME plugin absence and presence', () => {
  const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'omarchy-cli-xdg-'));
  try {
    const missingOut = execFileSync(cliPath, ['doctor'], {
      env: cleanEnv({ XDG_CONFIG_HOME: tmpRoot }),
      encoding: 'utf8'
    });
    assert.match(missingOut, /Omarchy plugin: not installed/);

    const dest = path.join(tmpRoot, 'omarchy/plugins/gabenavarro.taskbar');
    execFileSync(cliPath, ['install-plugin', '--dest', dest], {
      env: cleanEnv({ XDG_CONFIG_HOME: tmpRoot }),
      stdio: 'pipe'
    });

    const installedOut = execFileSync(cliPath, ['doctor'], {
      env: cleanEnv({ XDG_CONFIG_HOME: tmpRoot }),
      encoding: 'utf8'
    });
    assert.match(installedOut, /Omarchy plugin: installed/);
  } finally {
    fs.rmSync(tmpRoot, { recursive: true, force: true });
  }
});
