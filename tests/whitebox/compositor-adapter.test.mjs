import test from 'node:test';
import assert from 'node:assert/strict';
import { createRequire } from 'node:module';

const require = createRequire(import.meta.url);
const adapter = require('../../src/models/CompositorAdapter.js');

test('normalizeBackendName and detectCompositor honor override, env, and IPC signatures', () => {
  assert.equal(adapter.normalizeBackendName('I3'), 'sway');
  assert.equal(adapter.normalizeBackendName('generic'), 'wayland');
  assert.equal(adapter.normalizeBackendName('bogus'), 'auto');

  assert.equal(
    adapter.detectCompositor({ HYPRLAND_INSTANCE_SIGNATURE: 'abc', NIRI_SOCKET: '/tmp/niri' }, 'sway'),
    'sway'
  );
  assert.equal(
    adapter.detectCompositor({ OMARCHY_TASKBAR_BACKEND: 'niri', HYPRLAND_INSTANCE_SIGNATURE: 'abc' }, 'auto'),
    'niri'
  );
  assert.equal(
    adapter.detectCompositor({ HYPRLAND_INSTANCE_SIGNATURE: 'abc', NIRI_SOCKET: '/tmp/niri' }, 'auto'),
    'hyprland'
  );
  assert.equal(
    adapter.detectCompositor({ NIRI_SOCKET: '/tmp/niri', SWAYSOCK: '/tmp/sway' }, 'auto'),
    'niri'
  );
  assert.equal(adapter.detectCompositor({ SWAYSOCK: '/tmp/sway' }, 'auto'), 'sway');
  assert.equal(adapter.detectCompositor({ I3SOCK: '/tmp/i3' }, 'auto'), 'sway');
  assert.equal(adapter.detectCompositor({ WAYLAND_DISPLAY: 'wayland-1' }, 'auto'), 'wayland');
  assert.equal(adapter.detectCompositor({}, 'auto'), 'wayland');

  assert.equal(adapter.backendQmlFile('hyprland'), 'HyprlandBackend.qml');
  assert.equal(adapter.backendQmlFile('niri'), 'NiriBackend.qml');
  assert.equal(adapter.backendQmlFile('sway'), 'SwayBackend.qml');
  assert.equal(adapter.backendQmlFile('wayland'), 'WaylandBackend.qml');
});

test('defaultCapabilities reflect per-compositor feature support accurately', () => {
  const hypr = adapter.defaultCapabilities('hyprland');
  assert.equal(hypr.aeroPeek, true);
  assert.equal(hypr.workspaceReorder, true);
  assert.equal(hypr.minimize, true);

  const niri = adapter.defaultCapabilities('niri');
  assert.equal(niri.workspaces, true);
  assert.equal(niri.workspaceReorder, true);
  assert.equal(niri.minimize, false);
  assert.equal(niri.aeroPeek, false);

  const sway = adapter.defaultCapabilities('sway');
  assert.equal(sway.workspaces, true);
  assert.equal(sway.minimize, true);
  assert.equal(sway.workspaceReorder, false);

  const wl = adapter.defaultCapabilities('wayland');
  assert.equal(wl.workspaces, false);
  assert.equal(wl.windowGeometry, false);
  assert.equal(wl.minimize, true);
});

test('toHexAddress and fileUrl format identifiers and paths safely', () => {
  assert.equal(adapter.toHexAddress(42), '0x2a');
  assert.equal(adapter.toHexAddress('255'), '0xff');
  assert.equal(adapter.toHexAddress('0xAbCd'), '0xabcd');
  assert.equal(adapter.toHexAddress('not-hex'), '');
  assert.equal(adapter.toHexAddress(-1), '');

  assert.equal(adapter.fileUrl('/tmp/my icon.png'), 'file:///tmp/my%20icon.png');
  assert.equal(adapter.fileUrl('file:///already/url.png'), 'file:///already/url.png');
  assert.equal(adapter.fileUrl('image://icon/firefox'), 'image://icon/firefox');
});

