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
    contents: "export { renderLabel } from './labels'; export { buildBody } from './documents/build'; export { dialsBody } from './documents/dials'; export { powerBody } from './documents/power';",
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

test("multi-cell power panel ports group side headings and render compact line cards", () => {
  const rows = UI.powerBody(
    "doc/21/1",
    { id: 21, generation: 1, title: "gravity battery" },
    { kind: "power", gravity_controls: true },
    {
      ports: {
        kind: "reading",
        value: [
          {
            cell: 1,
            layer: 0,
            channel: "l1",
            cell_key: "engine.cell.east",
            label: "east l1",
            mode: "output",
            in_w: 0,
            out_w: 324,
            active: true,
            reserve: true,
          },
          {
            cell: 1,
            layer: 1,
            channel: "l2",
            cell_key: "engine.cell.east",
            label: "east l2",
            mode: "input",
            in_w: 180,
            out_w: 0,
            active: true,
            reserve: false,
          },
          {
            cell: 0,
            layer: 1,
            channel: "l2",
            label: "l2",
            mode: "input",
            in_w: 0,
            out_w: 0,
            active: true,
          },
          {
            cell: 2,
            layer: 0,
            channel: "toString",
            cell_key: "bad.cell.key",
            label: "aux port",
            mode: "ignore",
            in_w: 0,
            out_w: 0,
          },
          {
            cell: 3,
            layer: 0,
            channel: "l3",
            cell_key: "bad.cell.key",
            label: "   ",
            mode: "output",
            in_w: 0,
            out_w: 0,
            active: false,
          },
        ],
      },
    },
    true,
  );
  const eastHeading = findNode(rows, "doc/21/1/port-side/1");
  assert.equal(eastHeading?.text, "the east side");
  assert.deepEqual(eastHeading?.class, ["power-side-heading"]);
  assert.equal(findNode(rows, "doc/21/1/port-side/0"), undefined);
  assert.equal(findNode(rows, "doc/21/1/port-side/2"), undefined);
  assert.equal(findNode(rows, "doc/21/1/port-side/3"), undefined);

  assert.equal(findNode(rows, "doc/21/1/port/1/0/title")?.text, "Line 1");
  assert.equal(findNode(rows, "doc/21/1/port/1/1/title")?.text, "Line 2");
  assert.equal(findNode(rows, "doc/21/1/port/0/1/title")?.text, "Line 2");
  assert.equal(findNode(rows, "doc/21/1/port/2/0/title")?.text, "aux port");
  assert.equal(findNode(rows, "doc/21/1/port/3/0/title")?.text, "Line 3");

  const outFlow = findNode(rows, "doc/21/1/port/1/0/flow");
  assert.deepEqual(outFlow?.class, ["power-line-flow-out"]);
  assert.equal(outFlow?.text, catalog["lunatic/tfs:ui.power.flow_out"]?.replace("{watts}", "324"));

  const inFlow = findNode(rows, "doc/21/1/port/1/1/flow");
  assert.deepEqual(inFlow?.class, ["power-line-flow-in"]);
  assert.equal(inFlow?.text, catalog["lunatic/tfs:ui.power.flow_in"]?.replace("{watts}", "180"));

  const idleFlow = findNode(rows, "doc/21/1/port/0/1/flow");
  assert.deepEqual(idleFlow?.class, ["power-line-flow-dead"]);
  assert.equal(idleFlow?.text, catalog["lunatic/tfs:ui.power.flow_idle"]);

  const ignoredFlow = findNode(rows, "doc/21/1/port/2/0/flow");
  assert.deepEqual(ignoredFlow?.class, ["power-line-flow-dead"]);
  assert.equal(ignoredFlow?.text, catalog["lunatic/tfs:ui.power.dead"]);

  const deadFlow = findNode(rows, "doc/21/1/port/3/0/flow");
  assert.deepEqual(deadFlow?.class, ["power-line-flow-dead"]);
  assert.equal(deadFlow?.text, catalog["lunatic/tfs:ui.power.dead"]);

  const fedReserve = findNode(rows, "doc/21/1/port/1/0/reserve");
  assert.equal(fedReserve?.text, catalog["lunatic/tfs:ui.power.rsv_fed"]);
  assert.ok(fedReserve?.class?.includes("btn-selected"));
  assert.ok(fedReserve?.class?.includes("power-line-reserve"));

  const darkReserve = findNode(rows, "doc/21/1/port/1/1/reserve");
  assert.equal(darkReserve?.text, catalog["lunatic/tfs:ui.power.rsv_dark"]);
  assert.ok(darkReserve?.class?.includes("btn-default"));
  assert.ok(darkReserve?.class?.includes("power-line-reserve"));

  const activeMode = findNode(rows, "doc/21/1/port/1/0/mode/output");
  assert.ok(activeMode?.class?.includes("btn-selected"));
  assert.equal(activeMode?.disabled, true);
  const idleMode = findNode(rows, "doc/21/1/port/1/0/mode/input");
  assert.ok(idleMode?.class?.includes("btn-default"));
  assert.equal(idleMode?.disabled, undefined);

  const stopButton = findNode(rows, "doc/21/1/action/stop");
  assert.ok(stopButton?.class?.includes("btn-default"));

  assertLabelOutcomes([]);
});

