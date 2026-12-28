import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";
import "./node/sdk-preamble.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw new Error("Set LUNATIC_ENGINE or pass the absolute engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const result = await build({
  stdin: { contents: `export { closeStorage, HUD_CONTROLS_ANCHOR, openStorageSite, presentInventory, storageRegion, storedSlotHandler } from './inventory-storage';
    export { equipmentSlotHandler, handSlotHandler, shortcut, targetMeta } from './inventory';
    export { NO_READING } from './strings';
    export { MAIN_HUD_SCOPE, itemId, itemToken, remoteHudScope } from './hud-scope';
    export { gearPower, gearSurface } from './documents/gear-power';
    export { default as hud, renderGameplayHud } from './main';
    export { begin, bind, event } from './view';`,
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)), loader: "ts" },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true, format: "esm", platform: "node", write: false,
});
const UI = await import(`data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`);
const laptop = { name: "laptop", sprite: "laptop" };
const cartridge = { name: "floppy_disk", sprite: "floppy_disk" };
const index = (value) => ({ Index: value });
const bodyOwner = (path = []) => ({ root: "Body", path });
const bodySite = (seat, path = [], at = index(0)) => ({
  Seat: { owner: bodyOwner(path), seat, at },
});
const inventorySeats = {
  graspers: ["left_grasper", "right_grasper"],
  worn: ["back", "belt", "head"],
  stores: [
    {
      owner: bodyOwner([{ seat: "back", at: index(0) }]),
      seat: "storage",
      rows: [index(0)],
    },
    {
      owner: bodyOwner([
        { seat: "back", at: index(0) },
        { seat: "storage", at: index(0) },
      ]),
      seat: "storage",
      rows: [index(0)],
    },
  ],
};
const sites = [
  ["hand/1/pick", bodySite("right_grasper"), (presentation) => UI.handSlotHandler(1, laptop, presentation)],
  ["equipment/belt/pick", bodySite("belt"), (presentation) => UI.equipmentSlotHandler("belt", 1, { slot: 1, item: laptop, contents: null }, presentation)],
  ["stored/equipment/back/0-0/take", bodySite("storage", [
    { seat: "back", at: index(0) },
    { seat: "storage", at: index(0) },
  ]), (presentation) => UI.storedSlotHandler(bodySite("storage", [
    { seat: "back", at: index(0) },
    { seat: "storage", at: index(0) },
  ]), laptop, "equipment/back", presentation)],
];

for (const [id, target, buildHandler] of sites) {
  test(`${id}: production site callback stays bound to its presented receipt`, () => {
    const inventory = {
      receipt: 47, active: 0, hands: [cartridge, laptop], held: [null, null],
      equipment: [{ slot: 1, item: laptop, contents: null }], seats: inventorySeats,
    };
    UI.begin();
    UI.bind(id, buildHandler(UI.presentInventory(inventory, UI.MAIN_HUD_SCOPE)));
    inventory.receipt = 99;
    assert.deepEqual(UI.event({ id, type: "activate" }).action,
      { kind: "interact_item", target, receipt: 47 });

    UI.begin();
    UI.bind(id, buildHandler(UI.presentInventory(inventory, UI.MAIN_HUD_SCOPE)));
    assert.deepEqual(UI.event({ id, type: "activate" }).action,
      { kind: "interact_item", target, receipt: 99 });
  });
}

test("target bindings use slash-free ids", () => {
  const view = { state: { equipment: { slots: [{ id: "belt", quick_store: true }] } } };
  assert.deepEqual(UI.shortcut("target.1"), { kind: "target_slot", slot: 1 });
  assert.equal(UI.shortcut("target/1"), undefined);
  assert.deepEqual(UI.shortcut("quick_store")(view), { kind: "store", dest: { Equipment: "belt" } });
  assert.equal(UI.shortcut("quick_store")({ state: {} }), undefined);
});