test('matchWaylandToplevels pairs windows deterministically without duplicating or matching child dialogs', () => {
  const tlDialog = { appId: 'firefox', title: 'Preferences', parent: {}, activated: false };
  const tl1 = { appId: 'Firefox', title: 'Docs', parent: null, activated: false };
  const tl2 = { appId: 'firefox', title: 'Docs', parent: null, activated: true };
  const tl3 = { appId: 'com.mitchellh.ghostty', title: '~/rdp', parent: null, activated: false };

  const wins = [
    { appId: 'firefox', title: 'Docs', activated: true },
    { appId: 'firefox', title: 'Preferences', activated: false },
    { appId: 'com.mitchellh.ghostty', title: 'other', activated: false }
  ];

  const matched = adapter.matchWaylandToplevels(wins, [tlDialog, tl1, tl2, tl3]);
  assert.equal(matched[0], tl2);
  assert.equal(matched[1], tl1); // FIFO fallback skips already-used tl2 and ignores tlDialog
  assert.equal(matched[2], tl3);
});

test('Niri event reducer, normalizer, and action builders handle multi-output state and validate args', () => {
  let state = adapter.createNiriState();
  state = adapter.reduceNiriEvent(state, {
    WorkspacesChanged: {
      workspaces: [
        { id: 10, idx: 1, name: 'code', output: 'DP-1', is_active: true, is_focused: true },
        { id: 11, idx: 2, name: null, output: 'DP-1', is_active: false, is_focused: false },
        { id: 20, idx: 1, name: 'chat', output: 'DP-2', is_active: true, is_focused: false }
      ]
    }
  });
  state = adapter.reduceNiriEvent(state, {
    WindowsChanged: {
      windows: [
        {
          id: 501,
          app_id: 'firefox',
          title: 'Mozilla Firefox',
          workspace_id: 10,
          is_focused: true,
          is_floating: false,
          layout: {
            tile_pos_in_workspace_view: [120, 40],
            tile_size: [1400, 900],
            window_size: [1396, 896]
          }
        },
        {
          id: 502,
          app_id: 'ghostty',
          title: 'Terminal',
          workspace_id: 11,
          is_focused: false,
          is_floating: true,
          layout: { window_size: [800, 600] }
        }
      ]
    }
  });
  state = adapter.reduceNiriEvent(state, {
    WindowOpenedOrChanged: {
      window: {
        id: 503,
        app_id: 'ghostty',
        title: 'Build',
        workspace_id: 10,
        is_focused: true,
        is_floating: false,
        layout: { tile_size: [700, 900] }
      }
    }
  });
  state = adapter.reduceNiriEvent(state, { WindowClosed: { id: 502 } });

  const tl503 = { appId: 'ghostty', title: 'Build', parent: null, activated: true };
  const norm = adapter.normalizeNiriData(
    state.workspaces,
    state.windows,
    'DP-1',
    [tl503],
    (id) => ({ key: id, hasEntry: true, defaultName: id })
  );

  assert.equal(state.focusedOutput, 'DP-1');
  assert.equal(norm.block, 0);
  assert.equal(norm.activeWorkspaceId, 1);
  assert.equal(norm.workspaces.length, 3);
  assert.equal(norm.modes[1], 'scrolling');
  assert.equal(norm.windows.length, 2);

  const w501 = norm.windows.find((w) => w.nativeId === 501);
  const w503 = norm.windows.find((w) => w.nativeId === 503);
  assert.equal(w501.activated, false);
  assert.equal(w501.x, 120);
  assert.equal(w501.width, 1400);
  assert.equal(w503.activated, true);
  assert.equal(w503.address, '0x1f7');
  assert.equal(w503.wayland, tl503);

  assert.deepEqual(adapter.buildNiriActionArgs('focusWindow', { windowId: 503 }), [
    'niri', 'msg', 'action', 'focus-window', '--id', '503'
  ]);
  assert.deepEqual(
    adapter.buildNiriActionArgs('moveWindowToWorkspace', { windowId: 503, targetIndex: 2, follow: false }),
    ['niri', 'msg', 'action', 'move-window-to-workspace', '--window-id', '503', '--focus', 'false', '2']
  );
  assert.deepEqual(adapter.buildNiriActionArgs('reorderWorkspace', { fromIndex: 1, toIndex: 3 }), [
    'niri', 'msg', 'action', 'move-workspace-to-index', '--reference', '1', '3'
  ]);
  assert.deepEqual(adapter.buildNiriActionArgs('focusWindow', { windowId: '503; rm -rf' }), []);
});

