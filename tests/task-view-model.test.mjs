import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const model = require('../TaskViewModel.js');

test('windowsForWorkspace matches live and minimizedFrom windows in deterministic priority order', () => {
  const all = [
    { address: '0x4', workspaceId: 2, minimized: false, activated: false, focusHistoryID: 1 },
    { address: '0x2', workspaceId: 99, minimized: true, minimizedFrom: 2, activated: false, focusHistoryID: 0 },
    { address: '0x3', workspaceId: 2, minimized: false, activated: false, focusHistoryID: 3 },
    { address: '0x1', workspaceId: 2, minimized: false, activated: true, focusHistoryID: 2 },
    { address: '0x5', workspaceId: 3, minimized: false, activated: false, focusHistoryID: 0 },
    { address: '0x6', workspaceId: 99, minimized: true, minimizedFrom: 4, activated: false, focusHistoryID: 0 }
  ];

  const wins = model.windowsForWorkspace(all, 2);
  assert.deepEqual(
    wins.map(w => w.address),
    ['0x1', '0x4', '0x3', '0x2']
  );
});

test('buildMonitorWorkspaces keeps only occupied or active workspaces across own block and guests', () => {
  const workspaces = [
    { id: 1, monitorName: 'DP-1' },
    { id: 2, monitorName: 'DP-1' },
    { id: 4, monitorName: 'DP-1' },
    { id: 12, monitorName: 'HDMI-A-1' },
    { id: 15, monitorName: 'DP-1' } // guest workspace from secondary monitor
  ];
  const windows = [
    { address: '0x1', workspaceId: 1, minimized: false, activated: false, focusHistoryID: 0 },
    { address: '0x2', workspaceId: 99, minimized: true, minimizedFrom: 4, activated: false, focusHistoryID: 1 },
    { address: '0x3', workspaceId: 12, minimized: false, activated: false, focusHistoryID: 0 },
    { address: '0x4', workspaceId: 15, minimized: false, activated: false, focusHistoryID: 2 }
  ];

  // Active workspace is 2 (empty, should still appear) while 3 (empty, inactive) is excluded.
  const cards = model.buildMonitorWorkspaces(workspaces, windows, 0, 10, 'DP-1', 2);
  assert.deepEqual(
    cards.map(c => ({ id: c.id, slot: c.slot, isGuest: c.isGuest, active: c.active, count: c.windowCount })),
    [
      { id: 1, slot: 1, isGuest: false, active: false, count: 1 },
      { id: 2, slot: 2, isGuest: false, active: true, count: 0 },
      { id: 4, slot: 4, isGuest: false, active: false, count: 1 },
      { id: 15, slot: 5, isGuest: true, active: false, count: 1 }
    ]
  );

  // Secondary monitor (block 1 = IDs 11..20)
  const secondary = model.buildMonitorWorkspaces(workspaces, windows, 1, 10, 'HDMI-A-1', 12);
  assert.deepEqual(secondary.map(c => c.id), [12]);
});

test('nextFreeWorkspaceId finds lowest free slot in block, skips active empty slot, returns -1 when full', () => {
  const windows = [
    { address: '0x1', workspaceId: 11, minimized: false },
    { address: '0x2', workspaceId: 13, minimized: false }
  ];
  // Block 1 (11..20), active = 12 (empty) -> should skip 11 (occupied), 12 (active), 13 (occupied) => 14
  assert.equal(model.nextFreeWorkspaceId([], windows, 1, 10, 12), 14);

  // Fill slots 1..10
  const full = Array.from({ length: 10 }, (_, idx) => ({
    address: `0x${idx + 10}`,
    workspaceId: idx + 1,
    minimized: false
  }));
  assert.equal(model.nextFreeWorkspaceId([], full, 0, 10, 1), -1);
});

test('computeGridLayout returns bounded card geometry for 0, 1, 2, 4, 7, and 12 windows', () => {
  const empty = model.computeGridLayout(0, 1920, 900, 20);
  assert.equal(empty.cellWidth, 0);
  assert.equal(empty.cellHeight, 0);

  for (const count of [1, 2, 4, 7, 12]) {
    const layout = model.computeGridLayout(count, 1600, 820, 20);
    assert.ok(layout.columns >= 1 && layout.columns <= Math.min(count, 6));
    assert.ok(layout.rows >= 1);
    assert.ok(layout.columns * layout.rows >= count);
    assert.ok(layout.cellWidth > 0 && layout.cellWidth <= 620);
    assert.ok(layout.cellHeight > 0 && layout.cellHeight <= 440);
  }

  const single = model.computeGridLayout(1, 2560, 1200, 20);
  assert.equal(single.columns, 1);
  assert.equal(single.rows, 1);
  assert.ok(single.cellWidth <= 620);
  assert.ok(single.cellHeight <= 440);
});

test('fitPreviewSize fits landscape, portrait, and falls back to 16:10', () => {
  assert.deepEqual(model.fitPreviewSize(1920, 1080, 320, 200), { width: 320, height: 180 });
  assert.deepEqual(model.fitPreviewSize(600, 1200, 300, 200), { width: 100, height: 200 });
  assert.deepEqual(model.fitPreviewSize(0, 0, 320, 200), { width: 320, height: 200 });
});

test('moveGridSelection handles 4 directions and partial final row', () => {
  // 5 items in 3 columns:
  // [0, 1, 2]
  // [3, 4]
  assert.equal(model.moveGridSelection(0, 5, 3, 'right'), 1);
  assert.equal(model.moveGridSelection(4, 5, 3, 'right'), 4);
  assert.equal(model.moveGridSelection(0, 5, 3, 'left'), 0);
  assert.equal(model.moveGridSelection(3, 5, 3, 'left'), 2);
  assert.equal(model.moveGridSelection(1, 5, 3, 'down'), 4);
  assert.equal(model.moveGridSelection(2, 5, 3, 'down'), 4); // clamps to last item in partial row
  assert.equal(model.moveGridSelection(4, 5, 3, 'down'), 4);
  assert.equal(model.moveGridSelection(4, 5, 3, 'up'), 1);
  assert.equal(model.moveGridSelection(1, 5, 3, 'up'), 1);
});

test('stepWorkspaceIndex wraps cleanly in both directions', () => {
  assert.equal(model.stepWorkspaceIndex(0, 3, -1), 2);
  assert.equal(model.stepWorkspaceIndex(2, 3, 1), 0);
  assert.equal(model.stepWorkspaceIndex(-1, 3, 1), 1);
  assert.equal(model.stepWorkspaceIndex(0, 0, 1), -1);
});

test('hitTestDropTarget matches rect boundaries and ignores misses', () => {
  const targets = [
    { id: 1, kind: 'workspace', x: 100, y: 20, width: 160, height: 90 },
    { id: 3, kind: 'new', x: 280, y: 20, width: 110, height: 90 }
  ];

  assert.deepEqual(model.hitTestDropTarget(100, 20, targets), { id: 1, kind: 'workspace' });
  assert.deepEqual(model.hitTestDropTarget(390, 110, targets), { id: 3, kind: 'new' });
  assert.equal(model.hitTestDropTarget(270, 50, targets), null);
});
