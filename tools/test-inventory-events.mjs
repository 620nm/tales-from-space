import assert from "node:assert/strict";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw new Error("Set LUNATIC_ENGINE or pass the absolute engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const result = await build({
  stdin: { contents: `export { inventoryEventHandler } from './inventory-storage';
    export { shortcut } from './inventory';
    export { begin, bind, event } from './view';`,
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)), loader: "ts" },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true, format: "esm", platform: "node", write: false,
});
const UI = await import(`data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`);
const laptop = { name: "laptop", sprite: "laptop" };
const cartridge = { name: "floppy_disk", sprite: "floppy_disk" };
const sites = [
  ["hand/1/pick", { Held: { hand: 1 } }],
  ["equipment/belt/pick", { Equipment: { slot: "belt" } }],
  ["stored/equipment/back/0-0/take", { NestedEquipment: { slot: "back", path: [0, 0] } }],
];

for (const [id, target] of sites) {
  test(`${id}: callback stays bound to its presented receipt`, () => {
    const source = { state: { inventory: { receipt: 47, active: 0, hands: [cartridge, laptop] } } };
    UI.begin();
    UI.bind(id, UI.inventoryEventHandler(target, laptop, source.state.inventory, () => undefined));
    source.state.inventory = { ...source.state.inventory, receipt: 99 };
    assert.deepEqual(UI.event({ id, type: "activate" }).action,
      { kind: "interact_item", target, receipt: 47 });

    UI.begin();
    UI.bind(id, UI.inventoryEventHandler(target, laptop, source.state.inventory, () => undefined));
    assert.deepEqual(UI.event({ id, type: "activate" }).action,
      { kind: "interact_item", target, receipt: 99 });
  });
}

test("target bindings use slash-free ids", () => {
  const view = { state: { equipment: { slots: [{ id: "belt", quick_store: true }] } } };
  assert.deepEqual(UI.shortcut("target.1", view), { kind: "target_slot", slot: 1 });
  assert.equal(UI.shortcut("target/1", view), undefined);
});
