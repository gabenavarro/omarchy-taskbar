import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import { execFileSync, spawnSync } from 'node:child_process';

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

function hasBinary(name) {
  return spawnSync('which', [name], { stdio: 'ignore' }).status === 0;
}

test('manifest.json satisfies the Omarchy plugin schema and repository contains zero symlinks', () => {
  assert.deepEqual(findSymlinks(repoDir), [], 'Repository must contain zero symlinks');

  const manifest = JSON.parse(fs.readFileSync(path.join(repoDir, 'manifest.json'), 'utf8'));
  assert.equal(manifest.schemaVersion, 1);
  assert.match(manifest.id, /^[A-Za-z0-9][A-Za-z0-9._-]*$/);
  assert.equal(manifest.id.startsWith('omarchy.'), false);
  assert.equal(manifest.id.includes('..'), false);
  assert.ok(typeof manifest.name === 'string' && manifest.name.length > 0);
  assert.ok(typeof manifest.version === 'string' && /^\d+\.\d+\.\d+$/.test(manifest.version));
  assert.ok(Array.isArray(manifest.kinds) && manifest.kinds.length > 0);
  assert.ok(manifest.entryPoints && typeof manifest.entryPoints === 'object');

  const requiredEntryByKind = {
    'bar': 'bar',
    'bar-widget': 'barWidget',
    'menu': 'menu',
    'overlay': 'overlay',
    'panel': 'panel',
    'service': 'service'
  };
  for (const kind of manifest.kinds) {
    const key = requiredEntryByKind[kind];
    if (key) {
      assert.ok(typeof manifest.entryPoints[key] === 'string' && manifest.entryPoints[key].length > 0, `Missing entryPoint for kind ${kind}`);
    }
  }
  for (const [epKey, epPath] of Object.entries(manifest.entryPoints)) {
    assert.equal(path.isAbsolute(epPath), false, `entryPoints.${epKey} must be relative`);
    assert.equal(epPath.includes('..'), false, `entryPoints.${epKey} must not contain ..`);
    assert.ok(fs.existsSync(path.join(repoDir, epPath)), `Missing entryPoint file: ${epPath}`);
  }
  if (manifest.barWidget?.defaultSection !== undefined) {
    assert.ok(['left', 'centerBegin', 'center', 'centerEnd', 'tray', 'right'].includes(manifest.barWidget.defaultSection));
  }

  if (hasBinary('omarchy')) {
    execFileSync('omarchy', ['plugin', 'validate', repoDir], { stdio: 'pipe' });
  }
});

test('Makefile install and install-plugin stage clean symlink-free artifacts excluding dev directories', () => {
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
      'LICENSE',
      'README.md',
      'src/backends/AppResolver.qml',
      'src/backends/CompositorBackend.qml',
      'src/backends/HyprlandBackend.qml',
      'src/backends/NiriBackend.qml',
      'src/backends/SwayBackend.qml',
      'src/backends/WaylandBackend.qml',
      'src/models/CompositorAdapter.js',
      'src/models/TaskbarModel.js',
      'src/models/TaskViewModel.js',
      'src/StandaloneShell.qml',
      'src/ui/BarWidget.qml',
      'src/ui/ContextMenu.qml',
      'src/ui/HoverPreview.qml',
      'src/ui/PeekOverlay.qml',
      'src/ui/TaskViewOverlay.qml',
      'src/ui/WallpaperAccent.qml',
      'scripts/reorder-workspaces.sh'
    ];

    for (const rel of expectedFiles) {
      assert.ok(fs.existsSync(path.join(shareDir, rel)), `Missing staged file: ${rel}`);
    }
    for (const excluded of ['docs', 'tests', 'packaging', '.github', 'scripts/benchmark.sh']) {
      assert.ok(!fs.existsSync(path.join(shareDir, excluded)), `${excluded} must not be installed into share dir`);
    }

    assert.ok((fs.statSync(binPath).mode & 0o111) !== 0, 'omarchy-taskbar CLI must be executable');
    assert.ok((fs.statSync(path.join(shareDir, 'scripts/reorder-workspaces.sh')).mode & 0o111) !== 0);
    assert.deepEqual(findSymlinks(destDir), [], 'Installed tree must contain zero symlinks');

    // Stage into isolated XDG_CONFIG_HOME using make install-user-plugin and CLI install-plugin
    const xdgConfig = path.join(tmpRoot, 'xdg-config');
    const pluginDest = path.join(xdgConfig, 'omarchy/plugins/gabenavarro.taskbar');
    execFileSync(binPath, ['install-plugin', '--dest', pluginDest], {
      env: { ...process.env, OMARCHY_TASKBAR_SHARE_DIR: shareDir, XDG_CONFIG_HOME: xdgConfig },
      stdio: 'pipe'
    });
    assert.ok(fs.existsSync(path.join(pluginDest, 'src/ui/BarWidget.qml')));
    assert.ok(!fs.existsSync(path.join(pluginDest, 'docs')));
    assert.deepEqual(findSymlinks(pluginDest), []);
    if (hasBinary('omarchy')) {
      execFileSync('omarchy', ['plugin', 'validate', pluginDest], { stdio: 'pipe' });
    }
  } finally {
    fs.rmSync(tmpRoot, { recursive: true, force: true });
  }
});

test('version and installed paths stay aligned across manifest, Makefile, PKGBUILD, RPM spec, and Nix flake', () => {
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

  assert.match(pkgbuild, /make DESTDIR="\$pkgdir" PREFIX=\/usr install/);
  assert.match(spec, /make install DESTDIR=%\{buildroot\} PREFIX=%\{_prefix\}/);
  assert.match(flake, /bin\/omarchy-taskbar/);
});
