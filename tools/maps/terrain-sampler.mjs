// Edit this file and run `node tools/maps/terrain-sampler.mjs` to regenerate
// maps/terrain_sampler.ron. A run overwrites any editor save of the map.
import { writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const SIZE = 64;
const BLANK = "_";
const PIER_DECK = "p";
const POOL_WATER = "s";
const PLATING = "=";
const FLOOR = "f";
const WALL = "#";
const LEAD_WINDOW = "w";
const OPEN = "o";
const legend = {
  [BLANK]: `(composition: ())`,
  [PIER_DECK]: `(composition: (components: [(component: "catwalk")]))`,
  [POOL_WATER]: `(composition: (substrate: Named("ground"), material: Named("sea_shallows")))`,
  [PLATING]: `(composition: (components: [(component: "station_base")]))`,
  [FLOOR]: `(composition: (components: [(component: "station_base"), (component: "floor_tiles")]))`,
  [WALL]: `(composition: (components: [(component: "station_base"), (component: "wall")]))`,
  [LEAD_WINDOW]: `(composition: (components: [(component: "station_base"), (component: "grille"), (component: "lead_window_pane")]))`,
  [OPEN]: `(composition: (substrate: Open))`,
};

// Default soil, with hints on the columns that change its material or shape.
const SOIL = ".";
const SAND = "a";
const SEA = "w";
const LAKE = "l";
const GRASS = "g";
const MOSS = "m";
const RAISED = "^";
const HOUSE_CUT = "h";
const groundLegend = {
  [SAND]: `(material: Some(Blend("sand_ground")))`,
  [SEA]: `(liquid: Some("sea_water"))`,
  [LAKE]: `(liquid: Some("lake_water"))`,
  [GRASS]: `(cover: Some("grass"))`,
  [MOSS]: `(cover: Some("moss"))`,
  [RAISED]: `(height: 1, material: Some(Role("rock")))`,
  [HOUSE_CUT]: `(height: 1)`,
};

const PIER = { x0: 36, x1: 58, y0: 31, y1: 32 };
const POOL = { x0: 27, x1: 31, y0: 35, y1: 36 };
const POOL_RIM = { x0: 26, x1: 32, y0: 34, y1: 37 };
const CLIFF_BAND = { x0: 24, x1: 41, y0: 38, y1: 40 };
const RIDGE_BAND = { x0: 6, x1: 22, y0: 46, y1: 48 };
const MEADOW = { x0: 4, x1: 24, y0: 22, y1: 36 };
const MOSS_BED = { x0: 26, x1: 30, y0: 24, y1: 30 };
const HOUSE = { x0: 19, x1: 25, y0: 22, y1: 28 };
const HOUSE_ENTRY_X = 22;
const STAIR_Y = 24;
const CLIFF_STEP = `StepOf("half", Blend("silica_ground"))`;
const SAND_STEP = `StepOf("half", Blend("sand_ground"))`;

const shoreX = (y) => 44 + Math.round(2 * Math.sin(y / 5));
const inEllipse = (x, y, cx, cy, rx, ry) =>
  ((x - cx) / rx) ** 2 + ((y - cy) / ry) ** 2 <= 1;
const inBox = (b, x, y) => x >= b.x0 && x <= b.x1 && y >= b.y0 && y <= b.y1;
const onEdge = (b, x, y) => x === b.x0 || x === b.x1 || y === b.y0 || y === b.y1;

function isGarageFloor(x, y) {
  if (!inBox(HOUSE, x, y)) return false;
  const bay = y === HOUSE.y1 && (x === HOUSE_ENTRY_X || x === HOUSE_ENTRY_X + 1);
  return bay || !onEdge(HOUSE, x, y);
}

function groundHint(x, y) {
  const edge = shoreX(y);
  if (x >= edge) return SEA;
  if (inEllipse(x, y, 14, 12, 8, 5)) return LAKE;
  // The garage floors open the raised columns; its perimeter stays solid rock.
  if (isGarageFloor(x, y)) return HOUSE_CUT;
  if (inBox(HOUSE, x, y) || inEllipse(x, y, 22, 21, 7, 5) || inBox(RIDGE_BAND, x, y)) return RAISED;
  if (x >= edge - 10 || inEllipse(x, y, 14, 12, 10, 7)) return SAND;
  if (inBox(CLIFF_BAND, x, y) || inBox(POOL_RIM, x, y)) return SOIL;
  if (inBox(MEADOW, x, y)) return GRASS;
  if (inBox(MOSS_BED, x, y)) return MOSS;
  return SOIL;
}

function groundTile(x, y) {
  if (inBox(PIER, x, y)) return PIER_DECK;
  if (inBox(POOL, x, y)) return POOL_WATER;
  if (isGarageFloor(x, y)) return PLATING;
  return BLANK;
}

const upperWindows = [HOUSE_ENTRY_X - 1, HOUSE_ENTRY_X + 1];
function upperTile(x, y) {
  // Open and inherited sky take the floor and face of a full block below.
  if (!inBox(HOUSE, x, y)) return groundHint(x, y) === RAISED ? OPEN : BLANK;
  if (x === HOUSE_ENTRY_X && y === STAIR_Y) return OPEN;
  if (x === HOUSE_ENTRY_X && y === HOUSE.y0) return FLOOR;
  if (y === HOUSE.y1 && upperWindows.includes(x)) return LEAD_WINDOW;
  return onEdge(HOUSE, x, y) ? WALL : FLOOR;
}

function roofTile(x, y) {
  return inBox(HOUSE, x, y) ? PLATING : BLANK;
}

const hintRows = [];
const groundRows = [];
const upperRows = [];
const roofRows = [];
const solid = [];
for (let y = 0; y < SIZE; y++) {
  let hints = "";
  let ground = "";
  let upper = "";
  let roof = "";
  for (let x = 0; x < SIZE; x++) {
    hints += groundHint(x, y);
    ground += groundTile(x, y);
    upper += upperTile(x, y);
    roof += roofTile(x, y);
    if (inBox(CLIFF_BAND, x, y)) solid.push([x, y, CLIFF_STEP]);
    if (inBox(POOL_RIM, x, y) && onEdge(POOL_RIM, x, y)) solid.push([x, y, SAND_STEP]);
  }
  hintRows.push(hints);
  groundRows.push(ground);
  upperRows.push(upper);
  roofRows.push(roof);
}

const groundStructures = [
  [36, 35, "player_spawn", { fallback: true }],
  [31, 33, "outcrop"],
  [40, 35, "outcrop"],
  [24, 42, "outcrop"],
  [38, 28, "outcrop.cluster"],
  [30, 31, "outcrop.cluster"],
  [10, 43, "outcrop.cluster"],
  [HOUSE_ENTRY_X, STAIR_Y, "stairs", { dir: "north" }],
  [20, 24, "rack"],
  [24, 27, "crate"],
];
const upperStructures = [
  // An unpowered open leaf stays passable on the walk to the plateau.
  [HOUSE_ENTRY_X, HOUSE.y0, "airlock.glass", { open: true }],
  [20, 26, "wood_table"],
  [24, 26, "locker"],
];

const q = (s) => JSON.stringify(s);
const byBytes = (a, b) => (a < b ? -1 : a > b ? 1 : 0);
const byReading = (a, b) => a[1] - b[1] || a[0] - b[0];
const rectSpans = (x0, y0, x1, y1) =>
  Array.from({ length: y1 - y0 + 1 }, (_, i) => ({ y: y0 + i, x0, x1 }));
const maskSpans = (x0, y0, x1, y1, pred) => {
  const spans = [];
  for (let y = y0; y <= y1; y++) {
    let start = -1;
    for (let x = x0; x <= x1; x++) {
      if (pred(x, y)) {
        if (start < 0) start = x;
      } else if (start >= 0) {
        spans.push({ y, x0: start, x1: x - 1 });
        start = -1;
      }
    }
    if (start >= 0) spans.push({ y, x0: start, x1 });
  }
  return spans;
};
const normalizeSpans = (spans) => {
  const sorted = spans
    .map(({ y, x0, x1 }) => ({ y, x0, x1 }))
    .sort((a, b) => a.y - b.y || a.x0 - b.x0 || a.x1 - b.x1);
  const out = [];
  for (const span of sorted) {
    const prev = out[out.length - 1];
    if (prev && prev.y === span.y && span.x0 <= prev.x1 + 1) {
      prev.x1 = Math.max(prev.x1, span.x1);
    } else {
      out.push(span);
    }
  }
  return out;
};
const formatTaggedArea = ({ key, nameKey, priority = 0, spans = [], tags = [], kind, fields = {} }) => {
  const parts = [`key: ${q(key)}`, `name: (key: ${q(nameKey)})`];
  if (priority !== 0) parts.push(`priority: ${priority}`);
  const normSpans = normalizeSpans(spans);
  if (normSpans.length > 0) {
    parts.push(`spans: [${normSpans.map(({ y, x0, x1 }) => `(y: ${y}, x0: ${x0}, x1: ${x1})`).join(", ")}]`);
  }
  const normTags = [...new Set(tags)].sort(byBytes);
  if (normTags.length > 0) parts.push(`tags: [${normTags.map(q).join(", ")}]`);
  if (kind !== undefined) parts.push(`kind: ${q(kind)}`);
  const fieldEntries = Object.entries(fields).sort(([a], [b]) => byBytes(a, b));
  if (fieldEntries.length > 0) {
    parts.push(`fields: {${fieldEntries.map(([k, v]) => `${q(k)}: ${q(v)}`).join(", ")}}`);
  }
  return `(${parts.join(", ")})`;
};
const groundAreas = [
  {
    key: "cliff_house_lower",
    nameKey: "lunatic/tfs:area.cliff_house_lower.name",
    priority: 10,
    spans: maskSpans(HOUSE.x0, HOUSE.y0, HOUSE.x1, HOUSE.y1, isGarageFloor),
    tags: ["room"],
    kind: "room",
  },
  {
    key: "meadow",
    nameKey: "lunatic/tfs:area.meadow.name",
    priority: -5,
    spans: maskSpans(MEADOW.x0, MEADOW.y0, MEADOW.x1, MEADOW.y1, (x, y) => groundHint(x, y) === GRASS),
    tags: ["exterior"],
  },
  {
    key: "pier",
    nameKey: "lunatic/tfs:area.pier.name",
    spans: rectSpans(PIER.x0, PIER.y0, PIER.x1, PIER.y1),
    tags: ["exterior"],
  },
  {
    key: "wading_pool",
    nameKey: "lunatic/tfs:area.wading_pool.name",
    spans: rectSpans(POOL.x0, POOL.y0, POOL.x1, POOL.y1),
    tags: ["exterior"],
  },
];
const upperAreas = [
  {
    key: "cliff_house_upper",
    nameKey: "lunatic/tfs:area.cliff_house_upper.name",
    priority: 10,
    spans: rectSpans(HOUSE.x0 + 1, HOUSE.y0 + 1, HOUSE.x1 - 1, HOUSE.y1 - 1),
    tags: ["room"],
    kind: "room",
  },
];
const block = (name, entries) =>
  entries.length
    ? [`            ${name}: [`, ...entries.map((entry) => `                ${entry},`), "            ],"]
    : [];
const taggedAreasBlock = (areas) =>
  block("tagged_areas", [...areas].sort((a, b) => byBytes(a.key, b.key)).map(formatTaggedArea));
const placements = (entries) =>
  [...entries].sort(byReading).map(([x, y, id, props]) =>
    `(${x}, ${y}, ${q(id)}${props ? `, ${q(props)}` : ""})`,
  );
const rows = (entries) => block("rows", entries.map(q));
const legendLines = (entries, indent) =>
  Object.keys(entries).sort().map((glyph) => `${indent}'${glyph}': ${entries[glyph]},`);

const out = [
  "// Terrain sampler. Generated by tools/maps/terrain-sampler.mjs.",
  "// Coordinates are (x, y) from the top left of a 64 × 64 map.",
  "// The sea east of the sand and the lake at (14, 12) fill level -1.",
  "// At level 0, the pier spans (36–58, 31–32). The spawn is at (36, 35),",
  "// with a rimmed wading pool to its west and quartz steps at y 38–40.",
  "// Enter the cliff house from (22, 29) and take the stairs north to level +1.",
  "// The upper door at (22, 22) opens onto the generated rock plateau.",
  "(",
  '    name: "terrain sampler",',
  '    needs: ["gravity"],',
  "    environment: (",
  "        kind: Exact(terrestrial),",
  "        surface_temperature_k: Exact(293.15),",
  "    ),",
  "    legend: {",
  ...legendLines(legend, "        "),
  "    },",
  "    ground: (",
  "        legend: {",
  ...legendLines(groundLegend, "            "),
  "        },",
  "        rows: [",
  ...hintRows.map((r) => `            ${q(r)},`),
  "        ],",
  "    ),",
  "    levels_below_ground: 1,",
  "    levels: [",
  "        (",
  ...rows(Array.from({ length: SIZE }, () => BLANK.repeat(SIZE))),
  "        ),",
  "        (",
  ...rows(groundRows),
  ...taggedAreasBlock(groundAreas),
  ...block("structures", placements(groundStructures)),
  ...block("solid", solid.map(([x, y, fill]) => `(${x}, ${y}, ${fill})`)),
  "        ),",
  "        (",
  ...rows(upperRows),
  ...taggedAreasBlock(upperAreas),
  ...block("structures", placements(upperStructures)),
  "        ),",
  "    ],",
  "    roof: [",
  ...roofRows.map((r) => `        ${q(r)},`),
  "    ],",
  ")",
  "",
];

const target = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "maps", "terrain_sampler.ron");
writeFileSync(target, out.join("\n"));
console.log(`wrote ${target}`);
