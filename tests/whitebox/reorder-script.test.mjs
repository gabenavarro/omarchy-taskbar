import test from 'node:test';
import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import path from 'node:path';

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const scriptPath = path.resolve(__dirname, '../../scripts/reorder-workspaces.sh');

test('reorder-workspaces.sh --dry-run generates two-phase Lua for 2-cycle and 3-cycle permutations', () => {
  const out2 = execFileSync(scriptPath, ['--dry-run', '1:2', '2:1'], { encoding: 'utf8' });
  assert.match(out2, /hl\.get_workspace\(1\)/);
  assert.match(out2, /hl\.get_workspace\(2\)/);
  assert.match(out2, /workspace = '1', id = tmp/);
  assert.match(out2, /workspace = '2', id = tmp/);
  assert.match(out2, /id = step\.target/);
  assert.match(out2, /omarchy-minimized-from-1/);
  assert.match(out2, /omarchy-minimized-from-2/);

  const out3 = execFileSync(scriptPath, ['--dry-run', '1:3', '2:1', '3:2'], { encoding: 'utf8' });
  assert.match(out3, /workspace = '1', id = tmp/);
  assert.match(out3, /target = 3/);
  assert.match(out3, /target = 1/);
  assert.match(out3, /target = 2/);
  assert.match(out3, /--- DISK ---/);
});

test('reorder-workspaces.sh rejects malformed, out-of-range, duplicate, and empty mappings', () => {
  const invalidInputs = [
    ['--dry-run'],
    ['--dry-run', '../bad:1'],
    ['--dry-run', '0:1'],
    ['--dry-run', '1:0'],
    ['--dry-run', '1:2', '3:2'],
    ['--dry-run', '1:2', '1:3'],
    ['--dry-run', 'foo']
  ];

  for (const args of invalidInputs) {
    assert.throws(() => {
      execFileSync(scriptPath, args, { stdio: 'pipe' });
    });
  }
});
