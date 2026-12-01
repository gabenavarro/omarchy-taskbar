import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const model = require('../../src/models/TaskViewModel.js');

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

test('computeWorkspaceCardWidth adapts to 16:9, portrait, and 32:9 ultrawide within clamps', () => {
  // 16:9 (1920x1080): aspect ~1.778 -> 66 * 1.778 + 16 = 133 -> clamped to min 168
  assert.equal(model.computeWorkspaceCardWidth(1920, 1080, 66, 16, 168, 220), 168);
  // Portrait (1080x1920): clamped aspect 1.55 -> min 168
  assert.equal(model.computeWorkspaceCardWidth(1080, 1920, 66, 16, 168, 220), 168);
  // Ultrawide 32:9 (5120x1440): aspect clamped to 2.65 -> 66 * 2.65 + 16 = 191
  assert.equal(model.computeWorkspaceCardWidth(5120, 1440, 66, 16, 168, 220), 191);
  // Large stage height hits max clamp
  assert.equal(model.computeWorkspaceCardWidth(5120, 1440, 100, 16, 168, 220), 220);
});

test('buildMiniDesktopWindows maps coordinates, sorts bottom-to-top, excludes minimized, clamps bounds, and caps live captures', () => {
  const stageW = 200;
  const stageH = 60;
  const ultrawideMonitor = { x: 0, y: 0, width: 5120, height: 1440 };

  const sideBySide = [
    { address: '0x2', x: 2560, y: 0, width: 2560, height: 1440, activated: true, focusHistoryID: 0, minimized: false },
    { address: '0x1', x: 0, y: 0, width: 2560, height: 1440, activated: false, focusHistoryID: 1, minimized: false },
    { address: '0x3', x: 0, y: 0, width: 1000, height: 800, activated: false, focusHistoryID: 2, minimized: true }
  ];

  const mapped = model.buildMiniDesktopWindows(sideBySide, ultrawideMonitor, stageW, stageH, 8);
  assert.equal(mapped.length, 2); // minimized excluded
  // Bottom-to-top: unfocused (0x1) first, activated (0x2) last (topmost)
  assert.equal(mapped[0].win.address, '0x1');
  assert.equal(mapped[0].x, 0);
  assert.equal(mapped[0].width, 100);
  assert.equal(mapped[0].height, 60);
  assert.equal(mapped[1].win.address, '0x2');
  assert.equal(mapped[1].x, 100);
  assert.equal(mapped[1].width, 100);
  assert.equal(mapped[1].activated, true);

  // Secondary monitor offset & out-of-bounds clamping
  const offsetMonitor = { x: 1920, y: 0, width: 1920, height: 1080 };
  const clamped = model.buildMiniDesktopWindows(
    [
      { address: '0xa', x: 1800, y: -50, width: 2400, height: 1500, activated: false, focusHistoryID: 5 },
      { address: '0xb', x: 0, y: 0, width: 0, height: 0, activated: false, focusHistoryID: 3 },
      { address: '0xc', x: 2880, y: 540, width: 960, height: 540, activated: false, focusHistoryID: 1 }
    ],
    offsetMonitor,
    200,
    100,
    2
  );
  assert.deepEqual(clamped.map(item => item.win.address), ['0xa', '0xb', '0xc']);
  assert.deepEqual(clamped.map(item => item.useLiveCapture), [false, true, true]);
  assert.ok(clamped[0].x >= 0 && clamped[0].y >= 0 && clamped[0].x + clamped[0].width <= 200 && clamped[0].y + clamped[0].height <= 100);
  assert.deepEqual({ x: clamped[2].x, y: clamped[2].y, width: clamped[2].width, height: clamped[2].height }, { x: 100, y: 50, width: 100, height: 50 });
});

