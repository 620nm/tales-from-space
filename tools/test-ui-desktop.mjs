import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { testDesktopFiles } from "./node/desktop-files.mjs";
import { testStationAi } from "./node/desktop-station-ai.mjs";
import { test } from "node:test";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import "./node/sdk-preamble.mjs";
import { checkDesktopHandover } from "./node/desktop-handover.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw Error("Pass the engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const built = await build({
  stdin: {
    contents: `export { readoutText } from './labels';
      export { default as overlay } from "./overlay/main";
      export { desktopPane } from './documents-desktop';
      export { airAlarmBody } from './documents/air-alarm';
      export { remoteWindowKey } from './documents';
      export { default as hud, renderGameplayHud } from './main';
      export { stationAiPanel } from './documents/station-ai';
      export { chatPanel } from './chat';
      export { documentPrefix, remoteHudScope } from './hud-scope';
      export { workspaceRules } from './theme/workspace';
      export { programSlotRows, programResetDialog } from './files-programs';
      export { filePanes } from './files';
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
const {
  readoutText,
  desktopPane,
  airAlarmBody,
  overlay,
  remoteWindowKey,
  hud,
  renderGameplayHud,
  stationAiPanel,
  chatPanel,
  documentPrefix,
  remoteHudScope,
  workspaceRules,
  programSlotRows,
  programResetDialog,
  filePanes,
  begin,
  event,
} = await import(
  `data:text/javascript;base64,${Buffer.from(built.outputFiles[0].text).toString("base64")}`,
);

function walkNodes(node, out = []) {
  if (!node || typeof node !== "object") return out;
  out.push(node);
  if (Array.isArray(node.children)) {
    for (const child of node.children) walkNodes(child, out);
  }
  return out;
}

testDesktopFiles({ programSlotRows, programResetDialog, filePanes, begin, event, walkNodes });
testStationAi({ hud, stationAiPanel, walkNodes });

test("air alarm groups actions in one pass and keeps typed choices in both sections", async () => {
  const url = new URL("../ui/fixtures/device-workspace/air-alarm-open.json", import.meta.url);
  const doc = JSON.parse(await readFile(url, "utf8")).view.documents["1"];
  const data = doc.state.script.data;
  const { actions } = data;
  Object.assign(actions[0], { max_length: 0, input_label: actions.at(-1).input_label });
  let visits = 0;
  data.actions = new Proxy(actions, { get(rows, key) {
    if (typeof key === "string" && /^\d+$/.test(key)) visits++;
    return rows[key];
  } });
  begin();
  const nodes = airAlarmBody("alarm", doc, data, true).flatMap((node) => walkNodes(node));
  assert.equal(visits, actions.length);
  assert.ok(nodes.some((n) => n.id === "alarm/act/mode_filtering/value"));
});

test("collapsed chat stops at the newest 40 matches and keeps original log keys", () => {
  begin();
  const rows = Array.from({ length: 64 }, (_, i) => ({ text: String(i), kind: i === 61 ? "system" : "ooc" }));
  rows[62].sequence = 810;
  delete rows[59];
  let oldestRead = rows.length;
  const log = new Proxy(rows, {
    get(target, key, receiver) {
      if (typeof key === "string" && /^\d+$/.test(key)) oldestRead = Math.min(oldestRead, Number(key));
      return Reflect.get(target, key, receiver);
    },
  });
  const [panel] = chatPanel({ state: {}, log }, { mode: "ooc" });
  const ids = walkNodes(panel).map((node) => node.id).filter((id) => /^log\/\d+$/.test(id));
  const matching = rows.flatMap((row, i) => row.kind === "ooc" ? ["log/" + (row.sequence ?? i)] : []);
  assert.deepEqual(ids, matching.slice(-40));
  assert.equal(oldestRead, 22);
});

test("readout text hides arbitrary JSON and resolves only explicit labels", () => {
  const cases = [
    ["missing", undefined, ""],
    ["object", { private: "object payload" }, ""],
    ["array", ["private array payload"], ""],
    ["number", 42, "42"],
    ["explicit label", { plain: "Explicit value" }, "Explicit value"],
  ];
  for (const [name, value, expected] of cases) {
    assert.equal(readoutText(value), expected, `${name} readout`);
  }
});

test("watch origins survive withdrawal and reordering until their camera closes", () => {
  function origins(...keys) {
    const view = {
      body: false, documents: {}, log: [], viewport: { width: 1440, height: 960 },
      state: { cameras: keys.map(key => ({ key, label: key })) },
    };
    hud.onView(view);
    const nodes = walkNodes(hud.render(view));
    return nodes.filter(node => node.id?.startsWith("watch-origin/")).map(node => {
      const { right, top } = node.style;
      return [node.id, right, top];
    });
  }

  const initial = origins("eyes", "left", "right", "rear");
  assert.equal(new Set(initial.map(([, x, y]) => `${x},${y}`)).size, 4);
  const [eyes, left, right, rear] = initial;
  assert.deepEqual(origins("left", "right", "rear"), [left, right, rear]);
  assert.deepEqual(origins("rear", "right", "left"), [rear, right, left]);
  assert.deepEqual(origins("rear", "new", "left", "right"), [
    rear, ["watch-origin/new", ...eyes.slice(1)], left, right,
  ]);
  assert.deepEqual(origins(), []);
  assert.deepEqual(origins("right"), [["watch-origin/right", ...eyes.slice(1)]]);
  origins();
});

test("laptop desktop renders interactive remote viewport and full re-rendered HUD inside inner content", () => {
  const cameraKey = "android_AND-0001";
  const view = {
    body: true,
    state: {
      identity: { you: 1, name: "Operator" },
      remote: {
        generation: 1,
        active: true,
        camera: cameraKey,
        label: "android shell",
        body: true,
        state: {
          identity: { you: 1, name: "android shell" },
          inventory: {
            receipt: 1,
            active: 0,
            hands: [{ name: "wrench", sprite: "wrench" }, null],
            held: [null, null],
            equipment: [],
          },
          targets: {
            base: "target_doll",
            zones: [{ id: "chest", label: "chest", sprite: "target_chest", rect: [0.34, 0.31, 0.28, 0.28] }],
          },
          target: { zone: 0 },
          bodyStatus: {
            state: { controllable: true, animate: true, label: "Standing" },
            can_respawn: false,
          },
          throwing: false,
          inspections: [],
        },
        documents: {},
        log: [{ name: "android shell", text: "Systems online." }],
      },
    },
    documents: {},
    log: [],
  };
  const doc = { id: 1, generation: 1, title: "laptop", owner_sprite: "laptop_on" };
  const scriptState = {
    document: "script",
    status: 2,
    actions: [{ id: "close_app", max_bytes: 0 }, { id: "power", max_bytes: 0 }],
    data: {
      kind: "desktop",
      powered: true,
      apps: [],
      active_app: {
        app: "android",
        camera_key: cameraKey,
        target_id: "AND-0001",
        target_name: "android shell",
      },
    },
  };
  begin();
  const root = desktopPane("doc/1/1", doc, scriptState, true, undefined, view, renderGameplayHud);
  const all = walkNodes(root);
  const stage = all.find((n) => n.id === "doc/1/1/remote-stage");
  assert.ok(stage, "remote stage mounts inside laptop desktop pane");
  assert.ok(stage.class?.includes("remote-screen-stage"), "remote stage carries remote-screen-stage class");
  assert.ok(!stage.class?.includes("pane"), "remote stage does not inherit pane's 560px maxWidth clamp");
  const stageRule = workspaceRules.find((r) => r.class === "remote-screen-stage");
  assert.equal(stageRule?.props.maxWidth, "100%", "remote-screen-stage expands to full window width");
  assert.equal(stageRule?.props.minWidth, 0, "remote-screen-stage clears minWidth");
  assert.equal(stageRule?.props.padding, 0, "remote-screen-stage has zero padding");

  const viewport = all.find((n) => n.type === "viewport" && n.camera === cameraKey);
  assert.ok(viewport, "interactive viewport renders inside laptop desktop pane");
  assert.equal(viewport.interactive, true, "remote android viewport is marked interactive");

  const hudLayer = all.find((n) => n.id === "doc/1/1/remote-hud");
  assert.ok(hudLayer, "re-rendered HUD layer mounts inside laptop stage");
  assert.ok(!hudLayer.class?.includes("pane"), "remote HUD layer does not inherit pane constraints");
  const hudNodes = walkNodes(hudLayer);
  const hudIds = new Set(hudNodes.map((n) => n.id));
  assert.ok(hudIds.has(`remote/1/${cameraKey}/hud-comms`), "remote HUD includes chat/comms panel");
  assert.ok(hudIds.has(`remote/1/${cameraKey}/hud-controls`), "remote HUD includes hands/doll/actions controls");
  assert.ok(hudIds.has(`remote/1/${cameraKey}/i1/hand/0/pick`), "remote HUD renders android hands");
  assert.ok(hudIds.has(`remote/1/${cameraKey}/doll`), "remote HUD renders android target doll");
  assert.ok(!hudIds.has(`remote/1/${cameraKey}/chat-channel`), "remote HUD omits OOC channel selector");
  assert.equal(hudNodes.length, hudIds.size, "remote HUD node IDs are unique");

  const useSelf = event({ type: "click", id: `remote/1/${cameraKey}/use_self` });
  assert.deepEqual(useSelf, {
    action: { kind: "remote", camera: cameraKey, generation: 1, action: { kind: "use_self" } },
  });
  const rest = event({ type: "click", id: `remote/1/${cameraKey}/rest` });
  assert.deepEqual(rest, {
    action: { kind: "remote", camera: cameraKey, generation: 1, action: { kind: "set_resting", on: true } },
  });
  const aim = event({ type: "click", id: `remote/1/${cameraKey}/zone/chest` });
  assert.deepEqual(aim, {
    action: { kind: "remote", camera: cameraKey, generation: 1, action: { kind: "zone", zone: "chest" } },
  });
});

test("context presses stay with the displayed generation, including conduit and close", () => {
  const camera = "bay/left";
  const remote = { camera, active: true, generation: 7 };
  const row = { name: "tool", target: 17, remote: camera, generation: 7 };
  const examine = { Conduit: 3 };
  const context = [row, { ...row, kind: "conduit", examine }];
  const view = { state: { remote, context } };
  const ids = (state) => walkNodes(overlay.render({ state })).map((node) => node.id);
  const click = (id) => overlay.onEvent({ type: "click", id }, view).action;
  const prefix = `remote/7/${camera}/`;
  assert.ok(ids(view.state).includes(prefix + "context/0/use"));
  for (const [id, action] of [
    ["context/0/use", { kind: "context", target: 17 }],
    ["context/1/use", { kind: "examine", target: examine }],
    ["context-close", { kind: "dismiss", panel: "context" }],
  ]) {
    assert.deepEqual(click(prefix + id), { kind: "remote", camera, generation: 7, action });
  }
  for (const state of [
    { context }, { context, remote: { ...remote, generation: 8 } },
    { context, remote: { ...remote, active: false } },
    { context: [row, { name: "other" }], remote },
    { context: [{ ...row, generation: undefined }], remote },
  ]) {
    assert.ok(!ids(state).includes("context"));
    assert.equal(click(prefix + "context-close"), undefined);
  }
  ids({ context: [{ name: "tool", target: 17 }] });
  assert.equal(click(prefix + "context/0/use"), undefined);
  assert.deepEqual(click("context/0/use"), { kind: "context", target: 17 });
});

const NODE_ID_RE = /^[a-zA-Z0-9_:/.-]{1,128}$/;

function assertValidUniqueTreeIds(root, label) {
  const seen = new Set();
  for (const node of walkNodes(root)) {
    assert.equal(typeof node.id, "string", `${label}: node has string id`);
    assert.ok(
      NODE_ID_RE.test(node.id) && !node.id.includes(".."),
      `${label}: valid NodeId <= 128 bytes (${node.id.length}B): ${node.id}`,
    );
    assert.ok(!seen.has(node.id), `${label}: duplicate node id ${node.id}`);
    seen.add(node.id);
    if (node.window) {
      assert.ok(
        NODE_ID_RE.test(node.window.key) && !node.window.key.includes(".."),
        `${label}: valid window.key: ${node.window.key}`,
      );
      if (node.window.close) {
        assert.ok(
          NODE_ID_RE.test(node.window.close) && !node.window.close.includes(".."),
          `${label}: valid window.close: ${node.window.close}`,
        );
      }
    }
    if (node.split) {
      assert.ok(
        NODE_ID_RE.test(node.split.key) && !node.split.key.includes(".."),
        `${label}: valid split.key: ${node.split.key}`,
      );
    }
  }
}

function makeLaptopDoc(id, cameraKey) {
  return {
    id,
    generation: 1,
    title: "laptop",
    owner_sprite: "laptop_on",
    state: {
      document: "script",
      status: 2,
      actions: [{ id: "close_app", max_bytes: 0 }, { id: "power", max_bytes: 0 }],
      data: {
        kind: "desktop",
        powered: true,
        apps: [],
        active_app: {
          app: "android",
          camera_key: cameraKey,
          target_id: "AND-0001",
          target_name: "android shell",
        },
      },
    },
  };
}

function makeShelfDoc(id, generation, title, item) {
  return {
    id,
    generation,
    title,
    owner_sprite: "vending_youtool",
    state: {
      document: "script",
      status: 2,
      actions: [{ id: "vend", max_bytes: 64 }],
      data: {
        kind: "shelf",
        products: [
          {
            item,
            label: "Wrench",
            sprite: "wrench",
            stock: 4,
            category: "Tools",
          },
        ],
      },
    },
  };
}

function makeFilesDoc(id, generation, binding, body, revision = 1, saveAck = undefined) {
  return {
    id,
    generation,
    title: "Terminal",
    owner_sprite: "laptop_on",
    state: {
      name: "Terminal",
      status: 2,
      stores: [
        {
          binding,
          key: "host",
          owner: "tool",
          drive: "host",
          label: { plain: "Host" },
          used: 16,
          capacity: 4096,
          count: 1,
          count_cap: 16,
        },
      ],
      files: [
        {
          binding,
          store: "host",
          uid: 7,
          name: "main",
          ext: "disl",
          size: body.length,
          open: true,
        },
      ],
      open: {
        binding,
        store: "host",
        uid: 7,
        name: "main",
        ext: "disl",
        body,
        revision,
      },
      editor: {
        body,
        read_only: false,
        byte_budget: 4096,
        markers: [],
        revision,
        bound: true,
      },
      ...(saveAck ? { save_ack: saveAck } : {}),
    },
  };
}

test("remote viewport speech renders viewport-anchored runechat, skips speaker 0, and coexists with progress and primary speech", () => {
  const cameraKey = "android_AND-0001";
  const view = {
    body: true,
    state: {
      identity: { you: 101, name: "Operator" },
      speech: [
        { id: 101, sequence: 1, name: "Operator", text: "Primary speech" },
      ],
      remote: {
        generation: 1,
        active: true,
        camera: cameraKey,
        label: "android shell",
        body: true,
        state: {
          identity: { you: 4294967296, name: "android shell" },
          progress: [{ job: 2, sequence: 1, ms: 2500 }],
          speech: [
            { id: 0, sequence: 1, name: "Intercom", text: "Undisclosed radio" },
            { id: 101, sequence: 1, name: "Operator", text: "Shared speaker id in remote" },
            { id: 4294967296, sequence: 2, name: "android shell", text: "Remote hello" },
            {
              id: 4294967296,
              sequence: 3,
              channel: "common",
              name: "android shell",
              text: "Quiet note",
              whisper: true,
            },
          ],
        },
        documents: {},
        log: [],
      },
    },
    documents: {
      "1": makeLaptopDoc(1, cameraKey),
    },
    log: [],
  };

  const tree = hud.render(view);
  assertValidUniqueTreeIds(tree, "remote speech tree");

  const all = walkNodes(tree);
  const primaryStack = all.find((n) => n.id === "speech/101");
  assert.ok(primaryStack, "primary speech stack keeps primary node id");
  assert.equal(primaryStack.anchor, "101", "primary speech anchors to primary entity");

  const remoteHud = all.find((n) => n.id === "doc/1/1/remote-hud");
  assert.ok(remoteHud, "remote HUD layer mounts");
  const remoteNodes = walkNodes(remoteHud);

  assert.ok(
    remoteNodes.some((n) => n.id === `remote/1/${cameraKey}/progress-strip`),
    "remote progress strip still renders alongside remote speech",
  );
  assert.equal(
    remoteNodes.find((n) => n.id === `remote/1/${cameraKey}/speech/0`),
    undefined,
    "undisclosed speaker id 0 is omitted from remote overhead speech",
  );

  const sharedRemoteStack = remoteNodes.find((n) => n.id === `remote/1/${cameraKey}/speech/101`);
  assert.ok(sharedRemoteStack, "remote speaker stack is scoped to avoid primary collision");
  assert.deepEqual(sharedRemoteStack.class, ["rune-stack"]);
  assert.equal(sharedRemoteStack.anchor, `viewport:${cameraKey}:101`);
  assert.equal(sharedRemoteStack.children?.[0]?.id, `remote/1/${cameraKey}/speech/101/1`);
  assert.deepEqual(sharedRemoteStack.children?.[0]?.class, ["rune"]);

  const androidStack = remoteNodes.find((n) => n.id === `remote/1/${cameraKey}/speech/4294967296`);
  assert.ok(androidStack, "remote camera ephemeral speaker stack renders");
  assert.equal(androidStack.anchor, `viewport:${cameraKey}:4294967296`);
  assert.deepEqual(
    androidStack.children?.map((n) => n.id),
    [
      `remote/1/${cameraKey}/speech/4294967296/2`,
      `remote/1/${cameraKey}/speech/4294967296/3`,
    ],
  );
  assert.equal(
    androidStack.children?.[1]?.children?.[0]?.id,
    `remote/1/${cameraKey}/speech/4294967296/3/chan`,
  );
  assert.equal(
    androidStack.children?.[1]?.children?.[1]?.id,
    `remote/1/${cameraKey}/speech/4294967296/3/text`,
  );

  const remoteRuneStackRule = workspaceRules.find(
    (r) => r.class === "rune-stack" && r.within === "remote-hud-layer",
  );
  const remoteRuneRule = workspaceRules.find(
    (r) => r.class === "rune" && r.within === "remote-hud-layer",
  );
  assert.ok(remoteRuneStackRule, "workspaceRules defines scoped rune-stack under remote-hud-layer");
  assert.equal(remoteRuneStackRule.props.backgroundColor, "transparent");
  assert.ok(remoteRuneRule, "workspaceRules defines scoped rune under remote-hud-layer");
  assert.equal(remoteRuneRule.props.fontFamily, "pixel");
  assert.equal(remoteRuneRule.props.fontSize, 11);
  assert.equal(remoteRuneRule.props.backgroundColor, "transparent");
});

test("remote body documents mount as root windows with short unique IDs, no document/generation, wrapped actions, and isolated file continuations", () => {
  const cameraKey = `android_${"A".repeat(56)}`;
  assert.equal(cameraKey.length, 64, "exercise maximum 64-byte camera key");
  const remotePrefix = documentPrefix(remoteHudScope(cameraKey, 1));
  assert.ok(remotePrefix.startsWith("r/") && remotePrefix.endsWith("/doc"));
  assert.ok(remotePrefix.length <= 16, `short remote document prefix: ${remotePrefix}`);

  const view = {
    body: true,
    state: {
      identity: { you: 1, name: "Operator" },
      remote: {
        generation: 1,
        active: true,
        camera: cameraKey,
        label: "android shell",
        body: true,
        state: {
          identity: { you: 4294967296, name: "android shell" },
        },
        documents: {
          "1": makeShelfDoc(1, 1, "YouTool", "wrench"),
          "2": makeFilesDoc(2, 1, "remote-host", "local r = 1", 1),
          "3": makeLaptopDoc(3, "nested_cam"),
        },
        log: [],
      },
    },
    documents: {
      "1": makeLaptopDoc(1, cameraKey),
      "2": makeFilesDoc(2, 1, "primary-host", "local p = 1", 1),
    },
    log: [],
  };

  const tree = hud.render(view);
  assertValidUniqueTreeIds(tree, "remote documents with 64-byte camera key");

  const rootChildren = tree.children ?? [];
  const primaryLaptop = rootChildren.find((n) => n.id === "doc/1/1");
  assert.ok(primaryLaptop?.window, "primary laptop mounts as root window");
  assert.equal(primaryLaptop.window.document, 1);
  assert.equal(primaryLaptop.window.generation, 1);
  assert.equal(primaryLaptop.window.key, "document/1/1");
  assert.equal(primaryLaptop.window.close, "doc/1/1/close");

  const remoteShelfId = `${remotePrefix}/1/1`;
  const remoteShelf = rootChildren.find((n) => n.id === remoteShelfId);
  assert.ok(remoteShelf?.window, "remote YouTool shelf mounts at root level");
  assert.equal(remoteShelf.window.title, "YouTool");
  assert.equal(remoteShelf.window.document, undefined, "remote window omits document identity");
  assert.equal(remoteShelf.window.generation, undefined, "remote window omits generation identity");
  assert.equal(remoteShelf.window.key, "remote/script/shelf", "remote shelf uses semantic window key");
  assert.equal(remoteShelf.window.close, `${remoteShelfId}/close`);
  assert.equal(remoteShelf.window.fitContent, true);

  const remoteLaptop = rootChildren.find((n) => n.id === `${remotePrefix}/3/1`);
  assert.ok(remoteLaptop?.window, "remote laptop mounts at root level");
  assert.equal(remoteLaptop.window.key, "remote/script/desktop", "remote laptop uses semantic desktop key");
  assert.equal(
    walkNodes(remoteLaptop).find((n) => n.id === `${remotePrefix}/3/1/remote-hud`),
    undefined,
    "remote desktop does not recursively mount a nested remote HUD",
  );

  const primaryFiles = rootChildren.find((n) => n.id === "doc/2/1");
  const remoteFilesId = `${remotePrefix}/2/1`;
  const remoteFiles = rootChildren.find((n) => n.id === remoteFilesId);
  assert.ok(primaryFiles && remoteFiles, "primary and remote file workspaces coexist at same doc id");
  assert.equal(remoteFiles.window?.key, "remote/modules/files", "remote files workspace uses semantic key");
  assert.equal(
    walkNodes(primaryFiles).find((n) => n.split)?.split?.key,
    "computer/2/1",
    "primary split key stays unchanged",
  );
  assert.equal(
    walkNodes(remoteFiles).find((n) => n.split)?.split?.key,
    `${remoteFilesId}/split`,
    "remote split key is scoped",
  );
  assert.equal(remoteFiles.primarySave, `${remoteFilesId}/editor/save`);

  const vendClick = hud.onEvent({ type: "click", id: `${remoteShelfId}/product/0/vend` }, view);
  assert.deepEqual(vendClick, {
    action: {
      kind: "remote",
      camera: cameraKey,
      generation: 1,
      action: {
        kind: "document",
        document: 1,
        generation: 1,
        act: "vend",
        payload: { value: "wrench" },
        attach: "value",
      },
    },
  });

  const remoteClose = hud.onEvent({ type: "click", id: `${remoteShelfId}/close` }, view);
  assert.deepEqual(remoteClose, {
    action: {
      kind: "remote",
      camera: cameraKey,
      generation: 1,
      action: { kind: "close", document: 1, generation: 1 },
    },
  });

  const primaryClose = hud.onEvent({ type: "click", id: "doc/1/1/close" }, view);
  assert.deepEqual(primaryClose, {
    action: { kind: "close", document: 1, generation: 1 },
  });

  // Dirty remote file buffer guard & save continuation wrap in remoteAction and never leak to primary.
  const remoteBodyNode = walkNodes(remoteFiles).find((n) => n.id?.startsWith(`${remoteFilesId}/editor/body/`));
  assert.ok(remoteBodyNode, "remote source editor body mounts");
  const editResp = hud.onEvent(
    { type: "change", id: remoteBodyNode.id, value: "local r = 2", revision: 1 },
    view,
  );
  assert.equal(editResp.action?.kind, "remote");
  assert.equal(editResp.action?.camera, cameraKey);
  assert.equal(editResp.action?.generation, 1);
  assert.equal(editResp.action?.action?.kind, "document");

  const guardedClose = hud.onEvent(
    { type: "click", id: `${remoteFilesId}/close`, value: "local r = 2", revision: 1 },
    view,
  );
  assert.deepEqual(guardedClose, { action: undefined }, "dirty remote buffer opens guard dialog before closing");

  hud.render(view);
  const saveContinue = hud.onEvent(
    { type: "click", id: `${remoteFilesId}/editor/guard/save`, value: "local r = 2", revision: 1 },
    view,
  );
  assert.equal(saveContinue.action?.kind, "remote");
  assert.equal(saveContinue.action?.camera, cameraKey);
  assert.equal(saveContinue.action?.generation, 1);
  const request = saveContinue.action?.action?.payload?.request;
  assert.equal(typeof request, "string", "remote save carries continuation receipt request");

  const ackedView = {
    ...view,
    state: {
      ...view.state,
      remote: {
        ...view.state.remote,
        documents: {
          ...view.state.remote.documents,
          "2": makeFilesDoc(2, 1, "remote-host", "local r = 2", 2, {
            request,
            binding: "remote-host",
            uid: 7,
            revision: 2,
          }),
        },
      },
    },
  };
  assert.deepEqual(hud.onView(ackedView), {
    action: {
      kind: "remote",
      camera: cameraKey,
      generation: 1,
      action: { kind: "close", document: 2, generation: 1 },
    },
  });
  assert.deepEqual(hud.onView(ackedView), { action: undefined }, "remote continuation fires once");
});

function makeContactDoc(id, generation, binding, { withReadouts = false, withCreate = false } = {}) {
  return {
    id,
    generation,
    title: "Target Device",
    owner_sprite: "laptop_on",
    state: {
      document: "modules",
      name: "Target Device",
      status: 2,
      media_slot: { plain: "Disk" },
      ...(withReadouts ? { readouts: [{ label: { plain: "Status" }, value: { plain: "Online" } }] } : {}),
      ...(withCreate ? { create: { host: ["disl"] } } : {}),
      script: {
        channel: "programming",
        data: { kind: "programming", tool: { name: "Laptop" } },
        actions: [],
      },
      stores: [
        {
          binding: `${binding}-host`,
          key: "host",
          owner: "target",
          drive: "host",
          label: { plain: "Target A:" },
          used: 16,
          capacity: 4096,
          count: 1,
          count_cap: 16,
        },
        {
          binding: `${binding}-media`,
          key: "media",
          owner: "target",
          drive: "media",
          label: { plain: "Target B:" },
          used: 8,
          capacity: 4096,
          count: 1,
          count_cap: 16,
        },
        {
          binding: `${binding}-tool`,
          key: "tool_host",
          owner: "tool",
          drive: "host",
          label: { plain: "Tool A:" },
          used: 0,
          capacity: 4096,
          count: 0,
          count_cap: 16,
        },
      ],
      files: [
        {
          binding: `${binding}-host`,
          store: "host",
          uid: 1,
          name: "boot",
          ext: "disl",
          size: 16,
        },
        {
          binding: `${binding}-media`,
          store: "media",
          uid: 2,
          name: "diskfile",
          ext: "disl",
          size: 8,
        },
      ],
    },
  };
}

function makeTurbineDoc(id, generation) {
  return {
    id,
    generation,
    title: "Turbine Console",
    owner_sprite: "computer",
    state: {
      document: "script",
      channel: "turbine_console",
      status: 2,
      actions: [],
      data: {
        kind: "turbine",
        linked: true,
        connected: true,
        active: true,
        rpm: 1200,
        power_w: 5000,
        integrity: 100,
        network: { mac: "02-00-00-00-00-12", online: true, hubs: [] },
        history: [],
      },
    },
  };
}

function makeRefusalModuleDoc(id, generation, serial) {
  return {
    id,
    generation,
    title: "Airlock Control",
    owner_sprite: "airlock",
    state: {
      document: "modules",
      presentation: "choices",
      name: "Airlock Control",
      status: 2,
      readouts: [{ label: { plain: "Door" }, value: { plain: "Closed" } }],
      refusal: { serial, text: { plain: "Access denied" } },
    },
  };
}

test("remote modals derive deterministic semantic window keys independent of transient doc slot", () => {
  const cameraKey = "android_SEMANTIC";
  const prefix = documentPrefix(remoteHudScope(cameraKey, 1));
  const renderSlotZero = (doc) => {
    const view = {
      body: true,
      state: {
        identity: { you: 1, name: "Operator" },
        remote: {
          generation: 1,
          active: true,
          camera: cameraKey,
          body: true,
          state: { identity: { you: 2, name: "android shell" } },
          documents: { "0": doc },
          log: [],
        },
      },
      documents: { "1": makeLaptopDoc(1, cameraKey) },
      log: [],
    };
    const tree = hud.render(view);
    assertValidUniqueTreeIds(tree, `slot-0 ${doc.title}`);
    const win = (tree.children ?? []).find((n) => n.id === `${prefix}/0/${doc.generation}`);
    assert.ok(win?.window, `window mounted for ${doc.title}`);
    return win.window.key;
  };

  const shelfKey = renderSlotZero(makeShelfDoc(0, 1, "YouTool", "wrench"));
  const filesKey = renderSlotZero(makeFilesDoc(0, 2, "remote-host", "local a = 1", 1));
  const turbineKey = renderSlotZero(makeTurbineDoc(0, 3));
  const choicesKey = renderSlotZero(makeRefusalModuleDoc(0, 4, 1));
  const pumpKey = renderSlotZero({
    id: 0,
    generation: 5,
    title: "Gas Pump",
    state: { document: "script", status: 2, actions: [], data: { kind: "pipe", machine: "pump" } },
  });
  const valveKey = renderSlotZero({
    id: 0,
    generation: 6,
    title: "Gas Valve",
    state: { document: "script", status: 2, actions: [], data: { kind: "pipe", machine: "valve" } },
  });
  const emptyKey = renderSlotZero({ id: 0, generation: 7, title: "Mystery" });

  for (const key of [shelfKey, filesKey, turbineKey, choicesKey, pumpKey, valveKey, emptyKey]) {
    assert.notEqual(key, "remote/0", `never uses transient slot id: ${key}`);
    assert.ok(key.startsWith("remote/") && key.length <= 64, `bounded remote key: ${key}`);
    assert.ok(/^[A-Za-z0-9._/-]+$/.test(key) && !key.includes(".."), `valid key chars: ${key}`);
  }
  assert.equal(shelfKey, "remote/script/shelf");
  assert.equal(filesKey, "remote/modules/files");
  assert.equal(turbineKey, "remote/script/turbine_console/turbine");
  assert.equal(choicesKey, "remote/modules/choices");
  assert.equal(pumpKey, "remote/script/pipe/pump");
  assert.equal(valveKey, "remote/script/pipe/valve");
  assert.equal(emptyKey, "remote/fallback");
  assert.equal(new Set([shelfKey, filesKey, turbineKey, choicesKey, pumpKey, valveKey, emptyKey]).size, 7);

  // Sanitization, truncation, and fallback behavior for adversarial/edge state discriminators.
  const longSanitized = remoteWindowKey({
    id: 0,
    generation: 1,
    title: "Adversarial",
    state: {
      document: "script",
      data: { kind: `///bad..path:weird!chars/${"x".repeat(80)}` },
    },
  });
  assert.ok(longSanitized.startsWith("remote/script/"), `sanitized prefix: ${longSanitized}`);
  assert.ok(longSanitized.length <= 64, `capped <= 64B (${longSanitized.length}B): ${longSanitized}`);
  assert.ok(/^[A-Za-z0-9._/-]+$/.test(longSanitized) && !longSanitized.includes(".."));
  assert.ok(!longSanitized.endsWith("/"));

  assert.equal(
    remoteWindowKey({ id: 0, generation: 1, title: "Junk", state: { document: "!!!", channel: "   " } }),
    "remote/fallback",
  );
  assert.equal(
    remoteWindowKey({
      id: 0,
      generation: 1,
      title: "Controls",
      state: { document: "modules", include_native: true, script: { linked: [], data: {}, actions: [] } },
    }),
    "remote/modules/controls",
  );
  assert.equal(
    remoteWindowKey({
      id: 0,
      generation: 1,
      title: "Crew",
      state: { document: "script", channel: "crew_record", data: {}, actions: [] },
    }),
    "remote/script/crew_record",
  );
});