test("one HUD render snapshots inventory once and visits each worn row once", () => {
  const fixture = new URL("../ui/fixtures/inventory/inventory-worn-roster.json", import.meta.url);
  const { view } = JSON.parse(readFileSync(fixture, "utf8"));
  const rows = view.state.inventory.equipment;
  assert.ok(rows.length > 2);
  let copies = 0;
  let reads = 0;
  view.state.inventory.equipment = new Proxy(rows, {
    get(target, key, receiver) {
      if (typeof key === "string" && /^[0-9]+$/.test(key)) reads++;
      return Reflect.get(target, key, receiver);
    },
  });
  view.state.inventory = new Proxy(view.state.inventory, {
    ownKeys(target) {
      copies++;
      return Reflect.ownKeys(target);
    },
  });
  UI.hud.render(view);
  assert.equal(copies, 1);
  assert.equal(reads, rows.length);
});

test("main and remote HUDs share one gear and action document traversal", () => {
  const actionFixture = JSON.parse(readFileSync(new URL("../ui/fixtures/hud/hud-actions-expanded.json", import.meta.url), "utf8"));
  const gearFixture = JSON.parse(readFileSync(new URL("../ui/fixtures/hud/hud-gear-power.json", import.meta.url), "utf8"));
  const actionDocument = actionFixture.view.documents["90"];
  const documents = {
    ...gearFixture.view.documents,
    ...actionFixture.view.documents,
    "82": { id: 82, generation: 1, title: "paper", state: { document: "paper", status: 2 } },
  };
  const view = { ...gearFixture.view, documents };
  const flatten = (node) => [node, ...(node.children ?? []).flatMap(flatten)];
  const scopes = [UI.MAIN_HUD_SCOPE, UI.remoteHudScope("bay/left", 9)];
  let mainGearTree;

  for (const scope of scopes) {
    let documentEnumerations = 0;
    view.documents = new Proxy(documents, {
      ownKeys(target) {
        documentEnumerations++;
        return Reflect.ownKeys(target);
      },
    });
    UI.begin();
    const rendered = UI.renderGameplayHud(view, scope);
    const nodes = rendered.flatMap(flatten);
    assert.equal(documentEnumerations, 1, "gear, actions and target status share one document scan");

    const gearNode = nodes.find((node) => node.id === `${scope.prefix}gear-power`);
    assert.ok(gearNode);
    assert.deepEqual(gearNode.children.map((node) => node.id),
      ["gear/80", "gear/81", "gear-core", "gear-internals"].map((id) => scope.prefix + id));
    const unscopedGearTree = (node) => ({
      ...node,
      id: node.id.slice(scope.prefix.length),
      ...(node.children ? { children: node.children.map(unscopedGearTree) } : {}),
    });
    if (scope === UI.MAIN_HUD_SCOPE) mainGearTree = unscopedGearTree(gearNode);
    else assert.deepEqual(unscopedGearTree(gearNode), mainGearTree);

    const gearNames = nodes.filter((node) => node.id === `${scope.prefix}gear/80/name` || node.id === `${scope.prefix}gear/81/name`);
    assert.deepEqual(gearNames.map((node) => node.id), [
      `${scope.prefix}gear/80/name`, `${scope.prefix}gear/81/name`,
    ]);
    const buttons = nodes.filter((node) => node.id.startsWith(`${scope.prefix}action/${actionDocument.id}/${actionDocument.generation}/`));
    const expectedIds = actionDocument.state.data.groups.flatMap((group) =>
      group.actions.map((action) => `${scope.prefix}action/${actionDocument.id}/${actionDocument.generation}/${action.id}`));
    assert.deepEqual(buttons.map((node) => node.id), expectedIds);
    assert.ok(nodes.findIndex((node) => node.id === `${scope.prefix}gear-power`)
      < nodes.findIndex((node) => node.id === `${scope.prefix}action-anchor`));
    assert.ok(!nodes.some((node) => node.id.includes("/82/")), "ordinary documents stay out of HUD controls");

    const first = buttons[0];
    assert.equal(first.actionKey, scope.inViewport ? undefined : "tools/tool0");
    assert.equal(first.actionDocument, scope.inViewport ? undefined : 90);
    assert.equal(first.actionGeneration, scope.inViewport ? undefined : 1);
    const action = { kind: "document", document: 90, generation: 1, act: "tool0", payload: {} };
    assert.deepEqual(UI.event({ id: first.event }).action, scope.inViewport
      ? { kind: "remote", camera: "bay/left", generation: 9, action }
      : action);
    const targetId = scope.prefix + "target-meta";
    assert.ok(nodes.some((node) => node.id === targetId));
    const afterlife = { id: 83, generation: 1, state: { document: "script", data: { kind: "afterlife" } } };
    UI.begin();
    const dead = { ...view, documents: { ...documents, "83": afterlife } };
    assert.ok(!UI.renderGameplayHud(dead, scope).flatMap(flatten).some((node) => node.id === targetId));
  }

  const pieces = Object.values(gearFixture.view.documents).map((doc) => ({
    doc,
    gear: UI.gearSurface(doc).gear,
  }));
  const tiedPieces = [
    { doc: pieces[1].doc, gear: { ...pieces[1].gear, order: 1, core_c: 0 } },
    { doc: pieces[0].doc, gear: { ...pieces[0].gear, order: 1, core_c: 99 } },
  ];
  const tiedTree = UI.gearPower(tiedPieces, UI.MAIN_HUD_SCOPE);
  const tiedNodes = flatten(tiedTree);
  assert.deepEqual(tiedNodes.filter((node) => /^gear\/(80|81)$/.test(node.id)).map((node) => node.id), [
    "gear/81", "gear/80",
  ]);
  assert.match(tiedNodes.find((node) => node.id === "gear-core/value").text, /0\.0/);
  assert.equal(tiedNodes.find((node) => node.id === "gear-internals/value").text,
    gearFixture.expect.nodes["gear-internals/value"].text);

  let gearReads = 0;
  const countedPieces = new Proxy(pieces, {
    get(target, key, receiver) {
      if (key === "sort") return target.sort.bind(target);
      if (typeof key === "string" && /^(0|[1-9][0-9]*)$/.test(key)) gearReads += 1;
      return Reflect.get(target, key, receiver);
    },
  });
  UI.gearPower(countedPieces, UI.MAIN_HUD_SCOPE);
  assert.equal(gearReads, pieces.length, "gear rows and summaries read each sorted piece once");
});