test('windowsForWorkspace and buildMiniDesktopWindows accept QVariantList-like objects where Array.isArray is false', () => {
  const variantList = {
    0: { address: '0x1', workspaceId: 2, x: 0, y: 0, width: 960, height: 1080, activated: false, minimized: false },
    1: { address: '0x2', workspaceId: 2, x: 960, y: 0, width: 960, height: 1080, activated: true, minimized: false },
    length: 2
  };
  assert.equal(Array.isArray(variantList), false);

  const wsWins = model.windowsForWorkspace(variantList, 2);
  assert.equal(wsWins.length, 2);

  const mini = model.buildMiniDesktopWindows(variantList, { x: 0, y: 0, width: 1920, height: 1080 }, 200, 100, 8);
  assert.equal(mini.length, 2);
  assert.deepEqual(mini.map(m => m.win.address), ['0x1', '0x2']);
  assert.equal(mini[0].x, 0);
  assert.equal(mini[1].x, 100);
});

test('computeOverlayInsets reserves only the active visible bar edge when no fullscreen window hides it', () => {
  assert.deepEqual(model.computeOverlayInsets('top', 30, true, false), { top: 30, bottom: 0, left: 0, right: 0 });
  assert.deepEqual(model.computeOverlayInsets('bottom', 32, true, false), { top: 0, bottom: 32, left: 0, right: 0 });
  assert.deepEqual(model.computeOverlayInsets('left', 44, true, false), { top: 0, bottom: 0, left: 44, right: 0 });
  assert.deepEqual(model.computeOverlayInsets('right', 44, true, false), { top: 0, bottom: 0, left: 0, right: 44 });
  assert.deepEqual(model.computeOverlayInsets('top', 30, false, false), { top: 0, bottom: 0, left: 0, right: 0 });
  assert.deepEqual(model.computeOverlayInsets('top', 30, true, true), { top: 0, bottom: 0, left: 0, right: 0 });
});

test('buildMiniDesktopWindows paints fullscreen windows above buried non-activated background windows', () => {
  const wins = [
    { address: '0x1', x: 1800, y: 270, width: 1100, height: 760, activated: false, fullscreen: false, focusHistoryID: 0 },
    { address: '0x2', x: 0, y: 0, width: 5120, height: 1440, activated: false, fullscreen: true, focusHistoryID: 1 }
  ];
  const mini = model.buildMiniDesktopWindows(wins, { x: 0, y: 0, width: 5120, height: 1440 }, 200, 60, 8);
  assert.deepEqual(mini.map(m => m.win.address), ['0x1', '0x2']);
});

test('computeMasonryLayout maximizes screen fill and preserves distinct window aspect ratios', () => {
  assert.deepEqual(model.computeMasonryLayout([], 1920, 900, 18, 32, 16, 16), {
    cards: [],
    totalWidth: 0,
    totalHeight: 0,
    rowCount: 0
  });

  // Two wide VS Code windows on 5024x1190 sit cleanly side-by-side in 1 row
  const twoWide = model.computeMasonryLayout(
    [
      { address: '0x1', width: 2552, height: 1368 },
      { address: '0x2', width: 2551, height: 1368 }
    ],
    5024,
    1190,
    18,
    32,
    16,
    16
  );
  assert.equal(twoWide.rowCount, 1);
  assert.equal(twoWide.cards.length, 2);
  assert.ok(twoWide.cards[1].x > twoWide.cards[0].x);
  assert.ok(twoWide.cards[0].previewWidth > 1400);

  // Mixed ultrawide (5120x1440) and compact terminal (1100x760) preserve distinct aspect ratios
  const mixed = model.computeMasonryLayout(
    [
      { address: '0xa', width: 5120, height: 1440 },
      { address: '0xb', width: 1100, height: 760 }
    ],
    1600,
    900,
    18,
    32,
    16,
    16
  );
  assert.equal(mixed.cards.length, 2);
  assert.ok(mixed.cards[0].previewWidth > mixed.cards[1].previewWidth * 2);

  // Mixed portrait + landscape + 6 multi-window layouts fit strictly inside bounds
  const sixMixed = model.computeMasonryLayout(
    [
      { address: '0x1', width: 600, height: 1200 },
      { address: '0x2', width: 1920, height: 1080 },
      { address: '0x3', width: 1100, height: 760 },
      { address: '0x4', width: 2560, height: 1440 },
      { address: '0x5', width: 900, height: 1200 },
      { address: '0x6', width: 1600, height: 900 }
    ],
    1800,
    900,
    16,
    32,
    16,
    16
  );
  assert.equal(sixMixed.cards.length, 6);
  assert.ok(sixMixed.rowCount >= 2);
  for (const card of sixMixed.cards) {
    assert.ok(card.x >= 0 && card.y >= 0);
    assert.ok(card.x + card.width <= 1800);
    assert.ok(card.y + card.height <= 900);
  }
  assert.ok(sixMixed.cards[0].previewWidth < sixMixed.cards[0].previewHeight);
  assert.ok(sixMixed.cards[1].previewWidth > sixMixed.cards[1].previewHeight);
});

