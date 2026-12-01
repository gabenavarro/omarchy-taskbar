import test from "node:test";
import assert from "node:assert/strict";
import { createRequire } from "node:module";

const require = createRequire(import.meta.url);
const TaskbarModel = require("../../src/models/TaskbarModel.js");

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

test("normalizeAccentMode and isValidHexColor validate inputs", () => {
  assert.equal(TaskbarModel.normalizeAccentMode("wallpaper"), "wallpaper");
  assert.equal(TaskbarModel.normalizeAccentMode("THEME"), "theme");
  assert.equal(TaskbarModel.normalizeAccentMode("neutral"), "neutral");
  assert.equal(TaskbarModel.normalizeAccentMode("custom"), "custom");
  assert.equal(TaskbarModel.normalizeAccentMode("unknown"), "wallpaper");

  assert.equal(TaskbarModel.isValidHexColor("#E3566F"), true);
  assert.equal(TaskbarModel.isValidHexColor("#123"), false);
  assert.equal(TaskbarModel.isValidHexColor("not-hex"), false);
});

test("pickWallpaperAccent picks vibrant wallpaper color and handles edge cases", () => {
  const magickSample = `# ImageMagick pixel enumeration: 8,1,0,255,srgb
0,0: (34,14,34)  #220E22  srgb(13%,5%,13%)
1,0: (88,31,71)  #581F47  srgb(34%,12%,28%)
2,0: (227,86,111)  #E3566F  srgb(88%,33%,43%)
3,0: (225,208,139)  #E1D08B  srgb(88%,81%,54%)`;

  const accent = TaskbarModel.pickWallpaperAccent(magickSample, "#7aa2f7");
  assert.equal(TaskbarModel.isValidHexColor(accent), true);
  // Should select the saturated rose/coral tone rather than near-black #220E22.
  const rgb = TaskbarModel.parseHexColor(accent);
  const hsl = TaskbarModel.rgbToHsl(rgb.r, rgb.g, rgb.b);
  assert.ok(hsl.s >= 0.5);
  assert.ok(hsl.l >= 0.48 && hsl.l <= 0.72);

  // Dark-only palette should still clamp lightness into legible range.
  const darkPalette = "0,0: (10,12,18) #0A0C12 srgb(4%,5%,7%)";
  const clampedDark = TaskbarModel.pickWallpaperAccent(darkPalette, "#7aa2f7");
  const darkRgb = TaskbarModel.parseHexColor(clampedDark);
  const darkHsl = TaskbarModel.rgbToHsl(darkRgb.r, darkRgb.g, darkRgb.b);
  assert.ok(darkHsl.l >= 0.47);

  // Empty output falls back cleanly.
  assert.equal(TaskbarModel.pickWallpaperAccent("", "#112233"), "#112233");
});

test("normalizeWorkspaceNames and serializeTaskbarConfig preserve fields safely", () => {
  const normalized = TaskbarModel.normalizeWorkspaceNames({
    "12": "  Logs \n Tail ",
    "bad": "Ignore",
    "0": "Zero",
    "2": "  ",
    "1": "Code".repeat(10)
  });
  assert.deepEqual(Object.keys(normalized), ["1", "12"]);
  assert.equal(normalized["12"], "Logs Tail");
  assert.equal(normalized["1"].length, 24);
  assert.equal(normalized["1"].endsWith("\u2026"), true);

  const json = TaskbarModel.serializeTaskbarConfig(["firefox"], "wallpaper", "#E3566F", normalized);
  const parsed = JSON.parse(json);
  assert.deepEqual(parsed, {
    pinned: ["firefox"],
    accentMode: "wallpaper",
    customAccentColor: "#E3566F",
    workspaceNames: normalized
  });
});

test("isolation handles invalid activeWorkspaceId, untagged minimized windows, and non-entry windows", () => {
  const windows = [
    { key: "firefox", hasEntry: true, workspaceId: 1, minimized: false, minimizedFrom: -1, activated: false, urgent: false },
    { key: "calc", hasEntry: false, workspaceId: -1, minimized: true, minimizedFrom: -1, activated: false, urgent: false },
    { key: "ghostty", hasEntry: false, workspaceId: 1, minimized: false, minimizedFrom: -1, activated: false, urgent: false },
  ];

  // activeWorkspaceId <= 0 excludes all isolated windows, keeping only pinned items
  const invalidWs = TaskbarModel.buildTaskbarItems(["firefox"], windows, -1, true);
  assert.equal(invalidWs.length, 1);
  assert.equal(invalidWs[0].key, "firefox");
  assert.equal(invalidWs[0].windows.length, 0);
  assert.equal(invalidWs[0].otherWindows.length, 1);

  // Untagged minimized window still attaches when workspaceId >= 1; non-entry unminimized window is excluded
  const validWs = TaskbarModel.buildTaskbarItems([], windows, 1, true);
  assert.deepEqual(validWs.map((item) => item.key), ["firefox", "calc"]);

  assert.equal(TaskbarModel.minimizedFromWorkspace(["omarchy-minimized-from-0", "omarchy-minimized-from--5", "omarchy-minimized-from-7"]), 7);
  assert.equal(TaskbarModel.minimizedFromWorkspace(null), -1);
});

test("malformed inputs and XSS/control-char payloads are neutralized cleanly across helpers", () => {
  assert.deepEqual(TaskbarModel.buildTaskbarItems(null, "not-array", 1, true), []);
  assert.deepEqual(TaskbarModel.normalizeWorkspaceNames(null), {});
  assert.deepEqual(TaskbarModel.normalizeWorkspaceNames(["not", "an", "object"]), {});
  assert.deepEqual(TaskbarModel.claimingEntryId("", null), "");

  const dirty = "\u0000<b>Title\u0007</b>\r\n";
  const safe = TaskbarModel.sanitizeTooltipText(dirty);
  assert.equal(safe, "\u2039b\u203aTitle \u2039/b\u203a");

  assert.equal(TaskbarModel.movePin(["a", "b"], "missing", 1).length, 2);
  assert.deepEqual(TaskbarModel.movePin(["a", "b"], "a", 0), ["a", "b"]);
  assert.deepEqual(TaskbarModel.movePin(["a", "b"], "b", 5), ["a", "b"]);

  const minimalJson = JSON.parse(TaskbarModel.serializeTaskbarConfig(["firefox"], "", "invalid", {}));
  assert.deepEqual(minimalJson, { pinned: ["firefox"] });

  const gray = TaskbarModel.pickWallpaperAccent("0,0: (250,250,250) #FAFAFA srgb(98%,98%,98%)", "#336699");
  assert.equal(TaskbarModel.isValidHexColor(gray), true);
});