test("storage render reuses contents computed while retaining an open container", () => {
  let equipmentScans = 0;
  const bag = { name: "backpack", sprite: "backpack", contents: [laptop] };
  const equipment = new Proxy([{ slot: 0, item: bag, contents: [laptop] }], {
    get(target, property, receiver) {
      if (property === "find") {
        return (...args) => {
          equipmentScans++;
          return Array.prototype.find.apply(target, args);
        };
      }
      return Reflect.get(target, property, receiver);
    },
  });
  const inventory = { receipt: 47, active: 0, hands: [cartridge, laptop], equipment, seats: inventorySeats };
  const { view } = JSON.parse(readFileSync(new URL("../ui/fixtures/hud/camera-mixed.json", import.meta.url), "utf8"));
  view.state.inventory = inventory;
  view.state.equipment = { slots: [{ id: "back", label: "back" }] };
  view.state.remote.active = false;
  const presentation = UI.presentInventory(inventory, UI.MAIN_HUD_SCOPE);
  UI.closeStorage();
  try {
    UI.openStorageSite(bodySite("back"), presentation, "equipment/back");
    equipmentScans = 0;
    assert.ok(UI.storageRegion(view, {}, presentation));
    assert.equal(equipmentScans, 1);
  } finally {
    UI.closeStorage();
  }
});