test('moveSpatialSelection navigates left/right and nearest column across uneven masonry rows', () => {
  const cards = [
    { row: 0, col: 0, x: 100, y: 0, width: 400, height: 200 },
    { row: 0, col: 1, x: 520, y: 0, width: 400, height: 200 },
    { row: 1, col: 0, x: 50, y: 220, width: 280, height: 200 },
    { row: 1, col: 1, x: 350, y: 220, width: 280, height: 200 },
    { row: 1, col: 2, x: 650, y: 220, width: 280, height: 200 }
  ];

  assert.equal(model.moveSpatialSelection(cards, 0, 'right'), 1);
  assert.equal(model.moveSpatialSelection(cards, 2, 'left'), 1);
  assert.equal(model.moveSpatialSelection(cards, 0, 'down'), 2); // center 300 -> closest is card 2 (center 190) or card 3 (490)
  assert.equal(model.moveSpatialSelection(cards, 1, 'down'), 4); // center 720 -> closest is card 4 (center 790)
  assert.equal(model.moveSpatialSelection(cards, 4, 'up'), 1);
  assert.equal(model.moveSpatialSelection(cards, 4, 'down'), 4);
});

test('formatWorkspaceTitle handles default, custom, guest, and sanitized names', () => {
  assert.equal(model.formatWorkspaceTitle(2, '', false), 'Workspace 2');
  assert.equal(model.formatWorkspaceTitle(2, '', true), 'Workspace 2 (ext)');
  assert.equal(model.formatWorkspaceTitle(2, 'Code', false), '2 \u00b7 Code');
  assert.equal(model.formatWorkspaceTitle(3, '  Dev\tEnv \n ', true), '3 \u00b7 Dev Env (ext)');
  const longName = model.formatWorkspaceTitle(1, 'WorkspaceNameExceedingTwentyFourChars', false);
  assert.ok(longName.startsWith('1 \u00b7 '));
  assert.ok(longName.length <= 28);
});

test('computeWorkspaceReorderPlan generates atomic cyclic permutations and preserves gaps and blocks', () => {
  // Drag index 0 -> index 2 across [1, 2, 3, 4]: moved = [2, 3, 1, 4], slots = [1, 2, 3, 4]
  // So old 2->1, 3->2, 1->3, 4->4
  const forward = model.computeWorkspaceReorderPlan([1, 2, 3, 4], 0, 2);
  assert.equal(forward.changed, true);
  assert.deepEqual(forward.newOrder, [1, 2, 3, 4]);
  assert.deepEqual(forward.mapping, { 1: 3, 2: 1, 3: 2, 4: 4 });
  assert.deepEqual(forward.pairs.sort(), ['1:3', '2:1', '3:2']);

  // Drag index 3 -> index 1 across [1, 2, 3, 4]: moved = [1, 4, 2, 3]
  const backward = model.computeWorkspaceReorderPlan([1, 2, 3, 4], 3, 1);
  assert.equal(backward.changed, true);
  assert.deepEqual(backward.mapping, { 1: 1, 2: 3, 3: 4, 4: 2 });

  // Gapped IDs reuse existing IDs [1, 2, 5] cleanly
  const gapped = model.computeWorkspaceReorderPlan([1, 2, 5], 0, 2);
  assert.deepEqual(gapped.mapping, { 1: 5, 2: 1, 5: 2 });

  // Secondary monitor block [11, 12, 13]
  const block1 = model.computeWorkspaceReorderPlan([11, 12, 13], 1, 0);
  assert.deepEqual(block1.mapping, { 11: 12, 12: 11, 13: 13 });

  // No-op when fromIndex === toIndex
  const noop = model.computeWorkspaceReorderPlan([1, 2, 3], 1, 1);
  assert.equal(noop.changed, false);
  assert.deepEqual(noop.pairs, []);
});

