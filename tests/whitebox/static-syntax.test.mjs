import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const repoDir = path.resolve(import.meta.dirname, '../..');

function walkFiles(dir, ext) {
  const results = [];
  if (!fs.existsSync(dir)) return results;
  for (const entry of fs.readdirSync(dir, { withFileTypes: true })) {
    if (entry.name === '.git') continue;
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) results.push(...walkFiles(full, ext));
    else if (full.endsWith(ext)) results.push(full);
  }
  return results.sort();
}

function findQmllint() {
  const candidates = ['/usr/lib/qt6/bin/qmllint', '/usr/bin/qmllint6', '/usr/bin/qmllint'];
  for (const candidate of candidates) {
    if (fs.existsSync(candidate)) return candidate;
  }
  return '';
}

test('all model JS files pass node --check syntax verification', () => {
  const jsFiles = walkFiles(path.join(repoDir, 'src/models'), '.js');
  assert.ok(jsFiles.length >= 3);
  for (const file of jsFiles) {
    execFileSync(process.execPath, ['--check', file], { stdio: 'pipe' });
    const content = fs.readFileSync(file, 'utf8');
    const relFile = path.relative(repoDir, file);
    for (const method of ['.trimEnd(', '.trimStart(', '.replaceAll(']) {
      assert.equal(
        content.includes(method),
        false,
        `${relFile} must avoid QJSEngine-incompatible ${method} calls`
      );
    }
  }
});

test('all QML files resolve relative imports/URLs cleanly and enforce architectural isolation boundaries', () => {
  const qmlFiles = walkFiles(path.join(repoDir, 'src'), '.qml');
  assert.ok(qmlFiles.length >= 12);

  for (const file of qmlFiles) {
    const content = fs.readFileSync(file, 'utf8');
    const relFile = path.relative(repoDir, file);
    const dir = path.dirname(file);

    // Every local string import must point to an existing file or directory
    for (const match of content.matchAll(/^\s*import\s+"([^"]+)"/gm)) {
      const target = path.resolve(dir, match[1]);
      assert.ok(fs.existsSync(target), `${relFile}: broken relative import "${match[1]}" -> ${target}`);
    }

    // Static string literals in Qt.resolvedUrl("...") must exist on disk
    for (const match of content.matchAll(/Qt\.resolvedUrl\("([^"]+)"\)/g)) {
      const target = path.resolve(dir, match[1]);
      assert.ok(fs.existsSync(target), `${relFile}: missing Qt.resolvedUrl target "${match[1]}"`);
    }

    // Basic brace balance sanity check
    let openBraces = 0;
    let closeBraces = 0;
    for (const ch of content) {
      if (ch === '{') openBraces++;
      else if (ch === '}') closeBraces++;
    }
    assert.equal(openBraces, closeBraces, `${relFile}: unbalanced braces`);

    // Architectural boundary checks
    if (relFile !== 'src/backends/HyprlandBackend.qml') {
      assert.equal(
        /\bimport\s+Quickshell\.Hyprland\b/.test(content),
        false,
        `${relFile} must not import Quickshell.Hyprland directly`
      );
    }
    if (relFile !== 'src/backends/SwayBackend.qml') {
      assert.equal(
        /\bimport\s+Quickshell\.I3\b/.test(content),
        false,
        `${relFile} must not import Quickshell.I3 directly`
      );
    }
    if (relFile.startsWith('src/backends/') || relFile === 'src/StandaloneShell.qml') {
      assert.equal(
        /\bimport\s+qs\.(Commons|Ui)\b/.test(content),
        false,
        `${relFile} must remain free of Omarchy qs.Commons / qs.Ui dependencies`
      );
    }

    // Quickshell Variants does not populate required property int index
    assert.equal(
      /Variants\s*\{[\s\S]{0,220}required\s+property\s+int\s+index/.test(content),
      false,
      `${relFile} must not declare 'required property int index' inside a Variants delegate`
    );

    if (relFile === 'src/ui/TaskViewOverlay.qml' || relFile === 'src/StandaloneShell.qml') {
      assert.equal(
        content.includes('WlrKeyboardFocus.OnDemand'),
        true,
        `${relFile} must settle overlay keyboardFocus to WlrKeyboardFocus.OnDemand so bar clicks remain interactive`
      );
    }
  }
});

test('BarWidget tooltip targets expose tooltipHovered before calling bar.showTooltip', () => {
  const content = fs.readFileSync(path.join(repoDir, 'src/ui/BarWidget.qml'), 'utf8');
  for (const [target, handler] of [['taskViewButton', 'taskViewHover'], ['slot', 'slotHover']]) {
    const start = content.indexOf(`id: ${handler}`);
    assert.ok(start >= 0, `missing HoverHandler ${handler}`);
    const body = content.slice(start, content.indexOf('MouseArea', start));
    const assign = body.indexOf(`${target}.tooltipHovered = hovered`);
    const show = body.indexOf(`showTooltip(${target},`);
    assert.ok(assign >= 0, `${handler} must set ${target}.tooltipHovered`);
    assert.ok(show > assign, `${handler} must set ${target}.tooltipHovered before showTooltip()`);
  }
  assert.equal(
    content.match(/^\s*property bool tooltipHovered: false$/gm)?.length,
    2,
    'taskViewButton and TaskbarSlot must both declare tooltipHovered'
  );
});

test('all shell scripts and AUR packaging scripts pass bash -n syntax validation', () => {
  const shellScripts = [
    path.join(repoDir, 'bin/omarchy-taskbar'),
    ...walkFiles(path.join(repoDir, 'scripts'), '.sh'),
    path.join(repoDir, 'packaging/aur/PKGBUILD'),
    path.join(repoDir, 'packaging/aur/omarchy-taskbar.install')
  ];
  for (const script of shellScripts) {
    assert.ok(fs.existsSync(script), `Missing script: ${script}`);
    execFileSync('bash', ['-n', script], { stdio: 'pipe' });
  }
});

test('qmllint validates standalone and backend QML modules when Qt6 tooling is installed', (t) => {
  const qmllint = findQmllint();
  if (!qmllint) {
    t.skip('qmllint is not installed in this environment');
    return;
  }
  const targets = [
    ...walkFiles(path.join(repoDir, 'src/backends'), '.qml'),
    path.join(repoDir, 'src/StandaloneShell.qml')
  ];
  const args = [];
  if (fs.existsSync('/usr/lib/qt6/qml')) {
    args.push('-I', '/usr/lib/qt6/qml');
  }
  args.push(...targets);
  execFileSync(qmllint, args, { cwd: repoDir, stdio: 'pipe' });
});