test("HUD-anchored storage trays target the real controls region with above placement", () => {
  const bag = { name: "backpack", sprite: "backpack", contents: [laptop] };
  const heldBag = { name: "toolbox", sprite: "toolbox", contents: [cartridge] };
  const seats = {
    graspers: ["left_grasper", "right_grasper"],
    worn: ["back", "belt", "head"],
    stores: [
      ...inventorySeats.stores,
      {
        owner: bodyOwner([{ seat: "right_grasper", at: index(0) }]),
        seat: "storage",
        rows: [index(0)],
      },
      {
        owner: { root: { Ground: { target: 91, pos: { x: 3, y: 4 } } }, path: [] },
        seat: "storage",
        rows: [index(0)],
      },
    ],
  };
  const inventory = {
    receipt: 47,
    active: 0,
    hands: [cartridge, heldBag],
    held: [null, [cartridge]],
    equipment: [{ slot: 0, item: bag, contents: [bag] }],
    open_ground: [{ target: 91, pos: { x: 3, y: 4 }, item: bag, contents: [cartridge] }],
    seats,
  };
  const view = {
    version: 14,
    revision: 1,
    body: true,
    state: {
      identity: { you: 1, name: "Tester" },
      inventory,
      equipment: { slots: [{ id: "back", label: "back", quick_store: false }] },
    },
    log: [],
    documents: {},
  };
  UI.closeStorage();
  try {
    const presentation = UI.presentInventory(inventory, UI.MAIN_HUD_SCOPE);
    UI.openStorageSite(bodySite("back"), presentation, "equipment/back");
    UI.openStorageSite(bodySite("storage", [{ seat: "back", at: index(0) }]), presentation, "equipment/back");
    UI.openStorageSite(bodySite("right_grasper"), presentation, "hand/1");
    // Exercise live hud.render callbacks alongside the direct handler tests above so
    // receipt mutation on the presented inventory cannot leak into openers or close.
    const tree = UI.hud.render(view);
    const flatten = (node) => [node, ...(node.children ?? []).flatMap(flatten)];
    const nodes = flatten(tree);
    assert.ok(nodes.some((node) => node.id === UI.HUD_CONTROLS_ANCHOR),
      "rendered HUD tree must contain the controls anchor node");
    const windows = nodes.filter((node) => node.window);
    const wornRoot = windows.find((node) => node.window.key === "storage/equipment/back/");
    const heldRoot = windows.find((node) => node.window.key === "storage/hand/1/");
    const nested = windows.find((node) => node.window.key === "storage/equipment/back/0");
    const ground = windows.find((node) => node.window.key === "storage/ground/91/");
    assert.equal(wornRoot?.window.source, UI.HUD_CONTROLS_ANCHOR);
    assert.equal(wornRoot?.window.placement, "above");
    assert.equal(heldRoot?.window.source, UI.HUD_CONTROLS_ANCHOR);
    assert.equal(heldRoot?.window.placement, "above");
    assert.equal(nested?.window.source, undefined);
    assert.equal(nested?.window.placement, undefined);
    assert.equal(ground?.window.placement, undefined);

    inventory.receipt = 99;
    assert.deepEqual(
      UI.event({ id: "hand/1/open", type: "activate" }).action,
      { kind: "open_storage", target: bodySite("right_grasper"), receipt: 47 },
    );
    assert.deepEqual(
      UI.event({ id: "storage/equipment/back//close", type: "activate" }).action,
      { kind: "close_storage", target: bodySite("back"), receipt: 47 },
    );
    inventory.receipt = 47;
    const refreshedPresentation = UI.presentInventory(inventory, UI.MAIN_HUD_SCOPE);
    UI.openStorageSite(bodySite("back"), refreshedPresentation, "equipment/back");
    UI.openStorageSite(bodySite("storage", [{ seat: "back", at: index(0) }]), refreshedPresentation, "equipment/back");

    // Taking from storage or taking a container targets the active grasper at Index(0), never FirstFit.
    const emptyHandView = {
      ...view,
      state: { ...view.state, inventory: { ...inventory, hands: [null, heldBag] } },
    };
    UI.hud.render(emptyHandView);
    assert.deepEqual(
      UI.event({ id: "stored/equipment/back/0-0/take", type: "activate" }).action?.to,
      bodySite("left_grasper"),
    );
    assert.deepEqual(
      UI.event({ id: "storage/ground/91//take", type: "activate" }).action?.to,
      bodySite("left_grasper"),
    );
    assert.deepEqual(
      UI.event({ id: "storage/equipment/back//store", type: "activate" }).action?.to,
      bodySite("storage", [{ seat: "back", at: index(0) }], "FirstFit"),
    );
  } finally {
    UI.closeStorage();
  }
});