test('hitTestWorkspaceReorderIndex picks target slot and insertion indicator coordinate', () => {
  const rects = [
    { index: 0, id: 1, x: 100, width: 160 },
    { index: 1, id: 2, x: 272, width: 160 },
    { index: 2, id: 3, x: 444, width: 160 }
  ];

  // Dragging card 0 to right edge of card 2
  const toEnd = model.hitTestWorkspaceReorderIndex(620, rects, 0);
  assert.equal(toEnd.targetIndex, 2);
  assert.equal(toEnd.indicatorX, 608);

  // Dragging card 2 left onto card 0
  const toStart = model.hitTestWorkspaceReorderIndex(120, rects, 2);
  assert.equal(toStart.targetIndex, 0);
  assert.equal(toStart.indicatorX, 96);

  // Dragging onto self keeps midpoint
  const same = model.hitTestWorkspaceReorderIndex(350, rects, 1);
  assert.equal(same.targetIndex, 1);
});

test('remapWorkspaceNames shifts keys atomically without clobbering cycles or other blocks', () => {
  const initial = { '1': 'Code', '2': 'Chat', '11': 'Logs' };
  const remapped = model.remapWorkspaceNames(initial, { 1: 2, 2: 1 });
  assert.deepEqual(remapped, { '1': 'Chat', '2': 'Code', '11': 'Logs' });
});

test('safeSnapshotFilename and pruneSnapshotCache enforce address safety and LRU eviction', () => {
  assert.equal(model.safeSnapshotFilename('0xAbCd123'), '0xabcd123.jpg');
  assert.equal(model.safeSnapshotFilename('../../etc/passwd'), '');
  assert.equal(model.safeSnapshotFilename('not-hex'), '');

  const meta = {
    '0xdead': { filename: '0xdead.jpg', capturedAt: 500, rev: 1 },
    '0x1': { filename: '0x1.jpg', capturedAt: 100, rev: 1 },
    '0x2': { filename: '0x2.jpg', capturedAt: 200, rev: 1 },
    '0x3': { filename: '0x3.jpg', capturedAt: 300, rev: 1 }
  };
  const pruned = model.pruneSnapshotCache(meta, ['0x1', '0x2', '0x3'], 2);
  assert.deepEqual(Object.keys(pruned.kept).sort(), ['0x2', '0x3']);
  assert.deepEqual(pruned.removed.sort(), ['0x1.jpg', '0xdead.jpg']);
});

test('computeHoverScale caps small cards and bounds per-side pixel overhang on large cards', () => {
  // Small card caps at maxScale (1.015)
  assert.equal(model.computeHoverScale(300, 200, 6, 1.015), 1.015);

  // Wide card (1600x900) bounds overhang per side to <= 6px
  const wideScale = model.computeHoverScale(1600, 900, 6, 1.015);
  assert.ok(wideScale > 1.0 && wideScale < 1.015);
  assert.ok((1600 * (wideScale - 1)) / 2 <= 6 + 1e-9);

  // Panoramic ultrawide card (3100x880) bounds overhang per side to <= 6px
  const ultraScale = model.computeHoverScale(3100, 880, 6, 1.015);
  assert.ok(ultraScale > 1.0 && ultraScale < wideScale);
  assert.ok((3100 * (ultraScale - 1)) / 2 <= 6 + 1e-9);

  // Degenerate inputs safely return 1.0
  assert.equal(model.computeHoverScale(0, 0, 6, 1.015), 1.0);
  assert.equal(model.computeHoverScale(800, 600, 0, 1.015), 1.0);
  assert.equal(model.computeHoverScale(800, 600, 6, 1.0), 1.0);
});