test("dialsBody renders compass layout with optional center button and stable option ids", () => {
  const doc = { id: 9, generation: 1, title: "rapid pipe dispenser" };
  const state = {
    kind: "dials",
    dials: [
      {
        key: "facing",
        label: "Facing",
        direct: true,
        layout: "compass",
        options: [
          { value: "0", label: "Auto", slot: "center", short_label: "Auto" },
          { value: "1", label: "North", slot: "n", short_label: "N" },
          { value: "2", label: "East", slot: "e", short_label: "E" },
          { value: "3", label: "South", slot: "s", short_label: "S" },
          { value: "4", label: "West", slot: "w", short_label: "W" },
        ],
      },
      {
        key: "mark_facing",
        label: "Mark facing",
        direct: false,
        layout: "compass",
        options: [
          { value: "0", label: "South", slot: "s", short_label: "S" },
          { value: "1", label: "North", slot: "n", short_label: "N" },
          { value: "2", label: "East", slot: "e", short_label: "E" },
          { value: "3", label: "West", slot: "w", short_label: "W" },
        ],
      },
    ],
  };
  const live = {
    "dial.facing": { kind: "choice", value: "0" },
    "dial.mark_facing": { kind: "choice", value: "2" },
  };
  const rows = UI.dialsBody("doc/9/1", doc, state, live, true);
  const autoCompass = findNode(rows, "doc/9/1/dial/facing/compass");
  assert.equal(autoCompass?.children?.length, 9);
  for (const corner of [0, 2, 6, 8]) {
    assert.equal(autoCompass.children[corner].type, "row");
    assert.deepEqual(autoCompass.children[corner].class, ["compass-spacer"]);
  }
  assert.equal(autoCompass.children[4].id, "doc/9/1/dial/facing/0");
  assert.equal(autoCompass.children[4].text, "Auto");
  assert.equal(autoCompass.children[4].label, "Auto");
  assert.ok(autoCompass.children[4].class.includes("compass-cell-on"));
  assert.equal(autoCompass.children[1].id, "doc/9/1/dial/facing/1");
  assert.equal(autoCompass.children[1].text, "N");
  assert.equal(autoCompass.children[1].label, "North");
  assert.equal(autoCompass.children[3].id, "doc/9/1/dial/facing/4");
  assert.equal(autoCompass.children[5].id, "doc/9/1/dial/facing/2");
  assert.equal(autoCompass.children[7].id, "doc/9/1/dial/facing/3");

  const cardinalCompass = findNode(rows, "doc/9/1/dial/mark_facing/compass");
  assert.equal(cardinalCompass?.children?.length, 9);
  assert.equal(cardinalCompass.children[4].type, "row");
  assert.deepEqual(cardinalCompass.children[4].class, ["compass-spacer"]);
  assert.equal(cardinalCompass.children[5].id, "doc/9/1/dial/mark_facing/2");
  assert.equal(cardinalCompass.children[5].text, "E");
  assert.ok(cardinalCompass.children[5].class.includes("compass-cell-on"));

  const inactive = UI.dialsBody("doc/9/1", doc, state, live, false);
  const inactiveAuto = findNode(inactive, "doc/9/1/dial/facing/0");
  assert.equal(inactiveAuto?.disabled, true);
  assertLabelOutcomes([]);
});
