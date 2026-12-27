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
    contents: `export { moduleBody } from "./documents-modules"; export { orderedCards } from "./documents/member-order"; export { begin, event } from "./view";`,
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true, format: "esm", platform: "node", write: false,
});
const { moduleBody, orderedCards, begin, event } = await import(
  `data:text/javascript;base64,${Buffer.from(built.outputFiles[0].text).toString("base64")}`,
);

const fixture = JSON.parse(readFileSync(
  new URL("../ui/fixtures/document/document-link-order.json", import.meta.url), "utf8"));
const doc = fixture.view.documents["1"];
const [first, wired, last] = doc.state.orders[0].items;

function renderedTree(document, state, id, active = true) {
  begin();
  const out = new Map();
  const ordered = [];
  const walk = (node) => {
    out.set(node.id, node);
    ordered.push(node);
    node.children?.forEach(walk);
  };
  moduleBody(id, document, state, active).forEach(walk);
  return { byId: out, ordered };
}
function renderedNodes(document, state, id, active = true) {
  return renderedTree(document, state, id, active).byId;
}
function nodes(active = true) { return renderedNodes(doc, doc.state, "doc", active); }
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

const choicesFixture = JSON.parse(readFileSync(
  new URL("../ui/fixtures/document/document-choices.json", import.meta.url), "utf8"));
const choicesDoc = choicesFixture.view.documents["1"];

const pressToggle = (node) => {
  assert.ok(!node.disabled, node.id);
  return event({ type: "activate", id: node.event }).action;
};

test("the choice fixture keeps semantic ids and exact toggle actions", () => {
  const { ordered } = renderedTree(choicesDoc, choicesDoc.state, "doc/1/1");
  const presses = ordered.filter((node) => node.event);
  assert.deepEqual(presses.map((node) => node.id), [
    "doc/1/1/part/0/toggle/color/0",
    "doc/1/1/part/0/toggle/color/1",
    "doc/1/1/part/0/toggle/color/2",
  ]);
  assert.deepEqual(presses.map(pressToggle), ["0", "1", "2"].map((option) => ({
    kind: "document", document: choicesDoc.id, generation: choicesDoc.generation,
    act: "toggle", payload: { field: "color", option },
  })));
});

test("sections keep first appearance, structured identity, and nullish grouping with linear visits", () => {
  const alpha = { plain: "Alpha" };
  const beta = { plain: "Beta" };
  const betaCopy = { plain: "Beta" };
  const gamma = { plain: "Gamma" };
  const epsilon = { plain: "Epsilon" };
  const delta = { plain: "Delta" };
  const zeta = { plain: "Zeta" };
  const eta = { plain: "Eta" };
  const readoutSectionReads = { value: 0 };
  const toggleSectionReads = { value: 0 };
  const readout = (index, section, subject = false) => new Proxy({
    label: { plain: `Reading ${index}` },
    value: index,
    section,
    ...(subject ? { subject: { name: `Node ${index}`, address: `node-${index}`, online: true } } : {}),
  }, {
    get(target, property, receiver) {
      if (property === "section") readoutSectionReads.value++;
      return Reflect.get(target, property, receiver);
    },
  });
  const readoutSections = [alpha, beta, null, gamma, betaCopy, epsilon, eta, { plain: "Gamma" },
    undefined, alpha, beta, gamma, epsilon, alpha, betaCopy, gamma, epsilon, alpha, beta, gamma,
    epsilon, alpha, beta, gamma, epsilon, alpha, beta, gamma, epsilon, alpha, beta, gamma];
  const readouts = readoutSections.map((section, index) => readout(
    index, section, [6, 7, 10, 13, 16, 19, 22, 25, 28, 31].includes(index),
  ));
  const trackedToggle = (target) => new Proxy(target, {
    get(value, property, receiver) {
      if (property === "section") toggleSectionReads.value++;
      return Reflect.get(value, property, receiver);
    },
  });
  const toggles = Array.from({ length: 32 }, (_, index) => trackedToggle({
    label: { plain: `Switch ${index}` },
    on: false,
    on_text: { plain: "On" },
    off_text: { plain: "Off" },
    field: `switch_${index}`,
    section: index % 2 ? zeta : delta,
  }));
  const state = { document: "modules", readouts, toggles };
  const document = { id: 7, generation: 3, title: "Module" };
  const drawn = renderedNodes(document, state, "sections");
  const parts = Array.from({ length: 8 }, (_, index) => drawn.get(`sections/part/${index}`));
  assert.deepEqual(parts.map((part) => part?.children?.find((child) => child.id.endsWith("/title"))?.text ?? null),
    ["Alpha", "Beta", null, "Gamma", "Epsilon", "Delta", "Zeta", "Eta"]);
  assert.ok(drawn.has("sections/part/0/stats"));
  assert.ok(!drawn.has("sections/part/1/stats"));
  assert.ok(parts[2].class.includes("stack"));
  assert.equal(readoutSectionReads.value, readouts.length);
  assert.equal(toggleSectionReads.value, toggles.length);
});