test('masonry layout satisfies non-overlap, bounds, and hover overhang invariants across resolutions', () => {
  const resolutions = [
    { w: 1280, h: 720 },
    { w: 1920, h: 1080 },
    { w: 5120, h: 1440 }
  ];
  const sampleSizes = [
    [2500, 1300], [640, 1000], [1200, 800], [3400, 900],
    [900, 900], [1600, 900], [700, 1100], [1920, 1080],
    [1100, 760], [1400, 1050], [800, 600], [2200, 1200]
  ];
  const gap = 32;

  for (const res of resolutions) {
    for (const count of [1, 2, 3, 5, 9, 12]) {
      const windows = sampleSizes.slice(0, count).map((sz, i) => ({
        address: `0x${(i + 1).toString(16)}`,
        width: sz[0],
        height: sz[1]
      }));
      const layout = model.computeMasonryLayout(windows, res.w, res.h, gap, 32, 16, 16);
      assert.equal(layout.cards.length, count);

      for (let i = 0; i < layout.cards.length; i++) {
        const a = layout.cards[i];
        assert.ok(a.x >= 0 && a.y >= 0, `Card ${i} negative origin at ${res.w}x${res.h}`);
        assert.ok(a.x + a.width <= res.w + 1, `Card ${i} exceeds width at ${res.w}x${res.h}`);
        assert.ok(a.y + a.height <= res.h + 1, `Card ${i} exceeds height at ${res.w}x${res.h}`);

        const scaleA = model.computeHoverScale(a.width, a.height, 6, 1.015);
        const overhangAX = (a.width * (scaleA - 1)) / 2;
        const overhangAY = (a.height * (scaleA - 1)) / 2;
        assert.ok(overhangAX * 2 < gap, 'Two scaled horizontally adjacent cards must leave clearance');
        assert.ok(overhangAY * 2 < gap, 'Two scaled vertically adjacent cards must leave clearance');

        for (let j = i + 1; j < layout.cards.length; j++) {
          const b = layout.cards[j];
          const overlapX = Math.min(a.x + a.width, b.x + b.width) - Math.max(a.x, b.x);
          const overlapY = Math.min(a.y + a.height, b.y + b.height) - Math.max(a.y, b.y);
          assert.ok(overlapX <= 0 || overlapY <= 0, `Cards ${i} and ${j} overlap at ${res.w}x${res.h}`);
        }
      }
    }
  }
});

test('multi-monitor guests, full-block allocation, reorder cycles, and snapshot path safety handle edge cases', () => {
  // Full 10-slot block with occupied windows returns -1
  const fullWs = Array.from({ length: 10 }, (_, i) => ({ id: i + 1, monitorName: 'DP-1' }));
  const fullWins = Array.from({ length: 10 }, (_, i) => ({ address: `0x${(i + 1).toString(16)}`, workspaceId: i + 1, minimized: false }));
  assert.equal(model.nextFreeWorkspaceId(fullWs, fullWins, 0, 10, 1), -1);

  // Cyclic reorder from last to first with gap and across block 1
  const planFirstLast = model.computeWorkspaceReorderPlan([11, 13, 15], 2, 0);
  assert.equal(planFirstLast.changed, true);
  assert.deepEqual(planFirstLast.mapping, { 15: 11, 11: 13, 13: 15 });

  // Single workspace or self-drop is a no-op
  assert.equal(model.computeWorkspaceReorderPlan([1], 0, 0).changed, false);
  assert.equal(model.computeWorkspaceReorderPlan([1, 2], 1, 1).changed, false);

  // Path traversal & null byte rejection for snapshot filenames
  assert.equal(model.safeSnapshotFilename('0x1\u0000'), '');
  assert.equal(model.safeSnapshotFilename('../0x1'), '');
  assert.equal(model.safeSnapshotFilename(''), '');
});