test("disconnect, laptop close, switch and same-camera handover sweep remote documents", () => {
  checkDesktopHandover({
    hud, documentPrefix, remoteHudScope, walkNodes, makeLaptopDoc, makeFilesDoc,
    makeContactDoc, makeTurbineDoc, makeRefusalModuleDoc,
  });
});

test("long toggle fields and options in remote documents stay <= 128 bytes including /unavailable", () => {
  const cameraKey = `android_${"Z".repeat(56)}`;
  const prefix = documentPrefix(remoteHudScope(cameraKey, 1));
  // Section key is `${prefix}/1/1/part/0` and semantic id is `${section}/toggle/${field}/switch`.
  const sectionKey = `${prefix}/1/1/part/0`;
  const exact116Field = "f".repeat(116 - `${sectionKey}/toggle//switch`.length);
  const over117Field = "g".repeat(117 - `${sectionKey}/toggle//switch`.length);
  const over120Field = "h".repeat(120 - `${sectionKey}/toggle//switch`.length);
  const longChoiceField = "c".repeat(60);
  const longChoiceOption = "o".repeat(50);

  const view = {
    body: true,
    state: {
      identity: { you: 1, name: "Operator" },
      remote: {
        generation: 1,
        active: true,
        camera: cameraKey,
        body: true,
        state: { identity: { you: 2, name: "android shell" } },
        documents: {
          "1": {
            id: 1,
            generation: 1,
            title: "Remote Controller",
            state: {
              document: "modules",
              presentation: "modules",
              status: 2,
              toggles: [
                {
                  label: { plain: "Exact 116" },
                  on: false,
                  on_text: { plain: "On" },
                  off_text: { plain: "Off" },
                  field: exact116Field,
                  unavailable: { plain: "Locked" },
                },
                {
                  label: { plain: "Over 117" },
                  on: false,
                  on_text: { plain: "On" },
                  off_text: { plain: "Off" },
                  field: over117Field,
                  unavailable: { plain: "Locked" },
                },
                {
                  label: { plain: "Over 120" },
                  on: false,
                  on_text: { plain: "On" },
                  off_text: { plain: "Off" },
                  field: over120Field,
                  unavailable: { plain: "Locked" },
                },
                {
                  label: { plain: "Long Choice" },
                  on: false,
                  on_text: { plain: "On" },
                  off_text: { plain: "Off" },
                  field: longChoiceField,
                  option: longChoiceOption,
                  unavailable: { plain: "Blocked" },
                },
              ],
            },
          },
        },
        log: [],
      },
    },
    documents: { "1": makeLaptopDoc(1, cameraKey) },
    log: [],
  };

  const tree = hud.render(view);
  assertValidUniqueTreeIds(tree, "remote long toggle fields");
  const ids = new Set(walkNodes(tree).map((n) => n.id));
  const exactUnavailable = `${sectionKey}/toggle/${exact116Field}/switch/unavailable`;
  assert.equal(exactUnavailable.length, 128, "116-byte semantic key + /unavailable hits exact 128-byte limit");
  assert.ok(ids.has(exactUnavailable), "116-byte semantic toggle retains semantic id");
  assert.ok(ids.has(`${sectionKey}/toggle-index/1/unavailable`), "117-byte semantic toggle falls back to toggle-index");
  assert.ok(ids.has(`${sectionKey}/toggle-index/2/unavailable`), "120-byte semantic toggle falls back to toggle-index");
  assert.ok(ids.has(`${sectionKey}/toggle-index/3`), "long choice toggle falls back to toggle-index");
});