test('parseSwayTree extracts outputs, workspaces, floating/XWayland views, scratchpad, and builds safe commands', () => {
  const sampleTree = {
    nodes: [
      {
        type: 'output',
        name: '__i3',
        rect: { x: 0, y: 0, width: 0, height: 0 },
        nodes: [
          {
            type: 'workspace',
            name: '__i3_scratch',
            floating_nodes: [
              {
                id: 901,
                type: 'floating_con',
                app_id: 'org.gnome.Nautilus',
                name: 'Files',
                focused: false,
                rect: { x: 200, y: 150, width: 900, height: 600 }
              }
            ]
          }
        ]
      },
      {
        type: 'output',
        name: 'eDP-1',
        focused: true,
        current_workspace: '1',
        rect: { x: 0, y: 0, width: 1920, height: 1080 },
        nodes: [
          {
            type: 'workspace',
            num: 1,
            name: '1',
            visible: true,
            focused: true,
            nodes: [
              {
                type: 'con',
                nodes: [
                  {
                    id: 101,
                    type: 'con',
                    app_id: 'firefox',
                    name: 'Home',
                    focused: true,
                    fullscreen_mode: 0,
                    rect: { x: 0, y: 30, width: 1200, height: 1050 }
                  }
                ],
                floating_nodes: []
              }
            ],
            floating_nodes: [
              {
                id: 102,
                type: 'floating_con',
                app_id: null,
                window_properties: { class: 'XTerm', title: 'x11-term' },
                focused: false,
                fullscreen_mode: 1,
                rect: { x: 100, y: 100, width: 640, height: 480 }
              }
            ]
          },
          {
            type: 'workspace',
            num: -1,
            name: 'notes',
            visible: false,
            focused: false,
            nodes: [],
            floating_nodes: []
          }
        ]
      }
    ]
  };

  const tlFirefox = { appId: 'firefox', title: 'Home', parent: null, activated: true };
  const parsed = adapter.parseSwayTree(
    sampleTree,
    'eDP-1',
    { '901': 1 },
    [tlFirefox],
    (id) => ({ key: id, hasEntry: true, defaultName: id })
  );

  assert.equal(parsed.activeWorkspaceId, 1);
  assert.equal(parsed.focusedMonitorName, 'eDP-1');
  assert.equal(parsed.workspaces.length, 2);
  const notesWs = parsed.workspaces.find((w) => w.name === 'notes');
  assert.ok(notesWs.id >= 100);

  const w101 = parsed.windows.find((w) => w.conId === 101);
  const w102 = parsed.windows.find((w) => w.conId === 102);
  const w901 = parsed.windows.find((w) => w.conId === 901);
  assert.equal(w101.wayland, tlFirefox);
  assert.equal(w101.isFloating, false);
  assert.equal(w102.appId, 'XTerm');
  assert.equal(w102.isFloating, true);
  assert.equal(w102.fullscreen, true);
  assert.equal(w901.minimized, true);
  assert.equal(w901.minimizedFrom, 1);

  assert.equal(adapter.buildSwayDispatch('focusWindow', { conId: 901, minimized: true }), '[con_id=901] scratchpad show; [con_id=901] focus');
  assert.equal(adapter.buildSwayDispatch('minimizeWindow', { conId: 101 }), '[con_id=101] move scratchpad');
  assert.equal(adapter.buildSwayDispatch('focusWorkspace', { workspaceName: 'notes' }), 'workspace "notes"');
  assert.equal(adapter.buildSwayDispatch('focusWorkspace', { workspaceName: 'bad"; exec x' }), '');
  assert.equal(adapter.buildSwayDispatch('moveWindowToWorkspace', { conId: 101, workspaceNum: 3, follow: false }), '[con_id=101] move container to workspace number 3');
});

