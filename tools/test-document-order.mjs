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
const structural = (name, args = []) => ({ keyed: { reference: { structural: name }, args } });

function moduleNodes(state) {
  begin();
  const drawn = new Map();
  const walk = (node) => {
    drawn.set(node.id, node);
    node.children?.forEach(walk);
  };
  const identity = { id: 17, generation: 2, title: "control panel" };
  moduleBody("interfaces", identity, state, true).forEach(walk);
  return drawn;
}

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

test("interface-backed join choices prompt by host and keep slot details", () => {
  const join = (address, slot, index, group = "remote-rack") => ({
    field: "link_join",
    option: address,
    label: structural("link.candidate.hub", [{ name: "address", value: { plain: address } }]),
    on: false,
    on_text: structural("link.join.act"),
    off_text: structural("link.join.act"),
    section: structural("link.joinable"),
    subject: {
      name: "control rack",
      address,
      online: false,
      state: structural("link.state.unbound"),
      sprite: "network_card",
      interface: { name: slot, group, index },
    },
  });
  const addressB = "02-4a-1f-00-3c-31";
  const addressA = "02-4a-1f-00-3c-30";
  const visibleAddress = "02-4a-1f-00-3c-39";
  const legacyAddress = "02-4a-1f-00-3c-32";
  const single = join(visibleAddress, "Side B", 1, "one-visible-rack");
  const legacy = {
    ...join(legacyAddress, "", 0),
    subject: { name: "legacy rack", address: legacyAddress, online: false,
      state: structural("link.state.unbound"), sprite: "network_router" },
  };
  const connected = (address, slot, index) => ({
    section: structural("link.members"),
    label: structural("link.member", [
      { name: "address", value: { plain: address } },
      { name: "state", value: { ref: { structural: "link.state.online" } } },
    ]),
    value: null,
    subject: {
      name: "control rack",
      address,
      online: true,
      state: structural("link.state.online"),
      sprite: "network_card",
      interface: { name: slot, group: "connected-rack", index },
    },
  });
  const drawn = moduleNodes({
    document: "modules",
    toggles: [join(addressB, "Side B", 1), join(addressA, "Side A", 0), single, legacy],
    readouts: [
      connected("02-4a-1f-00-3c-40", "Side A", 0),
      connected("02-4a-1f-00-3c-41", "Side B", 1),
    ],
  });

  const first = "interfaces/part/0/toggle/link_join/02-4a-1f-00-3c-31";
  const second = "interfaces/part/0/toggle/link_join/02-4a-1f-00-3c-30";
  assert.equal(drawn.get(`${first}/group`)?.text,
    "Choose a network card for control rack.");
  assert.deepEqual(drawn.get(`${first}/grid`)?.children.map((card) => card.id),
    [`${second}/box`, `${first}/box`]);
  assert.equal(drawn.get(`${second}/label`)?.text, "Side A");
  assert.equal(drawn.get(`${second}/detail`)?.text, `control rack · ${addressA}`);
  assert.equal(drawn.get(`${second}/badge`)?.text, "unbound");
  assert.equal(drawn.get(`${second}/icon`)?.asset, "network_card");

  assert.equal(drawn.get(`interfaces/part/0/toggle/link_join/${visibleAddress}/group`)?.text,
    "Choose a network card for control rack.");
  const oldSingle = "interfaces/part/0/toggle/link_join/02-4a-1f-00-3c-32";
  assert.equal(drawn.get(`${oldSingle}/label`)?.text, "legacy rack");
  assert.equal([...drawn.keys()].filter((id) =>
    id.startsWith("interfaces/part/0/toggle/link_join/") && id.endsWith("/group")).length, 2);

  assert.equal(drawn.get("interfaces/part/1/card/0/label")?.text, "Side A");
  assert.equal(drawn.get("interfaces/part/1/card/0/detail")?.text,
    "control rack · 02-4a-1f-00-3c-40");
  assert.equal(drawn.get("interfaces/part/1/card/0/icon")?.asset, "network_card");
  assert.equal(drawn.get("interfaces/part/1/card/0/badge")?.text, "online");

  assert.deepEqual(payload({ type: "activate", id: drawn.get(second)?.event }),
    { field: "link_join", option: addressA });
  assert.deepEqual(payload({ type: "activate", id: drawn.get(first)?.event }),
    { field: "link_join", option: addressB });
});