test("mixed HUD keeps native slots, clicks, shortcuts and storage with their body", () => {
  const { view } = JSON.parse(readFileSync(new URL("../ui/fixtures/hud/camera-mixed.json", import.meta.url), "utf8"));
  const remote = view.state.remote;
  const app = view.documents["1"].state.data.active_app;
  const camera = "bay/left";
  remote.camera = app.camera_key = camera;
  let prefix = `remote/${remote.generation}/${camera}/`;
  const wrapped = (action) => ({ kind: "remote", camera, generation: remote.generation, action });
  const flatten = (node) => [node, ...(node.children ?? []).flatMap(flatten)];
  const render = () => new Map(flatten(UI.hud.render(view)).map((node) => [node.id, node]));
  const activate = (id) => UI.hud.onEvent({ type: "activate", id }, view).action;
  const inventory = {
    active: 0, hands: [cartridge, laptop], held: [null, null], seats: inventorySeats,
    equipment: [{ slot: 0, item: laptop, contents: [cartridge] }],
  };
  view.state.inventory = { ...inventory, receipt: 7 };
  remote.state.inventory = { ...inventory, receipt: 9 };
  view.state.equipment = { slots: [{ id: "back", label: "back", quick_store: true }] };
  remote.state.equipment = { slots: [{ id: "back", label: "back", quick_store: false }] };
  UI.closeStorage();
  try {
    let nodes = render();
    const click = (id) => activate(nodes.get(id).event);
    assert.equal(nodes.get("hand/0/pick").item, "held/0");
    assert.equal(nodes.get(prefix + "i9/hand/0/pick").item, `remote/${remote.generation}/9/8/bay/left/held/0`);
    assert.equal(nodes.get(prefix + "i9/equipment/back/pick").item, `remote/${remote.generation}/9/8/bay/left/equipment/back`);
    remote.state.inventory.receipt = 0;
    assert.equal(render().get(prefix + "i0/hand/0/pick").item, `remote/${remote.generation}/0/8/bay/left/held/0`);
    remote.state.inventory.receipt = 9;
    nodes = render();
    const interact = { kind: "interact_item", target: bodySite("right_grasper") };
    assert.deepEqual(click("hand/1/pick"), { ...interact, receipt: 7 });
    assert.deepEqual(click(prefix + "i9/hand/1/pick"), wrapped({ ...interact, receipt: 9 }));
    for (const kind of ["drop", "swap", "throw_mode", "use_self", "use_other", "equip"]) {
      assert.deepEqual(click(kind), { kind });
      assert.deepEqual(click(prefix + kind), wrapped({ kind }));
      assert.deepEqual(activate(kind), wrapped({ kind }));
    }
    assert.equal(activate("quick_store"), undefined);
    const stored = "stored/equipment/back/0/take";
    const open = (id) => UI.hud.onEvent({
      type: "activate", alt: true, id: nodes.get(id).event,
    }, view).action;
    const storage = { kind: "open_storage", target: bodySite("back") };
    assert.deepEqual(open("equipment/back/pick"), { ...storage, receipt: 7 });
    for (const next of [null, "bay/right", camera]) {
      assert.deepEqual(open(prefix + "i9/equipment/back/pick"), wrapped({ ...storage, receipt: 9 }));
      nodes = render();
      assert.equal(nodes.get(prefix + "i9/" + stored).item, `remote/${remote.generation}/9/8/bay/left/nested-equipment/back/0`);
      const heldDrop = nodes.get(prefix + "drop").event;
      if (next === camera) {
        click(prefix + "chat-history");
        click(prefix + "worn-toggle");
        nodes = render();
        assert.ok(nodes.get(prefix + "chat-pane").class.includes("chat-open"));
        assert.ok(!nodes.get(prefix + "worn-toggle/box").class.includes("worn-on"));
        remote.generation++;
      }
      remote.active = next !== null;
      remote.camera = app.camera_key = next ?? camera;
      assert.equal(activate("drop"), undefined, "shortcut waits for the replacement HUD");
      nodes = render();
      assert.equal(nodes.has(prefix + "i9/" + stored), false);
      assert.equal(nodes.has(prefix + "drop"), false);
      assert.equal(activate(heldDrop), undefined, "a held Drop cannot follow a replacement HUD");
      if (next === camera) {
        prefix = `remote/${remote.generation}/${camera}/`;
        assert.deepEqual(click(prefix + "drop"), wrapped({ kind: "drop" }));
      }
      if (!remote.active) assert.deepEqual(activate("drop"), { kind: "drop" });
      remote.active = true;
      remote.camera = app.camera_key = camera;
      nodes = render();
      assert.equal(nodes.has(prefix + "i9/" + stored), false);
      assert.equal(nodes.get(stored).item, "nested-equipment/back/0");
      assert.ok(nodes.has(prefix + "chat"));
      assert.ok(!nodes.get(prefix + "chat-pane").class.includes("chat-open"));
      assert.ok(nodes.get(prefix + "worn-toggle/box").class.includes("worn-on"));
    }
    remote.state.inventory = { ...inventory, hands: [null, laptop], receipt: 10 };
    nodes = render();
    assert.deepEqual(open(prefix + "i10/equipment/back/pick"), wrapped({ ...storage, receipt: 10 }));
    nodes = render();
    const held = ["hand/0/pick", "equipment/back/pick", stored, "storage/equipment/back//store"]
      .map((path) => nodes.get(prefix + "i10/" + path));
    remote.state.inventory = {
      ...remote.state.inventory, receipt: 11,
      equipment: [{ slot: 0, item: laptop, contents: [laptop] }],
    };
    nodes = render();
    for (const node of held) {
      assert.equal(node.event, node.id);
      assert.ok(!nodes.has(node.id), "a held press loses its node on inventory replacement");
      assert.equal(activate(node.event), undefined, "a deferred press cannot select the replacement");
    }
    assert.deepEqual(click(prefix + "i11/" + stored), wrapped({
      kind: "move_item", receipt: 11, to: bodySite("left_grasper"),
      from: bodySite("storage", [{ seat: "back", at: index(0) }]),
    }));
    for (const generation of [undefined, 0, -1, 1.5, 0x100000000]) {
      remote.generation = generation;
      assert.ok(![...render().keys()].some((id) => id.startsWith("remote/")));
      assert.deepEqual(activate("drop"), { kind: "drop" });
    }
  } finally {
    UI.closeStorage();
  }
});

