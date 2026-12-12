import assert from "node:assert/strict";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";
import { assertLabelOutcomes } from "./node/sdk-preamble.mjs";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw Error("Pass the engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const result = await build({
  stdin: {
    contents: "export { renderLabel } from './labels'; export { buildBody } from './documents/build';",
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true,
  format: "esm",
  platform: "node",
  write: false,
});
const UI = await import(`data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`);
const { catalog } = globalThis.__lunaticLocale;

const packLabel = (pack, args = []) => ({ keyed: { reference: { pack }, args } });
const structuralLabel = (structural, args = []) => ({ keyed: { reference: { structural }, args } });

function withLocale(locale, run) {
  const previous = globalThis.__lunaticLocale;
  globalThis.__lunaticLocale = locale;
  try { return run(); }
  finally { globalThis.__lunaticLocale = previous; }
}

function findNode(nodes, id) {
  for (const node of nodes) {
    if (node.id === id) return node;
    const child = findNode(node.children ?? [], id);
    if (child) return child;
  }
  return undefined;
}

test("the shared title screen resolves its pack words", () => {
  assert.equal(catalog["lunatic/tfs:title.heading"], "Tales from Space");
  assert.equal(UI.renderLabel(packLabel("lunatic/tfs:title.editor")), "Map editor");
  assert.equal(UI.renderLabel(packLabel("lunatic/tfs:title.connect")), "Connect to a server");
  assert.equal(UI.renderLabel(packLabel("lunatic/tfs:title.language")), "Language");
});

test("the browser playtest refusal resolves its pack-worded reason", () => {
  assert.equal(UI.renderLabel(packLabel("lunatic/tfs:editor.playtest_unavailable")),
    "Playtest requires the desktop app.");
});

test("structural labels use the pack's fully-qualified catalog key", () => {
  assert.equal(UI.renderLabel(structuralLabel("link.state.online")), catalog["lunatic/tfs:module.link.state.online"]);
});

test("named arguments preserve literal and structural reference kinds", () => {
  const args = [
    { name: "address", value: { plain: "02-4a" } },
    { name: "state", value: { ref: { structural: "link.state.online" } } },
  ];
  assert.equal(UI.renderLabel(structuralLabel("link.member", args)), "02-4a — online");
  assert.equal(UI.renderLabel(packLabel("lunatic/tfs:module.link.member", args)), "02-4a — online");
});

test("build recipe names resolve the entity key in the active locale", () => {
  const key = "lunatic/tfs:entity.ice_floor.name";
  const translated = "Eisplatte";
  const locale = {
    ...globalThis.__lunaticLocale,
    tag: "de-test",
    catalog: { ...catalog, [key]: translated },
  };
  const { recipeName, entityName } = withLocale(locale, () => {
    const rows = UI.buildBody("doc/17/3", { id: 17, generation: 3, title: "Construction" }, {
      kind: "build",
      recipes: [{ recipe: "ice_floor", sprite: "ice_floor-0", have: 1, cost: 1, secs: 1.5 }],
    }, true);
    return {
      recipeName: findNode(rows, "doc/17/3/recipe/0/name")?.text,
      entityName: UI.renderLabel(packLabel(key)),
    };
  });

  assert.equal(entityName, translated);
  assert.equal(recipeName, entityName);
});

test("key-shaped plain text stays literal and a missing reference records a refusal", () => {
  const key = "lunatic/tfs:module.link.state.online";
  assert.equal(UI.renderLabel({ plain: key }), key);
  assert.equal(UI.renderLabel(packLabel(key)), catalog[key]);
  assertLabelOutcomes([]);
  assert.equal(UI.renderLabel(packLabel("lunatic/tfs:ui.actions.missing")), "");
  assertLabelOutcomes([{ lookup: { s: 0, r: 0, h: null } }, "unproved_key"]);
});
