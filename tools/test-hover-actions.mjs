import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";
import { assertLabelOutcomes } from "./node/sdk-preamble.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw new Error("Set LUNATIC_ENGINE or pass the absolute engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const result = await build({
  stdin: {
    contents: "export { renderLabel } from './labels'; export { tfs } from './strings'; export { inspectionPanels } from './inspect'; export { begin, event } from './view';",
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true, format: "esm", platform: "node", write: false,
});
const { renderLabel, tfs, inspectionPanels, begin, event } = await import(
  `data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`,
);
const plainLabel = (plain) => ({ plain });
const packLabel = (pack, args = []) => ({ keyed: { reference: { pack }, args } });

function withLocale(locale, run) {
  const previous = globalThis.__lunaticLocale;
  if (locale === undefined) delete globalThis.__lunaticLocale;
  else globalThis.__lunaticLocale = locale;
  try { return run(); }
  finally { globalThis.__lunaticLocale = previous; }
}

test("typed keys resolve while key-shaped plain words stay literal and missing locale records refusals", () => {
  const key = "lunatic/tfs:ui.look.examine";
  assert.equal(renderLabel(plainLabel(key)), key);
  assert.equal(renderLabel(packLabel(key)), globalThis.__lunaticLocale.catalog[key]);
  assertLabelOutcomes([]);

  const missing = withLocale(undefined, () => [
    renderLabel(packLabel(key)),
    tfs("ui.key.primary"),
  ]);
  assert.deepEqual(missing, ["", ""]);
  assertLabelOutcomes([
    { lookup: { s: 0, r: 0, h: null } },
    "unproved_key",
    { lookup: { s: 0, r: 0, h: null } },
    "unproved_key",
  ]);
});

test("representative catalogs preserve variables and fall back to English", async () => {
  const catalog = async (tag) => JSON.parse(await readFile(new URL(`../locale/${tag}.json`, import.meta.url)));
  const en = globalThis.__lunaticLocale.catalog;
  for (const tag of ["zh-hans", "sr-cyrl", "sr-latn"]) {
    const partial = await catalog(tag), merged = { ...en, ...partial };
    for (const [key, value] of Object.entries(partial)) {
      if (en[key]) {
        assert.deepEqual(
          [...value.matchAll(/\{([^}]+)\}/g)].map((m) => m[1]).sort(),
          [...en[key].matchAll(/\{([^}]+)\}/g)].map((m) => m[1]).sort(),
          `${tag}: ${key}`,
        );
      }
    }
    assert.notEqual(merged["lunatic/tfs:ui.look.examine"], en["lunatic/tfs:ui.look.examine"]);
    assert.equal(merged["lunatic/tfs:ui.affordance.spray"], en["lunatic/tfs:ui.affordance.spray"]);
    const [actionText, reqText] = withLocale({ tag, catalog: merged }, () => [
      renderLabel(packLabel("lunatic/tfs:ui.affordance.wire_frame")),
      tfs("ui.look.requires_quantity", {
        item: renderLabel(packLabel("lunatic/tfs:ui.affordance.spray")),
        quantity: "5",
      }),
    ]);
    assert.equal(actionText, merged["lunatic/tfs:ui.affordance.wire_frame"]);
    assert.equal(
      reqText,
      partial["lunatic/tfs:ui.look.requires_quantity"].replace("{quantity}", "5").replace("{item}", "Spray"),
    );
  }
});

test("literal key-looking player names remain literal and nested catalog args translate", () => {
  const nameKey = "lunatic/tfs:ui.test.name";
  const actionKey = "lunatic/tfs:ui.test.action";
  const locale = {
    tag: "en",
    catalog: { ...globalThis.__lunaticLocale.catalog, [nameKey]: "Translated", [actionKey]: "Give {item}" },
  };
  const [name, action] = withLocale(locale, () => [
    renderLabel(plainLabel(nameKey)),
    renderLabel(packLabel(actionKey, [{ name: "item", value: { ref: { pack: nameKey } } }])),
  ]);
  assert.equal(name, nameKey);
  assert.equal(action, "Give Translated");
});

function inspectionScope(scopeKey) {
  return { scopeKey, prefix: "", inViewport: false, generation: 0, wrap: (action) => action };
}

function receipt(sequence, title, sprite, extra = {}) {
  return { sequence, title, sprite, lines: [], ...extra };
}

function inspectionTree(view, scope) {
  begin();
  return inspectionPanels(view, scope);
}

function treeNodes(tree) {
  const nodes = [];
  const visit = (node) => {
    if (!node || typeof node !== "object") return;
    if (Array.isArray(node)) return node.forEach(visit);
    nodes.push(node);
    if (Array.isArray(node.children)) node.children.forEach(visit);
  };
  visit(tree);
  return nodes;
}

function cardTitleIds(tree, kind = "inspect") {
  return treeNodes(tree)
    .filter((node) => typeof node.id === "string" && new RegExp(`^${kind}/\\d+/title$`).test(node.id))
    .map((node) => node.id);
}

function inspectionView(identity, inspections) {
  return { state: { identity: { you: identity }, inspections } };
}

test("inspection projection reads a 20-receipt batch linearly and is stable on repeat", () => {
  const source = Array.from({ length: 20 }, (_, index) =>
    receipt(index + 1, `Receipt ${index + 1}`, `sprite-${index + 1}`));
  const scope = inspectionScope("inspection-read-bound");

  for (const pass of ["arrival", "repeat"]) {
    let reads = 0;
    const inspections = new Proxy(source, {
      get(target, key, receiver) {
        if (typeof key === "string" && /^\d+$/.test(key)) reads += 1;
        return Reflect.get(target, key, receiver);
      },
    });
    const tree = inspectionTree(inspectionView(71, inspections), scope);
    assert.ok(reads <= source.length * 3,
      `${pass} projection should read each receipt in its three linear passes; saw ${reads}`);
    assert.deepEqual(cardTitleIds(tree), ["inspect/20/title", "inspect/19/title", "inspect/18/title"]);
  }
});

