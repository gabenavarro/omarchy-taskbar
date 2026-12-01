import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync, spawnSync } from 'node:child_process';

const repoDir = path.resolve(import.meta.dirname, '../..');

function hasBinary(name) {
  return spawnSync('which', [name], { stdio: 'ignore' }).status === 0;
}

function sleepSync(ms) {
  Atomics.wait(new Int32Array(new SharedArrayBuffer(4)), 0, 0, ms);
}

function taskViewLayerCount() {
  const raw = execFileSync('hyprctl', ['layers', '-j'], { encoding: 'utf8' });
  const json = JSON.parse(raw);
  let count = 0;
  function walk(node) {
    if (!node || typeof node !== 'object') return;
    if (Array.isArray(node)) {
      for (const item of node) walk(item);
      return;
    }
    if (node.namespace === 'omarchy-taskbar-taskview') count++;
    for (const val of Object.values(node)) walk(val);
  }
  walk(json);
  return count;
}

test('live Omarchy shell completes Task View IPC round-trip with zero plugin errors', (t) => {
  if (!process.env.WAYLAND_DISPLAY || !hasBinary('omarchy-shell') || !hasBinary('hyprctl')) {
    t.skip('No live Wayland + Omarchy Hyprland session detected');
    return;
  }
  const pg = spawnSync('pgrep', ['-u', String(process.getuid()), '-f', '/usr/share/omarchy/shell'], { stdio: 'ignore' });
  if (pg.status !== 0) {
    t.skip('omarchy-shell is not running');
    return;
  }

  const startLayers = taskViewLayerCount();
  if (startLayers > 0) {
    execFileSync('omarchy-shell', ['shell', 'toggle', 'gabenavarro.taskbar'], { stdio: 'pipe' });
    sleepSync(350);
  }

  const sinceStamp = new Date().toISOString().replace('T', ' ').slice(0, 19);
  execFileSync('omarchy-shell', ['shell', 'toggle', 'gabenavarro.taskbar'], { stdio: 'pipe' });
  sleepSync(500);
  assert.equal(taskViewLayerCount(), 1, 'Expected omarchy-taskbar-taskview layer after toggle open');

  execFileSync('omarchy-shell', ['shell', 'toggle', 'gabenavarro.taskbar'], { stdio: 'pipe' });
  sleepSync(350);
  assert.equal(taskViewLayerCount(), 0, 'Expected zero omarchy-taskbar-taskview layers after toggle close');

  if (hasBinary('journalctl')) {
    const logRes = spawnSync('journalctl', ['--user', '--since', sinceStamp, '--no-pager'], { encoding: 'utf8' });
    const lines = String(logRes.stdout || '').split('\n').filter((line) =>
      line.includes('gabenavarro.taskbar') &&
      /(TypeError|ReferenceError|Binding loop|is not a type|Failed to load)/i.test(line)
    );
    assert.deepEqual(lines, [], `Unexpected QML runtime errors:\n${lines.join('\n')}`);
  }
});

test('standalone Quickshell entrypoint instantiates cleanly with zero QML runtime errors', (t) => {
  if (!process.env.WAYLAND_DISPLAY || !hasBinary('quickshell') || !hasBinary('timeout')) {
    t.skip('No live Wayland session with quickshell + timeout detected');
    return;
  }

  // Run brief standalone check with generic Wayland backend so it loads without mutating Hyprland props
  const tmpCfg = fs.mkdtempSync(path.join(os.tmpdir(), 'omarchy-taskbar-smoke-'));
  let res;
  try {
    res = spawnSync(
      'timeout',
      ['-s', 'TERM', '2', 'quickshell', '--no-color', '-p', path.join(repoDir, 'src/StandaloneShell.qml')],
      {
        env: {
          ...process.env,
          OMARCHY_TASKBAR_BACKEND: 'wayland',
          XDG_CONFIG_HOME: tmpCfg
        },
        encoding: 'utf8'
      }
    );
  } finally {
    fs.rmSync(tmpCfg, { recursive: true, force: true });
  }

  // Timeout exit 124 / SIGTERM 143 means Quickshell stayed alive cleanly for the full 2s window
  assert.ok([0, 124, 143, null].includes(res.status), `Unexpected exit ${res.status}: ${res.stderr}`);
  const combined = `${res.stdout || ''}\n${res.stderr || ''}`;
  const errorLines = combined.split('\n').filter((line) =>
    /(TypeError|ReferenceError|Binding loop|is not a type|Failed to load|QQmlApplicationEngine failed|Cannot assign)/i.test(line)
  );
  assert.deepEqual(errorLines, [], `StandaloneShell QML errors:\n${errorLines.join('\n')}`);
});
