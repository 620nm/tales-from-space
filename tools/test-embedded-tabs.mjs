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
    contents: `export { documents } from './documents';
      export { turbineParts } from './documents-turbine';
      export { desktopPane } from './documents-desktop';
      export { embeddedTabs, embeddedClientsSection, embeddedNetworkTab, embeddedLogsTab } from './documents-embedded';
      export { networkPanel } from './documents/network-panel';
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
const { documents, desktopPane, networkPanel, begin, event } = await import(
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

function findNode(root, id) {
  return walkNodes(root).find((node) => node.id === id);
}

function sampleNetwork() {
  return {
    mac: "02-00-00-00-00-aa",
    state: "online",
    online: true,
    parent_mac: "02-00-00-00-00-11",
    parent_name: "Central AP",
    auto_discover: true,
    hardwired: false,
    can_manage: true,
    hubs: [
      {
        mac: "02-00-00-00-00-22",
        name: "Engineering AP",
        distance: 2,
        online: true,
        locked: false,
        connected: false,
        available: true,
      },
      {
        mac: "02-00-00-00-00-11",
        name: "Central AP",
        distance: 1,
        online: true,
        locked: false,
        connected: true,
        available: true,
      },
    ],
  };
}

function sampleHistory() {
  return [
    {
      tick: 100,
      actor_kind: "root",
      source_mac: "02-00-00-00-00-aa",
      source_name: "turbine control computer",
      action: "network_join",
      detail: "Central AP",
    },
    {
      tick: 110,
      actor_kind: "user",
      actor_name: "Alice",
      source_mac: "02-00-00-00-00-99",
      source_name: "laptop",
      action: "connect_client",
      detail: "laptop [02-00-00-00-00-99]",
    },
    {
      tick: 120,
      actor_kind: "user",
      actor_name: "Alice",
      source_mac: "02-00-00-00-00-99",
      source_name: "laptop",
      action: "start",
    },
    {
      tick: 130,
      actor_kind: "root",
      source_mac: "02-00-00-00-00-aa",
      source_name: "turbine control computer",
      action: "network_disconnect",
      detail: "Central AP",
    },
  ];
}

function turbineView(docId, overrides = {}) {
  const data = {
    kind: "turbine",
    source_mode: "embedded",
    network_online: true,
    revoked: false,
    self_mac: "02-00-00-00-00-aa",
    privileged: true,
    linked: true,
    selected: "02-00-00-00-00-55",
    available: true,
    connected: true,
    active: true,
    rpm: 2400,
    max_rpm: 5000,
    intake_k: 450,
    max_temperature_k: 1200,
    power_w: 10800,
    integrity: 96,
    intake: 0.5,
    candidates: [
      { mac: "02-00-00-00-00-55", name: "core rotor", selected: true },
    ],
    clients: [
      {
        mac: "02-00-00-00-00-99",
        name: "laptop",
        kind: "laptop",
        user_name: "Alice",
        connected_tick: 110,
      },
    ],
    network: sampleNetwork(),
    history: sampleHistory(),
    ...overrides,
  };
  return {
    body: true,
    state: {},
    log: [],
    documents: {
      [String(docId)]: {
        id: docId,
        generation: 1,
        title: "turbine control computer",
        owner_sprite: "turbine_computer",
        state: {
          document: "script",
          status: 2,
          actions: [
            { id: "toggle_power", max_bytes: 0 },
            { id: "regulate", max_bytes: 16 },
            { id: "select", max_bytes: 32 },
            { id: "disconnect_client", max_bytes: 32 },
            { id: "network_join", max_bytes: 32 },
            { id: "network_disconnect", max_bytes: 0 },
            { id: "network_auto_discover", max_bytes: 8 },
          ],
          data,
        },
      },
    },
  };
}

function laptopNativeState(scriptState) {
  return {
    name: "laptop",
    owner_sprite: "laptop_on",
    status: 2,
    stores: [
      {
        binding: "laptop-host",
        key: "host",
        owner: "tool",
        drive: "host",
        label: { plain: "Laptop" },
        used: 0,
        capacity: 65536,
        count: 0,
        count_cap: 16,
      },
    ],
    files: [],
    script: scriptState,
  };
}

test("turbine document omits inline maxHeight, keeps fitContent, and pins tabs in toolbar", () => {
  const id = "doc/10/1";
  begin();
  const panes = documents(turbineView(10));
  assert.equal(panes.length, 1, "one turbine window rendered");
  const pane = panes[0];
  assert.equal(pane.style?.maxHeight, undefined, "document root omits inline maxHeight clamp");
  assert.equal(pane.window?.fitContent, true, "document window keeps fitContent enabled");

  const toolbar = pane.children?.find((child) => child.id === `${id}/toolbar`);
  assert.ok(toolbar, "turbine document renders a Screen toolbar");
  assert.ok(findNode(toolbar, `${id}/tab/control`), "Control tab is pinned in toolbar");
  assert.ok(findNode(toolbar, `${id}/tab/network`), "Networking tab is pinned in toolbar");
  assert.ok(findNode(toolbar, `${id}/tab/logs`), "Logs tab is pinned in toolbar");

  const body = pane.children?.find((child) => child.id === `${id}/body`);
  assert.ok(body, "turbine document renders a Screen body");
  assert.equal(findNode(body, `${id}/tab/control`), undefined, "tabs stay out of scrolling body");
});

test("embedded turbine switches between Control, Networking, and Logs tabs", () => {
  const docId = 11;
  const id = `doc/${docId}/1`;
  const view = turbineView(docId);

  begin();
  const [controlPane] = documents(view);
  const controlBody = controlPane.children?.find((child) => child.id === `${id}/body`);
  assert.equal(
    walkNodes(controlBody).filter((node) => node.class?.includes("doc-body")).length,
    1,
    "Control tab wraps body in a single doc-body",
  );
  assert.ok(findNode(controlPane, `${id}/readings`), "Control tab renders turbine readings");
  assert.ok(findNode(controlPane, `${id}/toggle_power`), "Control tab renders power switch");
  assert.ok(findNode(controlPane, `${id}/regulate/valve/slider`), "Control tab renders intake valve slider");
  assert.equal(findNode(controlPane, `${id}/clients`), undefined, "Control tab omits clients section");
  assert.equal(findNode(controlPane, `${id}/history`), undefined, "Control tab omits history section");

  event({ type: "click", id: `${id}/tab/network` });
  begin();
  const [networkPane] = documents(view);
  const networkBody = networkPane.children?.find((child) => child.id === `${id}/body`);
  assert.ok(
    findNode(networkPane, `${id}/tab/network-body`)?.class?.includes("doc-body"),
    "Networking tab uses shared embeddedNetworkTab doc-body container",
  );
  assert.equal(
    findNode(networkPane, `${id}/document`),
    undefined,
    "Networking tab does not double-wrap in standard doc-body",
  );
  assert.equal(
    walkNodes(networkBody).filter((node) => node.class?.includes("doc-body")).length,
    1,
    "Networking tab renders exactly one doc-body container",
  );
  assert.ok(findNode(networkPane, `${id}/network/current`), "Networking tab renders current network section");
  assert.ok(findNode(networkPane, `${id}/network/disconnect`), "Networking tab renders disconnect button");
  assert.ok(findNode(networkPane, `${id}/network/auto_discover`), "Networking tab renders auto-discover toggle");
  assert.ok(findNode(networkPane, `${id}/network/hubs/0/join`), "Networking tab renders available hub join button");
  assert.ok(findNode(networkPane, `${id}/clients/0/disconnect`), "Networking tab renders laptop client disconnect");
  assert.equal(findNode(networkPane, `${id}/toggle_power`), undefined, "Networking tab hides turbine power switch");
  assert.equal(findNode(networkPane, `${id}/history`), undefined, "Networking tab hides history section");

  const toggleAuto = event({ type: "click", id: `${id}/network/auto_discover` });
  assert.equal(toggleAuto.action?.kind, "document");
  assert.equal(toggleAuto.action?.document, docId);
  assert.equal(toggleAuto.action?.generation, 1);
  assert.equal(toggleAuto.action?.act, "network_auto_discover");
  assert.equal(toggleAuto.action?.payload?.value, "false");

  const joinHub = event({ type: "click", id: `${id}/network/hubs/0/join` });
  assert.equal(joinHub.action?.kind, "document");
  assert.equal(joinHub.action?.act, "network_join");
  assert.equal(joinHub.action?.payload?.value, "02-00-00-00-00-22");

  const disconnectNet = event({ type: "click", id: `${id}/network/disconnect` });
  assert.equal(disconnectNet.action?.kind, "document");
  assert.equal(disconnectNet.action?.act, "network_disconnect");
  assert.deepEqual(disconnectNet.action?.payload, {});

  const disconnectClient = event({ type: "click", id: `${id}/clients/0/disconnect` });
  assert.equal(disconnectClient.action?.kind, "document");
  assert.equal(disconnectClient.action?.act, "disconnect_client");
  assert.equal(disconnectClient.action?.payload?.value, "02-00-00-00-00-99");

  event({ type: "click", id: `${id}/tab/logs` });
  begin();
  const [logsPane] = documents(view);
  const logsBody = logsPane.children?.find((child) => child.id === `${id}/body`);
  assert.ok(
    findNode(logsPane, `${id}/tab/logs-body`)?.class?.includes("doc-body"),
    "Logs tab uses shared embeddedLogsTab doc-body container",
  );
  assert.equal(
    findNode(logsPane, `${id}/document`),
    undefined,
    "Logs tab does not double-wrap in standard doc-body",
  );
  assert.equal(
    walkNodes(logsBody).filter((node) => node.class?.includes("doc-body")).length,
    1,
    "Logs tab renders exactly one doc-body container",
  );
  assert.ok(findNode(logsPane, `${id}/history`), "Logs tab renders audit history section");
  assert.equal(findNode(logsPane, `${id}/toggle_power`), undefined, "Logs tab hides turbine power switch");
  assert.equal(findNode(logsPane, `${id}/network/current`), undefined, "Logs tab hides network section");

  const expectedOrder = [
    ["130", "network_disconnect"],
    ["120", "start"],
    ["110", "connect_client"],
    ["100", "network_join"],
  ];
  for (const [index, [tick, rawAction]] of expectedOrder.entries()) {
    const rowId = `${id}/history/${index}`;
    const actionNode = findNode(logsPane, `${rowId}/action`);
    const metaNode = findNode(logsPane, `${rowId}/meta`);
    assert.ok(actionNode && metaNode, `history card ${index} renders action and meta`);
    assert.ok(metaNode.text.includes(tick), `history card ${index} is ordered newest-first (tick ${tick})`);
    assert.ok(actionNode.text.length > 0, `history card ${index} has non-empty action label`);
    assert.notEqual(actionNode.text, rawAction, `${rawAction} renders localized text instead of raw key`);
    assert.ok(!actionNode.text.includes("lunatic/tfs:"), `${rawAction} resolves without raw locale prefix`);
  }

  begin();
  const [emptyLogsPane] = documents(turbineView(docId, { history: [] }));
  assert.ok(findNode(emptyLogsPane, `${id}/history/empty`), "empty history renders empty hint");
});

test("powered laptop desktop exposes Files, Networking, and Logs tabs and omits them on legacy fixtures", () => {
  const doc = { id: 20, generation: 1, title: "laptop", owner_sprite: "laptop_on" };
  const id = `doc/${doc.id}/${doc.generation}`;
  const scriptState = {
    document: "script",
    status: 2,
    actions: [
      { id: "power", max_bytes: 0 },
      { id: "close", max_bytes: 0 },
      { id: "launch_app", max_bytes: 16 },
      { id: "network_join", max_bytes: 32 },
      { id: "network_disconnect", max_bytes: 0 },
      { id: "network_auto_discover", max_bytes: 8 },
    ],
    data: {
      kind: "desktop",
      powered: true,
      wallpaper: "wallpaper_bliss",
      apps: [],
      network: sampleNetwork(),
      history: [
        {
          tick: 200,
          actor_kind: "user",
          actor_name: "Alice",
          source_mac: "02-00-00-00-00-aa",
          source_name: "laptop",
          action: "network_join",
          detail: "Central AP",
        },
        {
          tick: 240,
          actor_kind: "user",
          actor_name: "Alice",
          source_mac: "02-00-00-00-00-aa",
          source_name: "laptop",
          action: "network_disconnect",
          detail: "Central AP",
        },
      ],
    },
  };
  const native = laptopNativeState(scriptState);

  begin();
  const filesRoot = desktopPane(id, doc, scriptState, true, native);
  assert.ok(findNode(filesRoot, `${id}/workspace/files`), "desktop renders Files tab");
  assert.ok(findNode(filesRoot, `${id}/workspace/network`), "desktop renders Networking tab");
  assert.ok(findNode(filesRoot, `${id}/workspace/logs`), "desktop renders Logs tab");
  assert.ok(findNode(filesRoot, `${id}/drive/host`), "desktop defaults to Files page");
  assert.equal(findNode(filesRoot, `${id}/network/current`), undefined, "Files tab hides network panel");
  assert.equal(findNode(filesRoot, `${id}/history`), undefined, "Files tab hides logs panel");

  event({ type: "click", id: `${id}/workspace/network` });
  begin();
  const networkRoot = desktopPane(id, doc, scriptState, true, native);
  assert.ok(findNode(networkRoot, `${id}/network/current`), "Networking tab renders current link section");
  assert.ok(findNode(networkRoot, `${id}/network/auto_discover`), "Networking tab renders auto-discover toggle");
  assert.ok(findNode(networkRoot, `${id}/network/hubs/0/join`), "Networking tab renders available hub join");
  assert.equal(event({ type: "click", id: `${id}/network/auto_discover` }).action?.act, "network_auto_discover");
  assert.equal(event({ type: "click", id: `${id}/network/hubs/0/join` }).action?.act, "network_join");
  assert.deepEqual(event({ type: "click", id: `${id}/network/disconnect` }).action?.payload, {});

  event({ type: "click", id: `${id}/workspace/logs` });
  begin();
  const logsRoot = desktopPane(id, doc, scriptState, true, native);
  assert.ok(findNode(logsRoot, `${id}/history`), "Logs tab renders audit history section");
  assert.ok(findNode(logsRoot, `${id}/history/0/meta`)?.text.includes("240"), "newest laptop log renders first");
  assert.ok(findNode(logsRoot, `${id}/history/1/meta`)?.text.includes("200"), "older laptop log renders second");

  const legacyDoc = { id: 21, generation: 1, title: "laptop", owner_sprite: "laptop_on" };
  const legacyId = `doc/${legacyDoc.id}/${legacyDoc.generation}`;
  const legacyScript = {
    document: "script",
    status: 2,
    actions: [{ id: "power", max_bytes: 0 }, { id: "close", max_bytes: 0 }],
    data: {
      kind: "desktop",
      powered: true,
      wallpaper: "wallpaper_bliss",
      apps: [],
    },
  };
  begin();
  const legacyRoot = desktopPane(legacyId, legacyDoc, legacyScript, true, laptopNativeState(legacyScript));
  assert.ok(findNode(legacyRoot, `${legacyId}/workspace/files`), "legacy fixture renders Files tab");
  assert.equal(findNode(legacyRoot, `${legacyId}/workspace/network`), undefined, "legacy fixture omits Networking tab");
  assert.equal(findNode(legacyRoot, `${legacyId}/workspace/logs`), undefined, "legacy fixture omits Logs tab");
});

test("offline, revoked, and unlinked turbine documents keep Networking and Logs tabs navigable", () => {
  const cases = [
    {
      name: "offline remote turbine",
      docId: 30,
      overrides: { source_mode: "remote_app", network_online: false, connected: false },
      controlMarker: "/offline",
    },
    {
      name: "revoked remote turbine",
      docId: 31,
      overrides: { source_mode: "remote_app", revoked: true, privileged: false, connected: false },
      controlMarker: "/revoked",
    },
    {
      name: "unlinked turbine console",
      docId: 32,
      overrides: { linked: false, connected: false, selected: undefined },
      controlMarker: "/unlinked",
    },
  ];

  for (const scenario of cases) {
    const id = `doc/${scenario.docId}/1`;
    const view = turbineView(scenario.docId, scenario.overrides);

    begin();
    const [controlPane] = documents(view);
    assert.ok(findNode(controlPane, `${id}/tab/control`), `${scenario.name} renders Control tab`);
    assert.ok(findNode(controlPane, `${id}/tab/network`), `${scenario.name} renders Networking tab`);
    assert.ok(findNode(controlPane, `${id}/tab/logs`), `${scenario.name} renders Logs tab`);
    assert.ok(
      findNode(controlPane, `${id}${scenario.controlMarker}`),
      `${scenario.name} renders Control status marker`,
    );

    event({ type: "click", id: `${id}/tab/network` });
    begin();
    const [networkPane] = documents(view);
    assert.ok(findNode(networkPane, `${id}/network/current`), `${scenario.name} renders current network panel`);
    assert.ok(findNode(networkPane, `${id}/network/hubs`), `${scenario.name} renders available hubs panel`);
    assert.equal(
      findNode(networkPane, `${id}${scenario.controlMarker}`),
      undefined,
      `${scenario.name} hides Control marker on Networking tab`,
    );

    event({ type: "click", id: `${id}/tab/logs` });
    begin();
    const [logsPane] = documents(view);
    assert.ok(findNode(logsPane, `${id}/history`), `${scenario.name} renders Logs audit history`);
    assert.equal(
      findNode(logsPane, `${id}/network/current`),
      undefined,
      `${scenario.name} hides network panel on Logs tab`,
    );

    event({ type: "click", id: `${id}/tab/control` });
    begin();
    const [backPane] = documents(view);
    assert.ok(
      findNode(backPane, `${id}${scenario.controlMarker}`),
      `${scenario.name} returns cleanly to Control tab`,
    );
  }
});

test("networkPanel shows Offline tone-off badge and non-selected button for an offline connected hub", () => {
  const doc = { id: 33, generation: 1, title: "laptop", owner_sprite: "laptop_on" };
  const id = `doc/${doc.id}/${doc.generation}`;
  const net = {
    ...sampleNetwork(),
    state: "parent_offline",
    online: false,
    hubs: [
      {
        mac: "02-00-00-00-00-11",
        name: "Central AP",
        distance: 1,
        online: false,
        locked: false,
        connected: true,
        available: false,
      },
      {
        mac: "02-00-00-00-00-22",
        name: "Backup AP",
        distance: 2,
        online: true,
        locked: false,
        connected: true,
        available: true,
      },
    ],
  };

  begin();
  const root = { id: `${id}/wrap`, type: "column", children: networkPanel(id, doc, net, true) };
  const offlineBadge = findNode(root, `${id}/network/hubs/0/badge`);
  const offlineJoin = findNode(root, `${id}/network/hubs/0/join`);
  assert.ok(offlineBadge, "offline connected hub renders a status badge");
  assert.equal(offlineBadge.text, "Offline", "offline connected hub badge says Offline, not Connected");
  assert.ok(offlineBadge.class?.includes("tone-off"), "offline connected hub badge uses tone-off");
  assert.ok(!offlineBadge.class?.includes("tone-on"), "offline connected hub badge never uses tone-on");
  assert.ok(offlineJoin, "offline connected hub renders its join button");
  assert.equal(offlineJoin.disabled, true, "offline connected hub join button is disabled");
  assert.ok(!offlineJoin.class?.includes("btn-selected"), "offline connected hub button is not selected variant");
  assert.ok(offlineJoin.class?.includes("btn-default"), "offline connected hub button falls back to default variant");

  const onlineBadge = findNode(root, `${id}/network/hubs/1/badge`);
  const onlineJoin = findNode(root, `${id}/network/hubs/1/join`);
  assert.equal(onlineBadge?.text, "Connected", "online connected hub badge says Connected");
  assert.ok(onlineBadge?.class?.includes("tone-on"), "online connected hub badge uses tone-on");
  assert.ok(onlineJoin?.class?.includes("btn-selected"), "online connected hub button keeps selected variant");
});

test("networkPanel disables management controls when network is undefined or can_manage is false", () => {
  const doc = { id: 34, generation: 1, title: "laptop", owner_sprite: "laptop_on" };
  const id = `doc/${doc.id}/${doc.generation}`;

  begin();
  const missingRoot = {
    id: `${id}/missing`,
    type: "column",
    children: networkPanel(id, doc, undefined, true),
  };
  const missingAuto = findNode(missingRoot, `${id}/network/auto_discover`);
  assert.ok(missingAuto, "auto_discover button renders when network is undefined");
  assert.equal(missingAuto.disabled, true, "auto_discover is disabled when network is undefined");
  assert.equal(
    findNode(missingRoot, `${id}/network/disconnect`),
    undefined,
    "disconnect button is absent when network is undefined",
  );

  begin();
  const readonlyRoot = {
    id: `${id}/readonly`,
    type: "column",
    children: networkPanel(id, doc, { ...sampleNetwork(), can_manage: false }, true),
  };
  assert.equal(
    findNode(readonlyRoot, `${id}/network/auto_discover`)?.disabled,
    true,
    "auto_discover is disabled when can_manage is false",
  );
  assert.equal(
    findNode(readonlyRoot, `${id}/network/disconnect`)?.disabled,
    true,
    "disconnect is disabled when can_manage is false",
  );
  assert.equal(
    findNode(readonlyRoot, `${id}/network/hubs/0/join`)?.disabled,
    true,
    "hub join is disabled when can_manage is false",
  );
});

test("switching from a dirty Files editor to Networking or Logs opens the unsaved-work guard dialog", () => {
  const doc = { id: 35, generation: 1, title: "laptop", owner_sprite: "laptop_on" };
  const id = `doc/${doc.id}/${doc.generation}`;
  const scriptState = {
    document: "script",
    status: 2,
    actions: [
      { id: "power", max_bytes: 0 },
      { id: "close", max_bytes: 0 },
      { id: "network_join", max_bytes: 32 },
      { id: "network_disconnect", max_bytes: 0 },
      { id: "network_auto_discover", max_bytes: 8 },
    ],
    data: {
      kind: "desktop",
      powered: true,
      wallpaper: "wallpaper_bliss",
      apps: [],
      network: sampleNetwork(),
      history: sampleHistory(),
    },
  };
  const native = {
    ...laptopNativeState(scriptState),
    files: [
      {
        binding: "laptop-host",
        store: "host",
        uid: 1,
        name: "controller",
        ext: "disl",
        size: 16,
        open: true,
      },
    ],
    open: {
      binding: "laptop-host",
      store: "host",
      uid: 1,
      name: "controller",
      ext: "disl",
      body: "local x = 1",
      revision: 1,
    },
    editor: {
      body: "local x = 1",
      read_only: false,
      byte_budget: 4096,
      markers: [],
      revision: 1,
      bound: true,
    },
  };

  begin();
  const initialRoot = desktopPane(id, doc, scriptState, true, native);
  const bodyNode = walkNodes(initialRoot).find((node) => node.id?.startsWith(`${id}/editor/body/`));
  assert.ok(bodyNode, "Files tab mounts the source editor textarea");
  assert.equal(
    findNode(initialRoot, `${id}/workspace/network`)?.submit,
    bodyNode.id,
    "Networking tab submits active editor body before switching",
  );
  assert.equal(
    findNode(initialRoot, `${id}/workspace/logs`)?.submit,
    bodyNode.id,
    "Logs tab submits active editor body before switching",
  );

  // Edit buffer to create an unsaved dirty draft, then attempt to switch to Networking.
  event({ type: "change", id: bodyNode.id, value: "local x = 2", revision: 1 });
  event({ type: "click", id: `${id}/workspace/network`, value: "local x = 2", revision: 1 });
  begin();
  const networkGuarded = desktopPane(id, doc, scriptState, true, native);
  assert.ok(findNode(networkGuarded, `${id}/editor/guard`), "Networking switch opens unsaved-work dialog");
  assert.ok(findNode(networkGuarded, `${id}/editor/guard/save`), "guard dialog offers Save");
  assert.ok(findNode(networkGuarded, `${id}/editor/guard/discard`), "guard dialog offers Discard");
  assert.ok(findNode(networkGuarded, `${id}/editor/guard/cancel`), "guard dialog offers Cancel");
  assert.equal(
    findNode(networkGuarded, `${id}/network/current`),
    undefined,
    "dirty draft stays on Files until user chooses Save or Discard",
  );

  // Cancel preserves the dirty draft on Files.
  event({ type: "click", id: `${id}/editor/guard/cancel` });
  begin();
  const canceledRoot = desktopPane(id, doc, scriptState, true, native);
  assert.equal(findNode(canceledRoot, `${id}/editor/guard`), undefined, "Cancel dismisses guard dialog");
  assert.equal(
    findNode(canceledRoot, bodyNode.id)?.value,
    "local x = 2",
    "Cancel preserves unsaved draft contents",
  );

  // Attempting to switch to Logs also triggers the unsaved-work dialog, and Discard proceeds to Logs.
  event({ type: "click", id: `${id}/workspace/logs`, value: "local x = 2", revision: 1 });
  begin();
  const logsGuarded = desktopPane(id, doc, scriptState, true, native);
  assert.ok(findNode(logsGuarded, `${id}/editor/guard`), "Logs switch opens unsaved-work dialog");
  assert.equal(findNode(logsGuarded, `${id}/history`), undefined, "Logs view stays closed until confirmed");

  event({ type: "click", id: `${id}/editor/guard/discard` });
  begin();
  const logsAfterDiscard = desktopPane(id, doc, scriptState, true, native);
  assert.equal(findNode(logsAfterDiscard, `${id}/editor/guard`), undefined, "Discard dismisses guard dialog");
  assert.ok(findNode(logsAfterDiscard, `${id}/history`), "Discard completes switch to Logs tab");
});
