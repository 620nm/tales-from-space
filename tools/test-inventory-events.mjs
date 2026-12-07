import assert from "node:assert/strict";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw new Error("Set LUNATIC_ENGINE or pass the absolute engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const result = await build({
  stdin: { contents: `export { closeStorage, HUD_CONTROLS_ANCHOR, openStorageSite, storedSlotHandler } from './inventory-storage';
    export { equipmentSlotHandler, handSlotHandler, shortcut } from './inventory';
    export { default as hud } from './main';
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
  ["hand/1/pick", bodySite("right_grasper"), (inv) => UI.handSlotHandler(1, laptop, inv)],
  ["equipment/belt/pick", bodySite("belt"), (inv) => UI.equipmentSlotHandler("belt", 1, { slot: 1, item: laptop, contents: null }, inv)],
  ["stored/equipment/back/0-0/take", bodySite("storage", [
    { seat: "back", at: index(0) },
    { seat: "storage", at: index(0) },
  ]), (inv) => UI.storedSlotHandler(bodySite("storage", [
    { seat: "back", at: index(0) },
    { seat: "storage", at: index(0) },
  ]), laptop, "equipment/back", inv)],
];

for (const [id, target, buildHandler] of sites) {
  test(`${id}: production site callback stays bound to its presented receipt`, () => {
    const inventory = {
      receipt: 47, active: 0, hands: [cartridge, laptop], held: [null, null],
      equipment: [{ slot: 1, item: laptop, contents: null }], seats: inventorySeats,
    };
    UI.begin();
    UI.bind(id, buildHandler(inventory));
    inventory.receipt = 99;
    assert.deepEqual(UI.event({ id, type: "activate" }).action,
      { kind: "interact_item", target, receipt: 47 });

    UI.begin();
    UI.bind(id, buildHandler(inventory));
    assert.deepEqual(UI.event({ id, type: "activate" }).action,
      { kind: "interact_item", target, receipt: 99 });
  });
}

test("target bindings use slash-free ids", () => {
  const view = { state: { equipment: { slots: [{ id: "belt", quick_store: true }] } } };
  assert.deepEqual(UI.shortcut("target.1", view), { kind: "target_slot", slot: 1 });
  assert.equal(UI.shortcut("target/1", view), undefined);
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
    version: 12,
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
    UI.openStorageSite(bodySite("back"), inventory, "equipment/back");
    UI.openStorageSite(bodySite("storage", [{ seat: "back", at: index(0) }]), inventory, "equipment/back");
    UI.openStorageSite(bodySite("right_grasper"), inventory, "hand/1");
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
    UI.openStorageSite(bodySite("back"), inventory, "equipment/back");
    UI.openStorageSite(bodySite("storage", [{ seat: "back", at: index(0) }]), inventory, "equipment/back");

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
