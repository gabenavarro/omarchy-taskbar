import test from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const TaskbarModel = require("../TaskbarModel.js");

test("normalizeId strips .desktop suffix and trims whitespace", () => {
  assert.equal(TaskbarModel.normalizeId("  firefox.desktop "), "firefox");
  assert.equal(TaskbarModel.normalizeId("com.mitchellh.ghostty"), "com.mitchellh.ghostty");
  assert.equal(TaskbarModel.normalizeId(""), "");
});

test("sanitizeTooltipText neutralizes markup and strips control characters", () => {
  const payload = 'App <img src="https://example.invalid/tracker">\n\t<script>alert(1)</script>';
  const sanitized = TaskbarModel.sanitizeTooltipText(payload);
  assert.equal(sanitized.includes("<"), false);
  assert.equal(sanitized.includes(">"), false);
  assert.equal(sanitized.includes("\n"), false);
  assert.equal(sanitized.includes("\t"), false);
  assert.ok(sanitized.includes("\u2039img src=\"https://example.invalid/tracker\"\u203a"));

  const longText = "x".repeat(150);
  const clamped = TaskbarModel.sanitizeTooltipText(longText, 40);
  assert.equal(clamped.length, 40);
  assert.equal(clamped.endsWith("\u2026"), true);
});

test("minimizedFromWorkspace extracts workspace id from Omarchy tag", () => {
  assert.equal(TaskbarModel.minimizedFromWorkspace(["foo", "omarchy-minimized-from-3"]), 3);
  assert.equal(TaskbarModel.minimizedFromWorkspace(["omarchy-minimized-from-abc"]), -1);
  assert.equal(TaskbarModel.minimizedFromWorkspace([]), -1);
});

test("claimingEntryId matches terminal --app-id and org.omarchy.<cmd>", () => {
  const entries = [
    { id: "btop.desktop", execString: "alacritty --app-id=org.omarchy.btop -e btop", command: ["btop"], runInTerminal: true },
    { id: "nvim.desktop", execString: "nvim %F", command: ["/usr/bin/nvim", "%F"], runInTerminal: true },
  ];
  assert.equal(TaskbarModel.claimingEntryId("org.omarchy.btop", entries), "btop");
  assert.equal(TaskbarModel.claimingEntryId("org.omarchy.nvim", entries), "nvim");
  assert.equal(TaskbarModel.claimingEntryId("org.omarchy.unknown", entries), "");
});

test("buildTaskbarItems enforces virtual desktop isolation and tracks otherWindows", () => {
  const pinned = ["firefox", "com.mitchellh.ghostty"];
  const windows = [
    { key: "firefox", hasEntry: true, workspaceId: 1, minimized: false, minimizedFrom: -1, activated: false, urgent: false, title: "Docs" },
    { key: "com.mitchellh.ghostty", hasEntry: true, workspaceId: 2, minimized: false, minimizedFrom: -1, activated: true, urgent: false, title: "Shell 1" },
    { key: "com.mitchellh.ghostty", hasEntry: true, workspaceId: 2, minimized: false, minimizedFrom: -1, activated: false, urgent: true, title: "Shell 2" },
    { key: "spotify", hasEntry: true, workspaceId: 1, minimized: false, minimizedFrom: -1, activated: false, urgent: false, title: "Spotify" },
    { key: "omacalc", hasEntry: true, workspaceId: -1, minimized: true, minimizedFrom: 2, activated: false, urgent: false, title: "Calc" },
    { key: "omawrite", hasEntry: true, workspaceId: -1, minimized: true, minimizedFrom: 1, activated: false, urgent: false, title: "Write" },
    { key: "helper-no-entry", hasEntry: false, workspaceId: 2, minimized: false, minimizedFrom: -1, activated: false, urgent: false, title: "Helper" },
  ];

  const ws2Items = TaskbarModel.buildTaskbarItems(pinned, windows, 2, true);
  assert.deepEqual(
    ws2Items.map((item) => item.key),
    ["firefox", "com.mitchellh.ghostty", "omacalc"],
  );

  const firefox = ws2Items[0];
  assert.equal(firefox.pinned, true);
  assert.equal(firefox.windows.length, 0);
  assert.equal(firefox.otherWindows.length, 1);

  const ghostty = ws2Items[1];
  assert.equal(ghostty.activeCount, 2);
  assert.equal(ghostty.minimizedCount, 0);
  assert.equal(ghostty.focused, true);
  assert.equal(ghostty.urgent, true);

  const calc = ws2Items[2];
  assert.equal(calc.pinned, false);
  assert.equal(calc.activeCount, 0);
  assert.equal(calc.minimizedCount, 1);
});

test("buildTaskbarItems shows all workspaces when isolateWorkspaces is false", () => {
  const pinned = ["firefox"];
  const windows = [
    { key: "firefox", hasEntry: true, workspaceId: 1, minimized: false, minimizedFrom: -1, activated: false, urgent: false },
    { key: "spotify", hasEntry: true, workspaceId: 3, minimized: false, minimizedFrom: -1, activated: false, urgent: false },
  ];
  const items = TaskbarModel.buildTaskbarItems(pinned, windows, 2, false);
  assert.deepEqual(items.map((item) => item.key), ["firefox", "spotify"]);
  assert.equal(items[0].windows.length, 1);
  assert.equal(items[0].otherWindows.length, 0);
});

test("pickNextWindow prefers non-minimized windows and cycles from activated", () => {
  const windows = [
    { minimized: true, activated: false },
    { minimized: false, activated: true },
    { minimized: false, activated: false },
  ];
  assert.equal(TaskbarModel.pickNextWindow(windows), 2);
  assert.equal(TaskbarModel.pickNextWindow([
    { minimized: false, activated: false },
    { minimized: false, activated: false },
  ]), 0);
  assert.equal(TaskbarModel.pickNextWindow([]), -1);
});

test("pinApp, unpinApp, and movePin keep order valid and deduplicated", () => {
  let pins = ["firefox", "chromium", "com.mitchellh.ghostty"];
  pins = TaskbarModel.pinApp(pins, "firefox.desktop");
  assert.deepEqual(pins, ["firefox", "chromium", "com.mitchellh.ghostty"]);

  pins = TaskbarModel.pinApp(pins, "omacalc.desktop");
  assert.deepEqual(pins, ["firefox", "chromium", "com.mitchellh.ghostty", "omacalc"]);

  pins = TaskbarModel.movePin(pins, "omacalc", -2);
  assert.deepEqual(pins, ["firefox", "omacalc", "chromium", "com.mitchellh.ghostty"]);

  pins = TaskbarModel.movePin(pins, "firefox", -1);
  assert.deepEqual(pins, ["firefox", "omacalc", "chromium", "com.mitchellh.ghostty"]);

  pins = TaskbarModel.unpinApp(pins, "chromium");
  assert.deepEqual(pins, ["firefox", "omacalc", "com.mitchellh.ghostty"]);
});
