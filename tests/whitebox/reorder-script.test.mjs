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

  // 4-cycle permutation across monitor block 2 (IDs 11..14) + identity fixed point
  const out4 = execFileSync(scriptPath, ['--dry-run', '11:12', '12:13', '13:14', '14:11', '15:15'], { encoding: 'utf8' });
  assert.match(out4, /hl\.get_workspace\(11\)/);
  assert.match(out4, /hl\.get_workspace\(14\)/);
  assert.doesNotMatch(out4, /hl\.get_workspace\(15\)/);
  assert.match(out4, /omarchy-minimized-from-14/);
});

test('reorder-workspaces.sh rejects malformed, out-of-range, duplicate, injection, and empty mappings', () => {
  const invalidInputs = [
    ['--dry-run'],
    ['--dry-run', '../bad:1'],
    ['--dry-run', '0:1'],
    ['--dry-run', '1:0'],
    ['--dry-run', '1:2', '3:2'],
    ['--dry-run', '1:2', '1:3'],
    ['--dry-run', '1:2;id'],
    ['--dry-run', '$(whoami):1'],
    ['--dry-run', '1:2\n3:4'],
    ['--dry-run', 'foo']
  ];

  for (const args of invalidInputs) {
    assert.throws(() => {
      execFileSync(scriptPath, args, { stdio: 'pipe' });
    });
  }
});
