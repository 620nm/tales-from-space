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
      export { speechOverlays } from './voice';
      export * as voice from './voice';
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
const { documents, cameraViews, claimedCameraKeys, speechOverlays, voice, overlayUi, begin, event } = await import(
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

function makeDoc(sourceMode, maxPanes, allowFullscreen, panes, overrides = {}) {
  const { id = 7, ...dataOverrides } = overrides;
  return {
    id,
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
        ...dataOverrides,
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

test("embedded console renders up to 9 panes, maximizable chrome without fullscreen button, crop, zoom, pan, and 5 switches", () => {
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
  assert.equal(win.window.fullscreen, undefined, "window omits redundant fullscreen prop");
  const addBtn = find(win, "doc/7/1/add-pane");
  assert.equal(addBtn.disabled, true, "9th pane disables + Pane");
  assert.equal(find(win, "doc/7/1/fullscreen"), undefined, "toolbar omits redundant Fullscreen button");
  assert.equal(find(win, "doc/7/1/layout/auto"), undefined, "toolbar omits unused Auto preset");
  assert.ok(find(win, "doc/7/1/layout/3x3")?.class?.includes("btn-selected"));
  assert.ok(find(win, "doc/7/1/layout/2x2")?.class?.includes("btn-ghost"));
  assert.equal(walk(win).filter((n) => n.type === "viewport").length, 9);

  // Floating watch windows suppress claimed camera monitor keys.
  const claimed = claimedCameraKeys(view);
  assert.equal(claimed.size, 9);
  assert.equal(cameraViews(view, claimed).length, 0);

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

test("embedded camera panes share camera and speech projections without sharing UI nodes", () => {
  const paneKeys = [
    "sc/30/1/1", "sc/30/1/2", "sc/30/1/3", "sc/30/1/4", "sc/30/1/5",
    "sc/30/1/6", "sc/30/1/7", "sc/30/1/8", "sc/30/1/9",
  ];
  const selected = [
    "camera-a", "camera-a", "camera-b", "missing-camera", "", "camera-a",
    "camera-b", "camera-a", "camera-b",
  ];
  const panes = paneKeys.map((key, index) => makePane(index + 1, key, selected[index]));
  const cameraRows = [
    { mac: "camera-a", name: "Hallway Cam" },
    { mac: "camera-b", name: "Airlock Cam" },
  ];
  let cameraRowReads = 0;
  const cameras = new Proxy(cameraRows, {
    get(target, property, receiver) {
      if (property === "0" || property === "1") cameraRowReads += 1;
      return Reflect.get(target, property, receiver);
    },
  });

  let speechCameraReads = 0;
  const countSpeechCamera = (speech) => new Proxy(speech, {
    get(target, property, receiver) {
      if (property === "camera") speechCameraReads += 1;
      return Reflect.get(target, property, receiver);
    },
  });
  const sourceSpeech = Array.from({ length: 60 }, (_, index) => ({
    camera: paneKeys[index % paneKeys.length],
    id: index % 9 === 0 ? 0 : index % 7 + 1,
    sequence: index * 7 % 17,
    channel: index % 3 === 0 ? "local" : undefined,
    name: `Speaker ${index % 7 + 1}`,
    text: `Line ${index}`,
    whisper: index % 5 === 0,
  }));
  sourceSpeech[13].camera = undefined;
  const speech = [
    ...sourceSpeech.map(countSpeechCamera),
    countSpeechCamera({ ...sourceSpeech[1] }),
    countSpeechCamera({ ...sourceSpeech[3] }),
    countSpeechCamera({ camera: "", id: 0, sequence: 900, text: "empty-key-zero" }),
    countSpeechCamera({ camera: "other-view", id: 99, sequence: 901, text: "undisclosed-secret" }),
  ];
  const expectedOverlays = new Map(
    panes.map((pane) => [pane.pane_id, speechOverlays(speech, { watch: pane.key })]),
  );
  speechCameraReads = 0;

  const doc = makeDoc("embedded", 9, true, panes, { id: 30, cameras });
  const view = {
    body: true,
    documents: { "30": doc },
    state: { cameras: panes.map((pane) => ({ key: pane.key, label: pane.label })), speech },
  };
  begin();
  const [win] = documents(view);

  assert.equal(cameraRowReads, cameraRows.length, "camera choices read once for all nine panes");
  assert.equal(speechCameraReads, speech.length, "the shared pass reads each speech camera once");
  const paneNodeIds = new Set();
  const overlayNodeRefs = new Set();
  for (const pane of panes) {
    const paneId = `doc/30/1/pane/${pane.pane_id}`;
    const dropdown = find(win, `${paneId}/select`);
    assert.equal(dropdown.value, pane.mac, `${paneId} keeps its current selection, including empty or unknown keys`);
    assert.deepEqual(
      dropdown.children.map(({ value, text }) => ({ value, text })),
      [
        { value: "", text: dropdown.children[0].text },
        ...cameraRows.map(({ mac, name }) => ({ value: mac, text: name })),
      ],
      `${paneId} keeps the blank option and camera order`,
    );
    assert.deepEqual(event({ id: dropdown.id, type: "change", value: "camera-a" }).action, {
      kind: "document",
      document: 30,
      generation: 1,
      act: "select_camera",
      payload: { value: `${pane.pane_id}:camera-a` },
      attach: "value",
    });

    const viewport = find(win, `${paneId}/viewport-wrap`);
    const overlays = viewport.children.slice(1);
    assert.deepEqual(overlays, expectedOverlays.get(pane.pane_id), `${paneId} keeps its scoped speech output`);
    assert.equal(paneNodeIds.has(overlays[0]?.id), false, `${paneId} has pane-local overlay ids`);
    if (overlays[0]) paneNodeIds.add(overlays[0].id);
    for (const overlay of overlays) {
      for (const node of walk(overlay)) {
        assert.equal(overlayNodeRefs.has(node), false, "speech UI nodes are not aliased across panes");
        overlayNodeRefs.add(node);
      }
    }
  }
  assert.equal(
    walk(find(win, "doc/30/1/pane/1/viewport-wrap")).some((node) => node.text === "Line 0"),
    false,
    "speaker id zero stays hidden for a scoped camera",
  );
  assert.equal(
    walk(find(win, "doc/30/1/pane/9/viewport-wrap")).some((node) => node.text === "empty-key-zero"),
    false,
    "empty-key rows do not leak into the ninth watch",
  );
  assert.equal(
    walk(win).some((node) => node.text === "undisclosed-secret"),
    false,
    "speech for an unselected camera does not leak into the monitor",
  );
});

test("monitor speech preserves the empty scope without mounting a viewport", () => {
  const speech = [
    { camera: "", id: 0, sequence: 900, text: "empty-key-zero" },
    { camera: "other", id: 7, sequence: 901, text: "other-key" },
  ];
  const scoped = voice.monitorSpeech(speech, [{ key: "" }, { key: "other" }]);
  assert.deepEqual(scoped(""), speechOverlays(speech, { watch: "" }));
  assert.equal(scoped("").length, 1);
  assert.deepEqual(scoped("unknown"), []);
});

test("pane-count presets filter by max_panes, highlight panes.length, derive columns, and emit set_panes", () => {
  const twoPanes = [makePane(1, "sc/3/1/1"), makePane(2, "sc/3/1/2")];
  const cappedView = {
    body: true,
    documents: { "8": makeDoc("embedded", 4, true, twoPanes, { id: 8 }) },
    state: { cameras: twoPanes.map((p) => ({ key: p.key, label: p.label })), speech: [] },
  };
  begin();
  const [cappedWin] = documents(cappedView);
  assert.ok(find(cappedWin, "doc/8/1/layout/1x1")?.class?.includes("btn-ghost"));
  assert.ok(find(cappedWin, "doc/8/1/layout/2x2")?.class?.includes("btn-ghost"));
  assert.equal(find(cappedWin, "doc/8/1/layout/3x2"), undefined, "3x2 hidden when max_panes = 4");
  assert.equal(find(cappedWin, "doc/8/1/layout/3x3"), undefined, "3x3 hidden when max_panes = 4");
  assert.equal(find(cappedWin, "doc/8/1/grid-row/0")?.children?.length, 2, "2 panes lay out in 2 columns");

  const presets = [
    { key: "1x1", panes: 1, cols: 1 },
    { key: "2x2", panes: 4, cols: 2 },
    { key: "3x2", panes: 6, cols: 3 },
    { key: "3x3", panes: 9, cols: 3 },
  ];
  for (const activePreset of presets) {
    const panes = Array.from({ length: activePreset.panes }, (_, i) => makePane(i + 1, `sc/4/1/${i + 1}`));
    const view = {
      body: true,
      documents: { "9": makeDoc("embedded", 9, true, panes, { id: 9 }) },
      state: { cameras: panes.map((p) => ({ key: p.key, label: p.label })), speech: [] },
    };
    begin();
    const [win] = documents(view);
    assert.equal(
      find(win, "doc/9/1/grid-row/0")?.children?.length,
      activePreset.cols,
      `${activePreset.panes} panes derive ${activePreset.cols} grid columns`,
    );
    for (const preset of presets) {
      const btn = find(win, `doc/9/1/layout/${preset.key}`);
      assert.ok(btn, `preset ${preset.key} renders`);
      const expectedCls = preset.panes === activePreset.panes ? "btn-selected" : "btn-ghost";
      assert.ok(btn.class?.includes(expectedCls), `${preset.key} uses ${expectedCls} at ${activePreset.panes} panes`);
      assert.deepEqual(event({ id: btn.id, type: "activate" }).action, {
        kind: "document",
        document: 9,
        generation: 1,
        act: "set_panes",
        payload: { value: String(preset.panes) },
        attach: "value",
      });
    }
  }
});

test("camera monitor Networking and Logs tabs use shared doc-body wrappers, omit outer Logs section, and localize set_panes", () => {
  const panes = [makePane(1, "sc/5/1/1")];
  const view = {
    body: true,
    documents: {
      "10": makeDoc("embedded", 9, true, panes, {
        id: 10,
        history: [
          {
            tick: 10,
            actor_kind: "root",
            source_name: "Security Camera Console",
            action: "network_join",
            detail: "Central AP",
          },
          {
            tick: 20,
            actor_kind: "root",
            source_name: "Security Camera Console",
            action: "set_panes",
            detail: "4",
          },
        ],
      }),
    },
    state: { cameras: [{ key: "sc/5/1/1", label: "Cam 1" }], speech: [] },
  };

  begin();
  documents(view);

  event({ id: "doc/10/1/tab/network", type: "activate" });
  begin();
  const [netWin] = documents(view);
  const netBody = find(netWin, "doc/10/1/tab/network-body");
  assert.ok(netBody?.class?.includes("doc-body"), "Networking tab wraps content in doc-body");
  assert.ok(find(netWin, "doc/10/1/network/current"));
  assert.ok(find(netWin, "doc/10/1/clients"));
  assert.equal(walk(netWin).filter((n) => n.class?.includes("doc-body")).length, 1);

  event({ id: "doc/10/1/tab/logs", type: "activate" });
  begin();
  const [logsWin] = documents(view);
  const logsBody = find(logsWin, "doc/10/1/tab/logs-body");
  assert.ok(logsBody?.class?.includes("doc-body"), "Logs tab wraps content in doc-body");
  assert.equal(find(logsWin, "doc/10/1/logs"), undefined, "Logs tab omits duplicate outer Section");
  const sections = walk(logsWin).filter((n) => n.class?.includes("section"));
  assert.equal(sections.length, 1, "Logs tab renders a single audit history Section");
  assert.equal(sections[0].id, "doc/10/1/history");
  assert.equal(find(logsWin, "doc/10/1/history/0/action")?.text, "Set pane count to 4");
  assert.equal(find(logsWin, "doc/10/1/history/1/action")?.text, "Connected to Central AP");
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

test("overlay context menu renders appearance icons, label fallback, and suppresses hover card", () => {
  const hover = { kind: "item", name: "Wrench", sprite: "wrench", actions: [] };

  const primaryTree = overlayUi.render({
    body: true,
    state: {
      hover,
      context: [
        {
          name: "Crew Member",
          appearance: "ctx/entity:42",
          sprite: "human_base",
          target: 42,
        },
        {
          name: "Fallback Conduit",
          name_label: { plain: "" },
          sprite: "pipe",
          color: "#33aa55",
          kind: "conduit",
          examine: { Conduit: 5 },
        },
      ],
    },
  });
  assert.equal(find(primaryTree, "hover"), undefined, "hover card suppressed while primary context menu is open");
  const icon0 = find(primaryTree, "context/0/icon");
  assert.equal(icon0?.type, "image");
  assert.equal(icon0?.appearance, "ctx/entity:42");
  assert.equal(icon0?.asset, undefined);
  assert.equal(icon0?.text, "Crew Member");
  assert.deepEqual(icon0?.class, ["icon"]);

  const icon1 = find(primaryTree, "context/1/icon");
  assert.equal(icon1?.type, "image");
  assert.equal(icon1?.asset, "pipe");
  assert.equal(icon1?.appearance, undefined);
  assert.equal(icon1?.text, "Fallback Conduit");
  assert.deepEqual(icon1?.class, ["icon"]);
  assert.ok(icon1?.style?.tint, "sprite fallback preserves conduit tint");
  assert.equal(find(primaryTree, "context/1/use")?.text, "Fallback Conduit");

  const watchTree = overlayUi.render({
    body: true,
    state: {
      cameras: [{ key: "sc/1/1/1", label: "Hallway" }],
      hover,
      context: [
        {
          watch: "sc/1/1/1",
          generation: 3,
          inspect: true,
          name: "Watch Target",
          name_label: { plain: "" },
          appearance: "watch/entity:9",
          examine: { World: { pos: { x: 1, y: 2, z: 0 }, target: 9 } },
        },
      ],
    },
  });
  assert.equal(find(watchTree, "hover"), undefined, "hover card suppressed while watch context menu is open");
  const watchIcon = find(watchTree, "context/0/icon");
  assert.equal(watchIcon?.appearance, "watch/entity:9");
  assert.equal(watchIcon?.text, "Watch Target");
  assert.deepEqual(watchIcon?.class, ["icon"]);
  assert.equal(find(watchTree, "watch/sc/1/1/1/3/context/0/use")?.text, "Watch Target");

  const staleWatchTree = overlayUi.render({
    body: true,
    state: {
      cameras: [],
      hover,
      context: [
        {
          watch: "sc/1/1/1",
          generation: 3,
          inspect: true,
          name: "Stale Target",
        },
      ],
    },
  });
  assert.equal(find(staleWatchTree, "context"), undefined);
  assert.ok(find(staleWatchTree, "hover"), "hover card renders when context menu is null");
});

test("overlay local context classification scans once and preserves row order", () => {
  for (const count of [10, 20]) {
    const rows = Array.from({ length: count }, (_, index) => ({
      name: `Target ${index + 1}`,
      target: index + 1,
    }));
    let indexedReads = 0;
    const context = new Proxy(rows, {
      get(target, property, receiver) {
        if (typeof property === "string" && /^(0|[1-9]\d*)$/.test(property)) indexedReads += 1;
        return Reflect.get(target, property, receiver);
      },
    });
    const rawView = { body: true, state: { context } };
    const tree = overlayUi.render(rawView);

    assert.equal(indexedReads, count * 2, `${count} ordinary rows take one classification and one render read`);
    assert.deepEqual(
      walk(tree).filter((node) => /^context\/\d+\/use$/.test(node.id)).map((node) => node.id),
      Array.from({ length: count }, (_, index) => `context/${index}/use`),
    );
    for (let index = 0; index < count; index += 1) {
      assert.deepEqual(overlayUi.onEvent({ id: `context/${index}/use`, type: "activate" }, rawView).action, {
        kind: "context",
        target: index + 1,
      });
    }
  }
});

test("overlay context marker classification keeps undefined, sparse, and watch-priority behavior", () => {
  const emptyTree = overlayUi.render({ body: true, state: { context: [] } });
  assert.ok(find(emptyTree, "context-close"), "empty local context retains its close press");
  assert.equal(walk(emptyTree).some((node) => /^context\/\d+\/use$/.test(node.id)), false);

  const sparseRows = new Array(2);
  sparseRows[1] = { name: "Sparse target", target: 23 };
  const sparseTree = overlayUi.render({ body: true, state: { context: sparseRows } });
  assert.equal(find(sparseTree, "context/0/use"), undefined);
  assert.equal(find(sparseTree, "context/1/use")?.text, "Sparse target");

  const key = "sc/1/1/1";
  const remote = { active: true, camera: key, generation: 3 };
  const mixedOrders = [
    [
      { remote: key, generation: 3, name: "Remote row", target: 1 },
      { watch: key, generation: 3, name: "Watch row", target: 2 },
    ],
    [
      { watch: key, generation: 3, name: "Watch row", target: 2 },
      { remote: key, generation: 3, name: "Remote row", target: 1 },
    ],
  ];
  for (const context of mixedOrders) {
    const tree = overlayUi.render({
      body: true,
      state: { cameras: [{ key, label: "Hallway" }], context, remote },
    });
    assert.equal(find(tree, "context"), undefined, "watch precedence rejects mixed row identities");
  }

  const invalidCases = [
    { cameras: [{ key, label: "Hallway" }], context: [{ watch: "", generation: 3 }] },
    { cameras: [{ key, label: "Hallway" }], context: [{ watch: key, generation: 0 }] },
    { remote, context: [{ remote: "", generation: 3 }] },
    { remote, context: [{ remote: key, generation: 0 }] },
    { remote, context: [{ generation: 0 }] },
    { remote: { active: true, camera: key, generation: 0 }, context: [{ remote: key, generation: 3 }] },
  ];
  for (const state of invalidCases) {
    const tree = overlayUi.render({ body: true, state });
    assert.equal(find(tree, "context"), undefined, "empty and invalid markers fail closed");
  }
});