test("remote inventory paths retain full receipts and leave room for child nodes", () => {
  for (const size of [24, 64]) {
    const scope = UI.remoteHudScope("a".repeat(size), 0xffffffff);
    const route = `equipment/${"b".repeat(64)}/0-1-2-3-4-5-6-7`;
    for (const path of [`storage/${route}`, `stored/${route}/take`]) {
      const id = UI.itemId(scope, 0xffffffff, path);
      assert.ok(id.startsWith(scope.prefix + "i4294967295/"));
      assert.ok((id + "/toolbar").length <= 128);
    }
  }
});

test("remote drag tokens respect the native identifier budget without truncation", () => {
  const scope = UI.remoteHudScope("a".repeat(64), 1);
  const token = "equipment/" + "b".repeat(39);
  assert.equal(UI.itemToken(scope, 0, token).length, 128);
  assert.equal(UI.itemToken(scope, 0, token + "c"), undefined);
  for (const invalid of [undefined, -1, 0.5, 0x100000000]) {
    assert.equal(UI.itemToken(scope, invalid, "held/0"), undefined);
  }
  assert.equal(UI.itemToken(UI.remoteHudScope("a", 0xffffffff), 0xffffffff, "held/0"),
    "remote/4294967295/4294967295/1/a/held/0");
});