test("inspection pins, matters, first duplicate receipts, history, scopes, and dismissal keep their order", () => {
  const scope = inspectionScope("inspection-history-contract");
  const first = receipt(1, "Same examine", "sample");
  let tree = inspectionTree(inspectionView(72, [first]), scope);
  assert.deepEqual(cardTitleIds(tree), ["inspect/1/title"]);
  event({ id: "inspect/1/pin", type: "activate" });

  tree = inspectionTree(inspectionView(72, [first, receipt(2, "Same examine", "sample")]), scope);
  assert.deepEqual(cardTitleIds(tree), ["inspect/2/title"], "a pin follows the newest exact signature");
  assert.equal(treeNodes(tree).find((node) => node.id === "inspect/2/pin")?.text, "Unpin");
  event({ id: "inspection-history", type: "activate" });
  tree = inspectionTree(inspectionView(72, [first, receipt(2, "Same examine", "sample")]), scope);
  assert.deepEqual(cardTitleIds(tree, "history"), ["history/2/title", "history/1/title"]);
  event({ id: "inspection-history-close", type: "activate" });
  tree = inspectionTree(inspectionView(72, [first, receipt(2, "Same examine", "sample")]), scope);
  assert.equal(cardTitleIds(tree, "history").length, 0);
  event({ id: "inspect/2/close", type: "activate" });
  tree = inspectionTree(inspectionView(72, [first, receipt(2, "Same examine", "sample")]), scope);
  assert.deepEqual(cardTitleIds(tree), [], "dismissal removes the toast until a new receipt arrives");

  const matterScope = inspectionScope("inspection-matter-contract");
  const matter = receipt(7, "Matter examine", "beaker", {
    matter: { states: [], temperature_k: 293.15 },
  });
  tree = inspectionTree(inspectionView(73, [matter]), matterScope);
  assert.deepEqual(cardTitleIds(tree), [], "matter-only arrivals do not create toasts");
  event({ id: "inspection-history", type: "activate" });
  tree = inspectionTree(inspectionView(73, [matter]), matterScope);
  assert.deepEqual(cardTitleIds(tree, "history"), ["history/7/title"]);
  event({ id: "history/7/pin", type: "activate" });
  tree = inspectionTree(inspectionView(73, [matter]), matterScope);
  assert.deepEqual(cardTitleIds(tree), ["inspect/7/title"], "history pin opens a matter-only toast");

  const sameMatterSignature = receipt(8, "Matter examine", "beaker");
  tree = inspectionTree(inspectionView(73, [matter, sameMatterSignature]), matterScope);
  assert.deepEqual(cardTitleIds(tree), ["inspect/7/title", "inspect/8/title"],
    "a matter-only held toast survives a matching non-matter arrival");
  assert.equal(treeNodes(tree).find((node) => node.id === "inspect/7/pin")?.text, "Unpin",
    "matter-only status is part of pin refresh equality");
  event({ id: "inspect/8/close", type: "activate" });
  tree = inspectionTree(inspectionView(73, [matter, sameMatterSignature]), matterScope);
  assert.deepEqual(cardTitleIds(tree), ["inspect/7/title"]);

  const otherScope = inspectionScope("inspection-other-scope");
  tree = inspectionTree(inspectionView(73, [matter, sameMatterSignature]), otherScope);
  assert.deepEqual(cardTitleIds(tree), ["inspect/8/title"], "local pins and history do not cross scopes");
  assert.equal(treeNodes(tree).find((node) => node.id === "inspect/8/pin")?.text, "Pin");
  tree = inspectionTree(inspectionView(73, []), matterScope);
  assert.deepEqual(cardTitleIds(tree), [], "empty history resets the scope-local projection");
  tree = inspectionTree(inspectionView(73, [matter, sameMatterSignature]), matterScope);
  assert.deepEqual(cardTitleIds(tree), ["inspect/8/title"]);
  assert.equal(cardTitleIds(tree, "history").length, 0);
  assert.equal(treeNodes(tree).find((node) => node.id === "inspect/8/pin")?.text, "Pin");
  tree = inspectionTree(inspectionView(74, [matter, sameMatterSignature]), matterScope);
  assert.deepEqual(cardTitleIds(tree), ["inspect/8/title"], "identity change clears local history and pins");
  assert.deepEqual(cardTitleIds(tree, "history"), []);
  assert.equal(treeNodes(tree).find((node) => node.id === "inspect/8/pin")?.text, "Pin");

  const duplicateScope = inspectionScope("inspection-first-duplicate");
  const keep = receipt(2, "Kept first", "same-sprite");
  tree = inspectionTree(inspectionView(75, [receipt(1, "Earlier", "earlier"), keep]), duplicateScope);
  event({ id: "inspect/2/pin", type: "activate" });
  const duplicateView = inspectionView(75, [
    receipt(1, "Earlier", "earlier"), keep,
    receipt(2, "Duplicate later", "same-sprite"),
    receipt(3, "Duplicate later", "same-sprite"),
  ]);
  tree = inspectionTree(duplicateView, duplicateScope);
  assert.deepEqual(cardTitleIds(tree), ["inspect/2/title", "inspect/2/title", "inspect/3/title"],
    "the per-sequence index keeps find's first receipt when sequence ids repeat");
});