test('Niri incremental events update workspace activation, focus, and ignore unknown/invalid payloads', () => {
  let state = adapter.createNiriState();
  state = adapter.reduceNiriEvent(state, {
    WorkspacesChanged: {
      workspaces: [
        { id: 10, idx: 1, output: 'DP-1', is_active: true, is_focused: true },
        { id: 11, idx: 2, output: 'DP-1', is_active: false, is_focused: false },
        { id: 20, idx: 1, output: 'DP-2', is_active: true, is_focused: false }
      ]
    }
  });
  state = adapter.reduceNiriEvent(state, {
    WindowsChanged: {
      windows: [
        { id: 1, app_id: 'ghostty', title: 'One', workspace_id: 10, is_focused: true },
        { id: 2, app_id: 'firefox', title: 'Two', workspace_id: 11, is_focused: false }
      ]
    }
  });

  // Switch active workspace on DP-2 without shifting seat focus
  state = adapter.reduceNiriEvent(state, { WorkspaceActivated: { id: 20, focused: false } });
  assert.equal(state.focusedOutput, 'DP-1');

  // Switch active workspace on DP-1 with focus
  state = adapter.reduceNiriEvent(state, { WorkspaceActivated: { id: 11, focused: true } });
  assert.equal(state.workspaces.find((w) => w.id === 11).is_active, true);
  assert.equal(state.workspaces.find((w) => w.id === 10).is_active, false);

  state = adapter.reduceNiriEvent(state, { WorkspaceActiveWindowChanged: { workspace_id: 11, active_window_id: 2 } });
  assert.equal(state.workspaces.find((w) => w.id === 11).active_window_id, 2);

  state = adapter.reduceNiriEvent(state, { WindowFocusChanged: { id: null } });
  assert.equal(state.windows.some((w) => w.is_focused), false);

  // Unknown event is safely ignored
  const unchanged = adapter.reduceNiriEvent(state, { KeyboardLayoutsChanged: {} });
  assert.equal(unchanged.windows.length, 2);

  // Command injection rejection on Niri actions
  assert.deepEqual(adapter.buildNiriActionArgs('moveWindowToWorkspace', { windowId: -1, targetIndex: 2 }), []);
  assert.deepEqual(adapter.buildNiriActionArgs('focusWorkspace', { workspaceIndex: 0 }), []);
  assert.deepEqual(adapter.buildNiriActionArgs('unknownAction', { windowId: 1 }), []);
});

test('Sway deeply nested split containers, XWayland instance fallback, and injection defense work cleanly', () => {
  const nestedTree = {
    nodes: [
      {
        type: 'output',
        name: '__i3',
        nodes: [
          {
            type: 'workspace',
            name: '__i3_scratch',
            floating_nodes: [
              { id: 700, type: 'floating_con', app_id: '', window_properties: { instance: 'legacy-term' }, rect: { x: 0, y: 0, width: 500, height: 400 } }
            ]
          }
        ]
      },
      {
        type: 'output',
        name: 'HDMI-A-1',
        focused: false,
        current_workspace: '2',
        rect: { x: 1920, y: 0, width: 1920, height: 1080 },
        nodes: [
          {
            type: 'workspace',
            num: 2,
            name: '2',
            visible: true,
            nodes: [
              {
                type: 'con',
                nodes: [
                  {
                    type: 'con',
                    nodes: [
                      { id: 201, type: 'con', app_id: 'foot', name: 'Nested', focused: true, rect: { x: 1920, y: 0, width: 960, height: 1080 } }
                    ],
                    floating_nodes: []
                  }
                ],
                floating_nodes: []
              }
            ],
            floating_nodes: []
          }
        ]
      }
    ]
  };

  const parsed = adapter.parseSwayTree(nestedTree, 'HDMI-A-1', {}, null, null);
  assert.equal(parsed.activeWorkspaceId, 2);
  const foot = parsed.windows.find((w) => w.conId === 201);
  const scratch = parsed.windows.find((w) => w.conId === 700);
  assert.equal(foot.workspaceId, 2);
  assert.equal(scratch.appId, 'legacy-term');
  assert.equal(scratch.minimized, true);
  assert.equal(scratch.minimizedFrom, 2); // falls back to activeWorkspaceId

  assert.equal(adapter.buildSwayDispatch('focusWorkspace', { workspaceName: 'a\\b' }), '');
  assert.equal(adapter.buildSwayDispatch('focusWorkspace', { workspaceName: 'bad\nexec' }), '');
  assert.equal(adapter.buildSwayDispatch('focusWindow', { conId: '201] kill; [con_id=1' }), '');
});