test("toggle lookup keeps unique, duplicate, unsafe, long, and repeated-reference ids with linear visits", () => {
  const section = { plain: "Choices" };
  const choice = (field, option, label) => ({
    label: { plain: label },
    on: false,
    on_text: { plain: "Selected" },
    off_text: { plain: "Select" },
    field,
    option,
    group: "Options",
    section,
  });
  const toggles = Array.from({ length: 32 }, (_, index) => choice("color", String(index), `Color ${index}`));
  toggles.push(
    choice("color", "0", "Duplicate color"),
    choice("unsafe", "bad/value", "Unsafe option"),
    choice("bad/field", "value", "Unsafe field"),
    choice("long", "x".repeat(120), "Long option"),
    choice("mode", null, "Switch"),
    choice("mode", "switch", "Switch option"),
  );
  const repeated = choice("shared", "same", "Repeated object");
  toggles.push(repeated, repeated);
  let indexReads = 0;
  const observed = new Proxy(toggles, {
    get(target, property, receiver) {
      if (typeof property === "string" && /^(0|[1-9][0-9]*)$/.test(property)) indexReads++;
      return Reflect.get(target, property, receiver);
    },
  });
  const document = { id: 9, generation: 4, title: "Module" };
  const { ordered } = renderedTree(document, { document: "modules", toggles: observed }, "choices");
  const part = "choices/part/0";
  const expected = [
    [`${part}/toggle-index/0`, "color", "0"],
    ...Array.from({ length: 31 }, (_, index) => [`${part}/toggle/color/${index + 1}`, "color", String(index + 1)]),
    [`${part}/toggle-index/32`, "color", "0"],
    [`${part}/toggle-index/33`, "unsafe", "bad/value"],
    [`${part}/toggle-index/34`, "bad/field", "value"],
    [`${part}/toggle-index/35`, "long", "x".repeat(120)],
    [`${part}/toggle-index/36`, "mode", undefined],
    [`${part}/toggle-index/37`, "mode", "switch"],
    [`${part}/toggle-index/38`, "shared", "same"],
    [`${part}/toggle-index/38`, "shared", "same"],
  ];
  assert.deepEqual(ordered.filter((node) => node.event).map((node) => [node.id, pressToggle(node)]),
    expected.map(([id, field, option]) => [id, {
      kind: "document",
      document: document.id,
      generation: document.generation,
      act: "toggle",
      payload: option === undefined ? { field } : { field, option },
    }]));
  assert.equal(indexReads, 2 * toggles.length);
});

test("module member lookup and ordered rendering visit offer items linearly", () => {
  const size = 32;
  const section = { plain: "Members" };
  const document = { id: 11, generation: 2, title: "Module" };
  let itemReads = 0;
  const observedItems = (items) => new Proxy(items, {
    get(target, property, receiver) {
      if (typeof property === "string" && /^(0|[1-9][0-9]*)$/.test(property)) itemReads++;
      return Reflect.get(target, property, receiver);
    },
  });
  const offers = Array.from({ length: size }, (_, offer) => ({
    field: `unused_${offer}`,
    items: observedItems(Array.from({ length: size }, (_, item) => `unused_${offer}_${item}`)),
  }));
  const addresses = Array.from({ length: size }, (_, index) =>
    index === 0 ? "__proto__/node:0" : `node-${index}`);
  offers.push({
    field: "member_order",
    items: observedItems(addresses),
  });
  offers.push({ field: "later_order", items: observedItems([...addresses].reverse()) });
  const toggles = Array.from({ length: size }, (_, index) => ({
    label: { plain: `Member ${index}` },
    on: false,
    on_text: { plain: "On" },
    off_text: { plain: "Off" },
    field: `member_${index}`,
    section,
    subject: { name: `Member ${index}`, address: addresses[index], online: true },
  }));
  const drawn = renderedNodes(document, { document: "modules", toggles, orders: offers }, "members");
  const part = "members/part/0";
  assert.deepEqual(drawn.get(`${part}/order`).children.map((line) => line.id),
    Array.from({ length: size }, (_, index) => `${part}/toggle/member_${index}/switch/line`));
  assert.ok(itemReads <= size * size + size * 7, `visited ${itemReads} order items`);
});

test("ordered card indexing preserves repeated items, repeated cards, and first positions", () => {
  begin();
  const document = { id: 12, generation: 3, title: "Module" };
  const drawn = orderedCards("duplicates", document, {
    field: "rank",
    items: ["__proto__", "opaque/id", "__proto__"],
  }, [
    { item: "__proto__", name: "A one", press: "a-one", card: { id: "a-one", type: "button" } },
    { item: "__proto__", name: "A two", press: "a-two", card: { id: "a-two", type: "button" } },
    { item: "opaque/id", name: "B", press: "b", card: { id: "b", type: "button" } },
  ], true);
  assert.deepEqual(drawn.children.map((line) => line.id), [
    "a-one/line", "a-two/line", "b/line", "a-one/line", "a-two/line",
  ]);
  assert.deepEqual(drawn.children.map((line) => Boolean(line.children[1].disabled)), [true, true, false, true, true]);
});

test("ordered card item and position indexes keep render-time visits linear", () => {
  const size = 32;
  const reads = { cards: 0, items: 0 };
  const items = new Proxy(Array.from({ length: size }, (_, index) => `item-${index}`), {
    get(target, property, receiver) {
      if (typeof property === "string" && /^(0|[1-9][0-9]*)$/.test(property)) reads.items++;
      return Reflect.get(target, property, receiver);
    },
  });
  const cards = new Proxy(Array.from({ length: size }, (_, index) => ({
    item: `item-${index}`,
    name: `Item ${index}`,
    press: `press-${index}`,
    card: { id: `press-${index}`, type: "button" },
  })), {
    get(target, property, receiver) {
      if (typeof property === "string" && /^(0|[1-9][0-9]*)$/.test(property)) reads.cards++;
      return Reflect.get(target, property, receiver);
    },
  });
  begin();
  const drawn = orderedCards("indexed", { id: 13, generation: 4, title: "Module" }, {
    field: "rank",
    items,
  }, cards, true);
  assert.deepEqual(drawn.children.map((line) => line.id),
    Array.from({ length: size }, (_, index) => `press-${index}/line`));
  assert.ok(reads.cards <= size, `visited ${reads.cards} cards`);
  assert.ok(reads.items <= size * 5, `visited ${reads.items} order positions`);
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
