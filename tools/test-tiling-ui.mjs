import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";
import { resolve } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { test } from "node:test";

const engine = process.argv[2] ?? process.env.LUNATIC_ENGINE;
if (!engine) throw new Error("Set LUNATIC_ENGINE or pass the absolute engine checkout path.");
const { build } = await import(pathToFileURL(resolve(engine, "pack-ui/node_modules/esbuild/lib/main.js")));
const result = await build({
  stdin: {
    contents: "export { tilingBody, tilingShortcut } from './documents/tiling'; export { begin } from './view';",
    resolveDir: fileURLToPath(new URL("../ui", import.meta.url)),
    loader: "ts",
  },
  alias: { "@lunatic/ui": resolve(engine, "pack-ui/sdk/index.ts") },
  bundle: true,
  format: "esm",
  platform: "node",
  write: false,
});
globalThis.__lunaticLocale = {
  tag: "en",
  catalog: JSON.parse(await readFile(new URL("../locale/en.json", import.meta.url), "utf8")),
};
const { tilingBody, tilingShortcut, begin } = await import(
  `data:text/javascript;base64,${Buffer.from(result.outputFiles[0].text).toString("base64")}`,
);

const doc = { id: 12, generation: 1, title: "Rapid tiling device" };

const baseState = {
  kind: "tiling",
  mode: "rtd",
  sets: [
    { value: "0", id: "tiled", label: "Tiled Floor" },
    { value: "1", id: "textured", label: "Textured Floor" },
  ],
  kinds: [
    { value: "0", id: "grid", label: "Grid", previews: { tiled: "floor", textured: "textured_floor" } },
    { value: "1", id: "large", label: "Large", previews: { tiled: "floor_tiles_large", textured: "textured_floor_large" } },
    { value: "2", id: "half", label: "Half", previews: { tiled: "floor_tiles_half_h", textured: "textured_floor_half_h" } },
    { value: "3", id: "edge", label: "Edge", previews: { tiled: "floor_tiles_edge_s", textured: "textured_floor_edge_s" } },
    { value: "4", id: "corner", label: "Corner", previews: { tiled: "floor_tiles_corner_se", textured: "textured_floor_corner_se" } },
  ],
  paints: [
    { value: "0", id: "gray", label: "Gray", swatch: "#979797" },
    { value: "1", id: "white", label: "White", swatch: "#FFFFFF" },
    { value: "2", id: "dark", label: "Dark", swatch: "#414246" },
  ],
  slots: [
    { value: "0", slot: "nw", label: "Northwest", short_label: "NW" },
    { value: "1", slot: "n", label: "North", short_label: "N" },
    { value: "2", slot: "ne", label: "Northeast", short_label: "NE" },
    { value: "3", slot: "w", label: "West", short_label: "W" },
    { value: "4", slot: "center", label: "Center", short_label: "·" },
    { value: "5", slot: "e", label: "East", short_label: "E" },
    { value: "6", slot: "sw", label: "Southwest", short_label: "SW" },
    { value: "7", slot: "s", label: "South", short_label: "S" },
    { value: "8", slot: "se", label: "Southeast", short_label: "SE" },
  ],
  valid_dirs: {
    grid: ["center"],
    large: ["center"],
    half: ["n", "s", "e", "w"],
    edge: ["n", "s", "e", "w"],
    corner: ["nw", "ne", "se", "sw"],
  },
  layers: [
    { value: "0", id: "hide_subfloor", label: "Hide Subfloor" },
    { value: "1", id: "show_subfloor", label: "Show Subfloor" },
  ],
  rtd: { matter: 350, max_matter: 350, copied_decals: 1 },
};

function findNode(nodes, pred) {
  for (const node of nodes ?? []) {
    if (!node || typeof node !== "object") continue;
    if (pred(node)) return node;
    const hit = findNode(node.children, pred);
    if (hit) return hit;
  }
  return null;
}

test("tilingBody renders Kinds above Paints and omits invalid compass slots per kind", () => {
  begin();
  const nodes = tilingBody("doc/12/1", doc, baseState, {
    "dial.mode": { kind: "choice", value: "0" },
    "dial.set": { kind: "choice", value: "1" },
    "dial.kind": { kind: "choice", value: "3" }, // edge -> n,s,e,w only
    "dial.paint": { kind: "choice", value: "2" },
    "dial.dir": { kind: "choice", value: "1" },
    "dial.layer": { kind: "choice", value: "1" },
  }, true);
  const kindsIdx = nodes.findIndex((n) => n.id === "doc/12/1/kinds");
  const paintsIdx = nodes.findIndex((n) => n.id === "doc/12/1/paints");
  assert(kindsIdx >= 0 && paintsIdx >= 0 && kindsIdx < paintsIdx, "Kinds renders above Paints");
  const compass = findNode(nodes, (n) => n.id === "doc/12/1/dir/compass");
  assert(compass, "compass node present");
  const activeButtons = compass.children.filter((c) => c.type === "button").map((c) => c.id);
  assert.deepEqual(activeButtons, [
    "doc/12/1/dir/1", // n
    "doc/12/1/dir/3", // w
    "doc/12/1/dir/5", // e
    "doc/12/1/dir/7", // s
  ], "edge kind populates only N/W/E/S compass slots");
  const preview = findNode(nodes, (n) => n.id === "doc/12/1/kind/3/icon");
  assert.equal(preview?.asset, "textured_floor_edge_s", "uses active textured set preview sprite");
});

