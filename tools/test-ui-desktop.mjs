import assert from "node:assert/strict";
import { test } from "node:test";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import "./node/sdk-preamble.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw Error("Pass the engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const built = await build({
  stdin: {
    contents: `export { readoutText } from './labels';
      export { desktopPane } from './documents-desktop';
      export { remoteWindowKey } from './documents';
      export { default as hud, renderGameplayHud } from './main';
      export { documentPrefix, remoteHudScope } from './hud-scope';
      export { workspaceRules } from './theme/workspace';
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
  remoteWindowKey,
  hud,
  renderGameplayHud,
  documentPrefix,
  remoteHudScope,
  workspaceRules,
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

test("laptop desktop renders interactive remote viewport and full re-rendered HUD inside inner content", () => {
  const cameraKey = "android_AND-0001";
  const view = {
    body: true,
    state: {
      identity: { you: 1, name: "Operator" },
      remote: {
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
  assert.ok(hudIds.has(`remote/${cameraKey}/hud-comms`), "remote HUD includes chat/comms panel");
  assert.ok(hudIds.has(`remote/${cameraKey}/hud-controls`), "remote HUD includes hands/doll/actions controls");
  assert.ok(hudIds.has(`remote/${cameraKey}/hand/0/pick`), "remote HUD renders android hands");
  assert.ok(hudIds.has(`remote/${cameraKey}/doll`), "remote HUD renders android target doll");
  assert.ok(!hudIds.has(`remote/${cameraKey}/chat-channel`), "remote HUD omits OOC channel selector");
  assert.equal(hudNodes.length, hudIds.size, "remote HUD node IDs are unique");

  const useSelf = event({ type: "click", id: `remote/${cameraKey}/use_self` });
  assert.deepEqual(useSelf, {
    action: { kind: "remote", camera: cameraKey, action: { kind: "use_self" } },
  });
  const rest = event({ type: "click", id: `remote/${cameraKey}/rest` });
  assert.deepEqual(rest, {
    action: { kind: "remote", camera: cameraKey, action: { kind: "set_resting", on: true } },
  });
  const aim = event({ type: "click", id: `remote/${cameraKey}/zone/chest` });
  assert.deepEqual(aim, {
    action: { kind: "remote", camera: cameraKey, action: { kind: "zone", zone: "chest" } },
  });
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
    remoteNodes.some((n) => n.id === `remote/${cameraKey}/progress-strip`),
    "remote progress strip still renders alongside remote speech",
  );
  assert.equal(
    remoteNodes.find((n) => n.id === `remote/${cameraKey}/speech/0`),
    undefined,
    "undisclosed speaker id 0 is omitted from remote overhead speech",
  );

  const sharedRemoteStack = remoteNodes.find((n) => n.id === `remote/${cameraKey}/speech/101`);
  assert.ok(sharedRemoteStack, "remote speaker stack is scoped to avoid primary collision");
  assert.deepEqual(sharedRemoteStack.class, ["rune-stack"]);
  assert.equal(sharedRemoteStack.anchor, `viewport:${cameraKey}:101`);
  assert.equal(sharedRemoteStack.children?.[0]?.id, `remote/${cameraKey}/speech/101/1`);
  assert.deepEqual(sharedRemoteStack.children?.[0]?.class, ["rune"]);

  const androidStack = remoteNodes.find((n) => n.id === `remote/${cameraKey}/speech/4294967296`);
  assert.ok(androidStack, "remote camera ephemeral speaker stack renders");
  assert.equal(androidStack.anchor, `viewport:${cameraKey}:4294967296`);
  assert.deepEqual(
    androidStack.children?.map((n) => n.id),
    [
      `remote/${cameraKey}/speech/4294967296/2`,
      `remote/${cameraKey}/speech/4294967296/3`,
    ],
  );
  assert.equal(
    androidStack.children?.[1]?.children?.[0]?.id,
    `remote/${cameraKey}/speech/4294967296/3/chan`,
  );
  assert.equal(
    androidStack.children?.[1]?.children?.[1]?.id,
    `remote/${cameraKey}/speech/4294967296/3/text`,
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
  const remotePrefix = documentPrefix(remoteHudScope(cameraKey));
  assert.ok(remotePrefix.startsWith("r/") && remotePrefix.endsWith("/doc"));
  assert.ok(remotePrefix.length <= 16, `short remote document prefix: ${remotePrefix}`);

  const view = {
    body: true,
    state: {
      identity: { you: 1, name: "Operator" },
      remote: {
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
    title: "Gas Turbine Console",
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
  const prefix = documentPrefix(remoteHudScope(cameraKey));
  const renderSlotZero = (doc) => {
    const view = {
      body: true,
      state: {
        identity: { you: 1, name: "Operator" },
        remote: {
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

test("disconnect, laptop close, and camera switch sweep all 6 remote document maps without disturbing primary state", () => {
  const camA = "android_SWEEP_A";
  const camB = "android_SWEEP_B";
  const prefixA = documentPrefix(remoteHudScope(camA));

  const makeSharedDocs = (tag, { ack2 } = {}) => ({
    "2": makeFilesDoc(2, 1, `${tag}-buf`, `local ${tag} = 1`, ack2 ? 2 : 1, ack2),
    "3": {
      ...makeFilesDoc(3, 1, `${tag}-create`, "local c = 1", 1),
      state: {
        ...makeFilesDoc(3, 1, `${tag}-create`, "local c = 1", 1).state,
        create: { host: ["disl"] },
      },
    },
    "4": makeContactDoc(4, 1, `${tag}-shown`),
    "5": makeContactDoc(5, 1, `${tag}-selected`, { withReadouts: true }),
    "6": makeTurbineDoc(6, 1),
    "7": makeRefusalModuleDoc(7, 1, 7),
  });

  const makeView = ({
    camera = camA,
    remoteActive = true,
    laptopOpen = true,
    primaryAck2 = undefined,
    remoteAck2 = undefined,
  } = {}) => ({
    body: true,
    state: {
      identity: { you: 1, name: "Operator" },
      remote: {
        active: remoteActive,
        camera,
        body: true,
        state: { identity: { you: 2, name: "android shell" } },
        documents: makeSharedDocs(`remote-${camera}`, { ack2: remoteAck2 }),
        log: [],
      },
    },
    documents: {
      ...(laptopOpen ? { "1": makeLaptopDoc(1, camera) } : {}),
      ...makeSharedDocs("primary", { ack2: primaryAck2 }),
    },
    log: [],
  });

  const populateScope = (tree, view, prefix, editedText) => {
    const all = walkNodes(tree);
    // 1. buffers (dirty draft + guard + pending save continuation)
    const d2 = `${prefix}/2/1`;
    const body2 = all.find((n) => n.id?.startsWith(`${d2}/editor/body/`));
    assert.ok(body2, `body editor mounted for ${d2}`);
    hud.onEvent({ type: "change", id: body2.id, value: editedText, revision: 1 }, view);
    hud.onEvent({ type: "click", id: `${d2}/close`, value: editedText, revision: 1 }, view);
    // 2. createDialogs
    hud.onEvent({ type: "click", id: `${prefix}/3/1/drive/host/create` }, view);
    // 3. shown (switch target drive from host -> media)
    hud.onEvent({ type: "click", id: `${prefix}/4/1/side/target/show/media` }, view);
    // 4. selected (switch workspace page from files -> details)
    hud.onEvent({ type: "click", id: `${prefix}/5/1/workspace/details` }, view);
    // 5. embeddedTab (switch turbine tab from control -> logs)
    hud.onEvent({ type: "click", id: `${prefix}/6/1/tab/logs` }, view);
    // 6. dismissed (dismiss refusal serial 7)
    hud.onEvent({ type: "click", id: `${prefix}/7/1/refusal/ok` }, view);
  };

  const armPendingSave = (view, prefix, editedText) => {
    hud.render(view);
    const resp = hud.onEvent(
      { type: "click", id: `${prefix}/2/1/editor/guard/save`, value: editedText, revision: 1 },
      view,
    );
    const payload = resp.action?.kind === "remote" ? resp.action.action?.payload : resp.action?.payload;
    assert.equal(typeof payload?.request, "string", `pending save receipt for ${prefix}`);
    return payload.request;
  };

  const assertScopeDirty = (tree, prefix, label) => {
    const ids = new Set(walkNodes(tree).map((n) => n.id));
    assert.ok(ids.has(`${prefix}/2/1/editor/guard`), `${label}: buffers guard active`);
    assert.ok(ids.has(`${prefix}/3/1/drive/host/create/dialog`), `${label}: createDialog active`);
    assert.ok(ids.has(`${prefix}/4/1/drive/media`), `${label}: shown drive is media`);
    assert.ok(ids.has(`${prefix}/5/1/details-body`), `${label}: selected page is details`);
    const logsTab = walkNodes(tree).find((n) => n.id === `${prefix}/6/1/tab/logs`);
    assert.ok(logsTab?.class?.includes("workspace-tab-active"), `${label}: embeddedTab is logs`);
    assert.ok(!ids.has(`${prefix}/7/1/refusal`), `${label}: refusal serial 7 dismissed`);
  };

  const assertScopeClean = (tree, prefix, label) => {
    const ids = new Set(walkNodes(tree).map((n) => n.id));
    assert.ok(!ids.has(`${prefix}/2/1/editor/guard`), `${label}: buffers guard cleared`);
    assert.ok(!ids.has(`${prefix}/3/1/drive/host/create/dialog`), `${label}: createDialog cleared`);
    assert.ok(ids.has(`${prefix}/4/1/drive/host`) && !ids.has(`${prefix}/4/1/drive/media`), `${label}: shown drive reset to host`);
    assert.ok(ids.has(`${prefix}/5/1/panes`) && !ids.has(`${prefix}/5/1/details-body`), `${label}: selected page reset to files`);
    const ctrlTab = walkNodes(tree).find((n) => n.id === `${prefix}/6/1/tab/control`);
    const logsTab = walkNodes(tree).find((n) => n.id === `${prefix}/6/1/tab/logs`);
    assert.ok(ctrlTab?.class?.includes("workspace-tab-active"), `${label}: embeddedTab reset to control`);
    assert.ok(!logsTab?.class?.includes("workspace-tab-active"), `${label}: embeddedTab logs inactive`);
    assert.ok(ids.has(`${prefix}/7/1/refusal`), `${label}: refusal dismissal cleared`);
  };

  // Phase 1: populate all 6 maps in both primary and remote camA.
  const viewA = makeView();
  const initialTree = hud.render(viewA);
  populateScope(initialTree, viewA, "doc", "local primary = 2");
  populateScope(initialTree, viewA, prefixA, "local remote = 2");
  const populatedTree = hud.render(viewA);
  assertScopeDirty(populatedTree, "doc", "primary before disconnect");
  assertScopeDirty(populatedTree, prefixA, "remote camA before disconnect");

  // Arm pending save continuation on remote camA, then disconnect via onView ONLY (no render on disconnected view).
  const remoteSaveReq = armPendingSave(viewA, prefixA, "local remote = 2");
  assert.deepEqual(hud.onView(makeView({ remoteActive: false })), { action: undefined });

  // Reconnect to the same camera + (id, gen) with matching save_ack: stale continuation must NOT fire, all 6 remote maps reset, primary intact.
  const reconnectedAcked = makeView({
    remoteAck2: {
      request: remoteSaveReq,
      binding: `remote-${camA}-buf`,
      uid: 7,
      revision: 2,
    },
  });
  assert.deepEqual(hud.onView(reconnectedAcked), { action: undefined }, "swept remote continuation never fires on reconnect");
  const afterDisconnectTree = hud.render(viewA);
  assertScopeClean(afterDisconnectTree, prefixA, "remote camA after disconnect");
  assertScopeDirty(afterDisconnectTree, "doc", "primary preserved across remote disconnect");

  // Phase 2: camera switch camA -> camB -> camA sweeps all 6 camA entries while keeping primary intact.
  populateScope(afterDisconnectTree, viewA, prefixA, "local remote = 3");
  assertScopeDirty(hud.render(viewA), prefixA, "remote camA before camera switch");
  const viewB = makeView({ camera: camB });
  hud.render(viewB);
  const backToATree = hud.render(viewA);
  assertScopeClean(backToATree, prefixA, "remote camA after camera switch to camB");
  assertScopeDirty(backToATree, "doc", "primary preserved across camera switch");

  // Phase 3: laptop close (remote.active still true, laptop doc removed) sweeps remote state on render while preserving primary.
  populateScope(backToATree, viewA, prefixA, "local remote = 4");
  assertScopeDirty(hud.render(viewA), prefixA, "remote camA before laptop close");
  hud.render(makeView({ laptopOpen: false }));
  const afterReopenTree = hud.render(viewA);
  assertScopeClean(afterReopenTree, prefixA, "remote camA after laptop close");
  assertScopeDirty(afterReopenTree, "doc", "primary preserved across laptop close");
});

test("long toggle fields and options in remote documents stay <= 128 bytes including /unavailable", () => {
  const cameraKey = `android_${"Z".repeat(56)}`;
  const prefix = documentPrefix(remoteHudScope(cameraKey));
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
