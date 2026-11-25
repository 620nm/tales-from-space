import assert from "node:assert/strict";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw new Error("Set LUNATIC_ENGINE or pass the absolute engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const result = await build({
  stdin: { contents: `export { inventory, wornGroup, shortcut } from './inventory';
    export { actionGroups } from './actions';
    export { openStorage, closeStorage, storageRegion } from './inventory-storage';
    export { begin, event } from './view';
    export { overlayRules } from './theme/overlay';
    export { default as overlay } from './overlay/main';`,
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)), loader: "ts" },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true, format: "esm", platform: "node", write: false,
});
const UI = await import(`data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`);
const laptop = { name: "laptop", sprite: "laptop", gestures: (1 << 1) | (1 << 9) | (1 << 12) | (1 << 13) };
const cartridge = { name: "floppy_disk", sprite: "floppy_disk" };
const bag = { name: "backpack", sprite: "backpack", contents: [laptop] };
function render(held = cartridge) {
  UI.begin(); UI.closeStorage();
  const inventory = { receipt: 47, active: 0, hands: [held, laptop], held: [null, null],
    equipment: [{ slot: 0, item: bag, contents: [bag] }, { slot: 1, item: laptop, contents: null }] };
  const view = { body: true, state: { inventory,
    equipment: { slots: [{ id: "back", label: "back" }, { id: "belt", label: "belt" }, { id: "head", label: "head" }] } } };
  UI.inventory(view); UI.wornGroup(view, true); UI.wornGroup(view);
  UI.openStorage({ slot: "back" }); UI.openStorage({ slot: "back", path: [0] });
  UI.storageRegion(view);
  return view;
}
test("storage trays anchor clear of the slots they drag to", () => {
  const view = render();
  const flatten = (node) => [node, ...(node.children ?? []).flatMap(flatten)];
  const windows = flatten(UI.storageRegion(view)).filter((node) => node.window);
  const root = windows.find((node) => node.window.key === "storage/equipment/back/");
  const nested = windows.find((node) => node.window.key === "storage/equipment/back/0");
  assert.equal(root.window.source, "hud-origin",
    "a worn tray opens above the whole controls region, never over a hand");
  assert.equal(nested.window.source, undefined,
    "a nested tray fans out instead of opening below its parent slot");
});
const sites = [
  ["hand/1/pick", { Held: { hand: 1 } }],
  ["equipment/belt/pick", { Equipment: { slot: "belt" } }],
  ["stored/equipment/back/0-0/take", { NestedEquipment: { slot: "back", path: [0, 0] } }],
];
for (const [id, target] of sites) {
  test(`${id}: interaction carries the rendered receipt`, () => {
    const view = render(); view.state.inventory = { ...view.state.inventory, receipt: 99 };
    assert.deepEqual(UI.event({ id, type: "activate" }).action,
      { kind: "interact_item", target, receipt: 47 });
  });
}

test("ground roots open from disclosure and transfer with the displayed receipt", () => {
  const view = render(null);
  const pos = { x: 3, y: 4 };
  view.state.inventory.open_ground = [{ target: 91, pos, item: bag, contents: [cartridge, bag] }];
  UI.begin();
  assert.ok(UI.storageRegion(view));
  assert.deepEqual(UI.event({ id: "stored/ground/91/0/take", type: "activate" }).action,
    { kind: "move_item", from: { NestedGround: { target: 91, pos, path: [0] } }, to: { Held: { hand: 0 } }, receipt: 47 });
  assert.deepEqual(UI.event({ id: "stored/ground/91/0/take", type: "activate", shift: true }).action,
    { kind: "examine", target: { NestedGround: { target: 91, pos, path: [0], receipt: 47 } } });
  assert.deepEqual(UI.event({ id: "storage/ground/91//close", type: "activate" }).action,
    { kind: "close_storage", target: { NestedGround: { target: 91, pos, path: [] } }, receipt: 47 });
  UI.closeStorage();
  view.state.inventory.open_ground = [];
  UI.begin();
  assert.equal(UI.storageRegion(view), null);
  assert.equal(UI.event({ id: "stored/ground/91/0/take", type: "activate" }).action, undefined);
});

test("target bindings use slash-free ids", () => {
  const view = render();
  assert.deepEqual(UI.shortcut("target.1", view), { kind: "target_slot", slot: 1 });
  assert.equal(UI.shortcut("target/1", view), undefined);
});