test("tilingShortcut intercepts Numpad/R/Shift+R/Shift+C when open and passes through when closed", () => {
  const closed = tilingShortcut("target.8", {}, []);
  assert.equal(closed.handled, false);

  const openDoc = {
    ...doc,
    state: {
      document: "script",
      status: 2,
      data: baseState,
      live: { "dial.kind": { kind: "choice", value: "3" } }, // edge
    },
  };
  const north = tilingShortcut("target.8", {}, [openDoc]);
  assert.equal(north.handled, true);
  assert.equal(north.action?.act, "set_dir_1");

  const diagInvalid = tilingShortcut("target.7", {}, [openDoc]);
  assert.equal(diagInvalid.handled, true);
  assert.equal(diagInvalid.action, undefined, "diagonal slot consumed with no command for edge kind");

  const centerInvalid = tilingShortcut("tiling.center", {}, [openDoc]);
  assert.equal(centerInvalid.handled, true);
  assert.equal(centerInvalid.action, undefined);

  assert.equal(tilingShortcut("throw_mode", {}, [openDoc]).action?.act, "rotate_cw");
  assert.equal(tilingShortcut("tiling.rotate_ccw", {}, [openDoc]).action?.act, "rotate_ccw");
  assert.equal(tilingShortcut("tiling.cycle_paint", {}, [openDoc]).action?.act, "cycle_paint");
});

test("catwalk mode hides Set, Direction, and Layer and only intercepts Shift+C", () => {
  begin();
  const catwalkState = {
    kind: "tiling",
    mode: "catwalk",
    sets: [{ value: "0", id: "catwalk", label: "Catwalk Floor" }],
    kinds: [
      { value: "0", id: "iron", label: "Iron", previews: { catwalk: "catwalk_floor_iron" } },
      { value: "1", id: "smooth_iron", label: "Smooth Iron", previews: { catwalk: "catwalk_floor_smooth_iron" } },
      { value: "2", id: "maintenance", label: "Maintenance", previews: { catwalk: "catwalk_floor_maint" } },
      { value: "3", id: "titanium", label: "Titanium", previews: { catwalk: "catwalk_floor_titanium" } },
    ],
    paints: [
      { value: "0", id: "gray", label: "Gray", swatch: "#979797" },
      { value: "1", id: "white", label: "White", swatch: "#FFFFFF" },
      { value: "2", id: "dark", label: "Dark", swatch: "#414246" },
      { value: "3", id: "titanium_white", label: "Titanium White", swatch: "#F1EAEC" },
      { value: "4", id: "titanium_blue", label: "Titanium Blue", swatch: "#72BFE8" },
    ],
    slots: [],
    valid_dirs: {},
    layers: [],
  };
  const nodes = tilingBody("doc/13/1", doc, catwalkState, {
    "dial.kind": { kind: "choice", value: "3" },
    "dial.paint": { kind: "choice", value: "4" },
  }, true);
  assert.equal(nodes.find((n) => n.id === "doc/13/1/set"), undefined, "single set hidden");
  assert.equal(nodes.find((n) => n.id === "doc/13/1/dir"), undefined, "compass hidden");
  assert.equal(nodes.find((n) => n.id === "doc/13/1/layer"), undefined, "layer hidden");
  const kindsIdx = nodes.findIndex((n) => n.id === "doc/13/1/kinds");
  const paintsIdx = nodes.findIndex((n) => n.id === "doc/13/1/paints");
  assert(kindsIdx >= 0 && paintsIdx >= 0 && kindsIdx < paintsIdx, "Kinds renders above Paints");
  const openDoc = { ...doc, state: { document: "script", status: 2, data: catwalkState, live: {} } };
  assert.equal(tilingShortcut("tiling.cycle_paint", {}, [openDoc]).action?.act, "cycle_paint");
  assert.equal(tilingShortcut("target.8", {}, [openDoc]).handled, false, "Numpad passes through");
  assert.equal(tilingShortcut("throw_mode", {}, [openDoc]).handled, false, "R passes through");
});
