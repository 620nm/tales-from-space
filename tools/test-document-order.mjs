import assert from "node:assert/strict";
import { test } from "node:test";
import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import "./node/sdk-preamble.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw Error("Pass the engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const built = await build({
  stdin: {
    contents: `export { moduleBody } from "./documents-modules"; export { begin, event } from "./view";`,
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true, format: "esm", platform: "node", write: false,
});
const { moduleBody, begin, event } = await import(
  `data:text/javascript;base64,${Buffer.from(built.outputFiles[0].text).toString("base64")}`,
);

const fixture = JSON.parse(readFileSync(
  new URL("../ui/fixtures/document/document-link-order.json", import.meta.url), "utf8"));
const doc = fixture.view.documents["1"];
const [first, wired, last] = doc.state.orders[0].items;

function nodes(active = true) {
  begin();
  const out = new Map();
  const walk = (node) => {
    out.set(node.id, node);
    node.children?.forEach(walk);
  };
  moduleBody("doc", doc, doc.state, active).forEach(walk);
  return out;
}
const pressOf = (item) =>
  item === wired ? `doc/part/1/member/${item}` : `doc/part/1/toggle/link_drop/${item}`;
const payload = (e) => event(e).action?.payload;

test("members stand in the server's order, each a drag endpoint of its own document", () => {
  const drawn = nodes();
  assert.deepEqual(
    drawn.get("doc/part/1/order").children.map((line) => line.id),
    [first, wired, last].map((item) => `${pressOf(item)}/line`),
  );
  for (const item of [first, wired, last]) {
    const press = drawn.get(pressOf(item));
    assert.equal(press.disabled, false);
    assert.deepEqual(press.dragSource.binding, { document: doc.id, generation: doc.generation });
    assert.deepEqual(press.dropTarget, press.dragSource);
  }
  assert.equal(nodes(false).get(pressOf(first)).dragSource, undefined);
});

test("a drop names the item it lands before, or none for the last place", () => {
  const drawn = nodes();
  const drop = (source, target, before) => payload({
    type: "drop", id: drawn.get(pressOf(target)).event,
    drop: { source: pressOf(source), target: pressOf(target), before },
  });
  const field = "link_order";
  assert.deepEqual(drop(last, first, true), { field, item: last, before: first });
  assert.deepEqual(drop(last, first, false), { field, item: last, before: wired });
  assert.deepEqual(drop(first, last, false), { field, item: first });
  assert.deepEqual(drop(first, last, true), { field, item: first, before: last });
});

test("the arrows step one place and stop at the ends; a press still cuts only a joined edge", () => {
  const drawn = nodes();
  const press = (id) => payload({ type: "activate", id: drawn.get(id).event });
  const field = "link_order";
  assert.equal(drawn.get(`${pressOf(first)}/up`).disabled, true);
  assert.equal(drawn.get(`${pressOf(last)}/down`).disabled, true);
  assert.deepEqual(press(`${pressOf(wired)}/up`), { field, item: wired, before: first });
  assert.deepEqual(press(`${pressOf(first)}/down`), { field, item: first, before: last });
  assert.deepEqual(press(`${pressOf(wired)}/down`), { field, item: wired });
  assert.deepEqual(press(pressOf(first)), { field: "link_drop", option: first });
  assert.equal(press(pressOf(wired)), undefined);
});
