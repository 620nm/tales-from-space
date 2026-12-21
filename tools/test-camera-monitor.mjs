import assert from "node:assert/strict";
import { test } from "node:test";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import "./node/sdk-preamble.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw Error("Pass the engine checkout path.");
const { build } = await import(
  pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js"))
);
const built = await build({
  stdin: {
    contents: `export { documents } from './documents';
      export { cameraViews } from './cameras/watch';
      export { claimedCameraKeys } from './documents/camera-monitor';
      export { default as overlayUi } from './overlay/main';
      export { begin, event } from './view';`,
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true,
  format: "esm",
  platform: "node",
  write: false,
});
const { documents, cameraViews, claimedCameraKeys, overlayUi, begin, event } = await import(
  `data:text/javascript;base64,${Buffer.from(built.outputFiles[0].text).toString("base64")}`,
);

function walk(node, out = []) {
  if (!node || typeof node !== "object") return out;
  out.push(node);
  if (Array.isArray(node.children)) {
    for (const child of node.children) walk(child, out);
  }
  return out;
}

function find(root, id) {
  return walk(root).find((node) => node.id === id);
}

function makeDoc(sourceMode, maxPanes, allowFullscreen, panes) {
  return {
    id: 7,
    generation: 1,
    title: sourceMode === "embedded" ? "Security Camera Console" : "camera_monitor.app",
    state: {
      document: "script",
      channel: sourceMode === "embedded" ? "security_cameras" : "app.camera_monitor",
      status: 2,
      actions: [],
      data: {
        kind: "camera_monitor",
        source_mode: sourceMode,
        network_online: true,
        privileged: sourceMode === "embedded",
        max_panes: maxPanes,
        allow_fullscreen: allowFullscreen,
        cameras: [
          { mac: "02-00-00-00-00-01", name: "Hallway Cam" },
          { mac: "02-00-00-00-00-02", name: "Airlock Cam" },
        ],
        panes,
        network: { mac: "02-00-00-00-00-aa", state: "online", online: true, hubs: [] },
        clients: [],
        history: [],
      },
    },
  };
}

function makePane(id, key, mac = "02-00-00-00-00-01", overrides = {}) {
  return {
    pane_id: id,
    key,
    mac,
    label: `Cam ${id}`,
    online: true,
    color: true,
    sound: false,
    visible_chat: true,
    inspect: true,
    context_menu: true,
    ...overrides,
  };
}

test("embedded console renders up to 9 panes, fullscreen, crop, zoom, pan, and 5 switches", () => {
  const panes = Array.from({ length: 9 }, (_, i) => makePane(i + 1, `sc/1/1/${i + 1}`));
  const view = {
    body: true,
    documents: { "7": makeDoc("embedded", 9, true, panes) },
    state: {
      cameras: panes.map((p) => ({ key: p.key, label: p.label })),
      speech: [],
    },
  };
  begin();
  const [win] = documents(view);
  assert.equal(win.window.maximizable, true);
  assert.equal(win.window.fullscreen, false);
  const addBtn = find(win, "doc/7/1/add-pane");
  assert.equal(addBtn.disabled, true, "9th pane disables + Pane");
  assert.ok(find(win, "doc/7/1/fullscreen"));
  assert.ok(find(win, "doc/7/1/layout/3x3"));
  assert.equal(walk(win).filter((n) => n.type === "viewport").length, 9);

  // Floating watch windows suppress claimed camera monitor keys.
  const claimed = claimedCameraKeys(view);
  assert.equal(claimed.size, 9);
  assert.equal(cameraViews(view, claimed).length, 0);

  // Toggle fullscreen on and re-render.
  event({ id: "doc/7/1/fullscreen", type: "activate" });
  begin();
  const [fsWin] = documents(view);
  assert.equal(fsWin.window.fullscreen, true);

  // Horizontal crop updates viewport prop and pane span class.
  event({ id: "doc/7/1/pane/1/crop-l-inc", type: "activate" });
  event({ id: "doc/7/1/pane/1/crop-r-inc", type: "activate" });
  begin();
  const [cropped] = documents(view);
  const vp1 = find(cropped, "doc/7/1/pane/1/viewport");
  assert.equal(vp1.fit, true);
  assert.equal(vp1.cropLeft, 0.05);
  assert.equal(vp1.cropRight, 0.05);
  // Three more left-crop steps bring visible width to 0.75 -> cam-span-75.
  for (let i = 0; i < 3; i++) event({ id: "doc/7/1/pane/1/crop-l-inc", type: "activate" });
  begin();
  const [croppedMore] = documents(view);
  assert.ok(find(croppedMore, "doc/7/1/pane/1").class.includes("cam-span-75"));

  // Zoom, pan, and reset emit camera_frame actions; reset clears crop.
  assert.deepEqual(event({ id: "doc/7/1/pane/1/zoom-fit", type: "activate" }).action, {
    kind: "camera_frame", camera: "sc/1/1/1", op: "zoom_fit",
  });
  assert.deepEqual(event({ id: "doc/7/1/pane/1/pan-right", type: "activate" }).action, {
    kind: "camera_frame", camera: "sc/1/1/1", op: "pan", dx: 1, dy: 0,
  });
  assert.deepEqual(event({ id: "doc/7/1/pane/1/reset", type: "activate" }).action, {
    kind: "camera_frame", camera: "sc/1/1/1", op: "reset",
  });

  // Switch chip emits toggle_switch for the specific pane and switch.
  const sw = event({ id: "doc/7/1/pane/2/switch/visible_chat", type: "activate" });
  assert.equal(sw.action.act, "toggle_switch");
  assert.equal(sw.action.payload.value, "2:visible_chat");
});

test("laptop camera_monitor.app stays strictly single-pane without fullscreen or layout presets", () => {
  const view = {
    body: true,
    documents: {
      "7": makeDoc("remote_app", 1, false, [
        makePane(1, "sc/2/1/1"),
        makePane(2, "sc/2/1/2"),
      ]),
    },
    state: { cameras: [{ key: "sc/2/1/1", label: "Cam 1" }], speech: [] },
  };
  begin();
  const [win] = documents(view);
  assert.equal(win.window.maximizable, false);
  assert.equal(win.window.fullscreen, undefined);
  assert.equal(find(win, "doc/7/1/fullscreen"), undefined);
  assert.equal(find(win, "doc/7/1/add-pane"), undefined);
  assert.equal(find(win, "doc/7/1/layout/2x2"), undefined);
  assert.equal(walk(win).filter((n) => n.type === "viewport").length, 1);
});

test("overlay renders watch camera context menu gated by inspect", () => {
  const rawView = {
    body: true,
    state: {
      cameras: [{ key: "sc/1/1/1", label: "Hallway" }],
      context: [
        {
          watch: "sc/1/1/1",
          generation: 3,
          inspect: true,
          name: "Table",
          examine: { World: { pos: { x: 1, y: 2, z: 0 }, target: 9 } },
        },
        {
          watch: "sc/1/1/1",
          generation: 3,
          inspect: false,
          name: "Glass",
          examine: { World: { pos: { x: 1, y: 2, z: 0 }, target: 10 } },
        },
      ],
    },
  };
  const tree = overlayUi.render(rawView);
  const closeBtn = find(tree, "watch/sc/1/1/1/3/context-close");
  assert.ok(closeBtn);
  assert.deepEqual(overlayUi.onEvent({ id: closeBtn.id, type: "activate" }, rawView).action, {
    kind: "watch",
    camera: "sc/1/1/1",
    generation: 3,
    action: { kind: "dismiss", panel: "context" },
  });
  const allowed = find(tree, "watch/sc/1/1/1/3/context/0/use");
  assert.equal(Boolean(allowed.disabled), false);
  assert.deepEqual(overlayUi.onEvent({ id: allowed.id, type: "activate" }, rawView).action, {
    kind: "watch",
    camera: "sc/1/1/1",
    generation: 3,
    action: { kind: "examine", target: { World: { pos: { x: 1, y: 2, z: 0 }, target: 9 } } },
  });
  const blocked = find(tree, "watch/sc/1/1/1/3/context/1/use");
  assert.equal(blocked.disabled, true);
  assert.equal(overlayUi.onEvent({ id: blocked.id, type: "activate" }, rawView).action, undefined);
});