test("targetMeta formats typed vital units with degree symbol and respects locale/fallback", () => {
  const flatten = (node) => (node ? [node, ...(node.children ?? []).flatMap(flatten)] : []);
  const pressureUnit = {
    dimension: { pressure_pa: { policy: "kpa_anchored" } },
    precision: "adaptive_ladder",
    scale: 1000.0,
    offset: 0.0,
  };
  const tempUnit = {
    dimension: { temperature_k: { mode: "celsius" } },
    precision: "adaptive_ladder",
    scale: 1.0,
    offset: 273.15,
  };
  const view = {
    version: 14,
    revision: 1,
    body: true,
    state: {
      readouts: {
        slots: [
          { label: "Temperature", suffix: " \u00b0C", unit: tempUnit },
          { label: "Pressure", suffix: "", unit: pressureUnit },
          { label: "Health", suffix: "%", unit: null },
          { label: "Brute", suffix: "" },
          { label: "MissingTemp", suffix: " \u00b0C", unit: tempUnit },
          { label: "NanTemp", suffix: " \u00b0C", unit: tempUnit },
          { label: "MissingLegacy", suffix: " \u00b0C" },
        ],
      },
      vitals: {
        values: [
          { slot: 0, value: 20 },
          { slot: 1, value: 101.32499694824219 },
          { slot: 2, value: 97.6 },
          { slot: 3, value: 0 },
          { slot: 4, value: undefined },
          { slot: 5, value: Number.NaN },
          { slot: 6, value: undefined },
        ],
      },
    },
    log: [],
    documents: {},
  };
  const readValues = () => {
    const nodes = new Map(flatten(UI.targetMeta(view)).map((node) => [node.id, node]));
    return [0, 1, 2, 3, 4, 5, 6].map((index) => nodes.get(`vital/${index}/value`)?.text);
  };
  const previousLocale = globalThis.__lunaticLocale;
  try {
    delete globalThis.__lunaticLocale;
    const values = readValues();
    assert.equal(values[0], "20 \u00b0C");
    assert.ok(values[0].includes("\u00b0"));
    assert.notEqual(values[0], "20C");
    assert.equal(values[1], "101.3 kPa");
    assert.equal(values[2], "98%");
    assert.equal(values[3], "0");
    assert.equal(values[4], UI.NO_READING);
    assert.equal(values[5], UI.NO_READING);
    assert.equal(values[6], UI.NO_READING);

    globalThis.__lunaticLocale = {
      numberFormat: {
        decimal: ",",
        group: "\u202f",
        minGroupDigits: 4,
        minus: "-",
        unitSep: "\u00a0",
        percentSep: "\u00a0",
        rangeSep: " \u2013 ",
      },
    };
    const frValues = readValues();
    assert.equal(frValues[0], "20\u00a0\u00b0C");
    assert.equal(frValues[1], "101,3\u00a0kPa");
  } finally {
    if (previousLocale === undefined) delete globalThis.__lunaticLocale;
    else globalThis.__lunaticLocale = previousLocale;
  }
});
