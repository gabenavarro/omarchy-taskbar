import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const repoDir = path.resolve(import.meta.dirname, '../..');

function findSymlinks(dir) {
  const hits = [];
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === '.git') continue;
    const full = path.join(dir, entry.name);
    if (entry.isSymbolicLink()) hits.push(full);
    else if (entry.isDirectory()) hits.push(...findSymlinks(full));
  }
  return hits;
}

test('Makefile install stages clean executable artifacts with zero symlinks and install-plugin validates cleanly', () => {
  const tmpRoot = fs.mkdtempSync(path.join(os.tmpdir(), 'omarchy-taskbar-pkg-'));
  try {
    const destDir = path.join(tmpRoot, 'rootfs');
    execFileSync('make', [`DESTDIR=${destDir}`, 'PREFIX=/usr', 'install'], {
      cwd: repoDir,
      stdio: 'pipe'
    });

    const binPath = path.join(destDir, 'usr/bin/omarchy-taskbar');
    const shareDir = path.join(destDir, 'usr/share/omarchy-taskbar');
    const expectedFiles = [
      'manifest.json',
      'src/backends/AppResolver.qml',
      'src/backends/CompositorBackend.qml',
      'src/models/CompositorAdapter.js',
      'src/backends/HyprlandBackend.qml',
      'src/backends/NiriBackend.qml',
      'src/backends/SwayBackend.qml',
      'src/backends/WaylandBackend.qml',
      'src/standalone/StandaloneShell.qml',
      'src/ui/BarWidget.qml',
      'src/ui/TaskViewOverlay.qml',
      'scripts/reorder-workspaces.sh'
    ];

    for (const rel of expectedFiles) {
      assert.ok(fs.existsSync(path.join(shareDir, rel)), `Missing staged file: ${rel}`);
    }
    assert.ok(!fs.existsSync(path.join(shareDir, 'docs')), 'docs must not be installed into share dir');
    assert.ok(!fs.existsSync(path.join(shareDir, 'tests')), 'tests must not be installed into share dir');
    assert.ok(!fs.existsSync(path.join(shareDir, 'packaging')), 'packaging must not be installed into share dir');

    assert.ok((fs.statSync(binPath).mode & 0o111) !== 0, 'omarchy-taskbar CLI must be executable');
    assert.ok(
      (fs.statSync(path.join(shareDir, 'scripts/reorder-workspaces.sh')).mode & 0o111) !== 0,
      'reorder-workspaces.sh must be executable'
    );
    assert.deepEqual(findSymlinks(destDir), [], 'Installed tree must contain zero symlinks');

    const pluginDest = path.join(tmpRoot, 'plugins/gabenavarro.taskbar');
    execFileSync(binPath, ['install-plugin', '--dest', pluginDest], {
      env: { ...process.env, OMARCHY_TASKBAR_SHARE_DIR: shareDir },
      stdio: 'pipe'
    });
    assert.ok(fs.existsSync(path.join(pluginDest, 'manifest.json')));
    assert.deepEqual(findSymlinks(pluginDest), []);

    const doctorOut = execFileSync(path.join(repoDir, 'bin/omarchy-taskbar'), ['doctor'], {
      env: { ...process.env, OMARCHY_TASKBAR_BACKEND: 'niri' },
      encoding: 'utf8'
    });
    assert.match(doctorOut, /Detected compositor backend: niri/);
  } finally {
    fs.rmSync(tmpRoot, { recursive: true, force: true });
  }
});

test('version 1.0.0 matches across manifest, Makefile, AUR PKGBUILD, RPM spec, and Nix flake', () => {
  const manifest = JSON.parse(fs.readFileSync(path.join(repoDir, 'manifest.json'), 'utf8'));
  const makefile = fs.readFileSync(path.join(repoDir, 'Makefile'), 'utf8');
  const pkgbuild = fs.readFileSync(path.join(repoDir, 'packaging/aur/PKGBUILD'), 'utf8');
  const spec = fs.readFileSync(path.join(repoDir, 'packaging/rpm/omarchy-taskbar.spec'), 'utf8');
  const flake = fs.readFileSync(path.join(repoDir, 'flake.nix'), 'utf8');

  assert.equal(manifest.version, '1.0.0');
  assert.match(makefile, /VERSION\s*:=\s*1\.0\.0/);
  assert.match(pkgbuild, /pkgver=1\.0\.0/);
  assert.match(spec, /Version:\s+1\.0\.0/);
  assert.match(flake, /version\s*=\s*"1\.0\.0"/);
});
