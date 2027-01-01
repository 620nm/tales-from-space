// Edit this file and run `node tools/maps/shuttle-yard.mjs` to regenerate
// maps/shuttle_yard.ron. A run overwrites any editor save of the map.
import { writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { berth as serviceBerth } from "./berth.mjs";
import { crossings, flightPaths } from "./flight-lanes.mjs";

const WIDTH = 56;
// The liner leaves pad B southward and is 48 tiles on when its takeoff ends
// (content/regions/motions.ron). It is over the map until then, and so is all
// that its pilot sees.
const HEIGHT = 100;
const LOWEST = -1;
const TOP = 3;

// Level 0 takes content/blends/cryo_air.luau. Gas rows hold p/RT mol per m³.
const OUTSIDE_K = 200;
const METHANE_PA = 7500;
const HCN_PA = 200;
const NITROGEN_PA = 150000 - METHANE_PA - HCN_PA;
const gasDensity = (pressurePa) => pressurePa / (8.314 * OUTSIDE_K);

const GROUND = "_";
const OPEN = "o";
const WALL = "#";
const GLASS = "|";
const FLOOR = "f";
const PLATING = "=";
const deck = (...components) =>
  `(composition: (components: [${["station_base", ...components].map((c) => `(component: "${c}")`).join(", ")}]))`;
const legend = {
  [GROUND]: `(composition: ())`,
  [OPEN]: `(composition: (substrate: Open))`,
  [WALL]: deck("wall"),
  [GLASS]: deck("grille", "reinforced_window_pane"),
  [FLOOR]: deck("floor_tiles"),
  [PLATING]: deck(),
};

// One berth's hull footprint: `x` is the aisle, and the bow touches the
// concourse. Both have room for the liner. The courier flies to A, with a tile to
// spare on either side and two at the stern for what people build onto it.
// `apron` is the gate tile of a surface pad whose bow points south instead, at a
// pier that runs south from the concourse. A ship turns round as it docks there.
// One that points east or west flies over pad A (flight-lanes.mjs).
const BERTHS = [
  { letter: "a", x: 10, width: 9, height: 13, line1: "BERTH A" },
  { letter: "b", x: 20, width: 9, height: 13, line1: "BERTH B", apron: { x: 30, y: 43 } },
];
// The bow row of each deck. Their rows never overlap, so the approach over
// the surface pads stays open to the sky.
const DECKS = [
  { site: "terminal", y: 9, z: 2 },
  { site: "apron", y: 30, z: 0 },
];
const HALL = { x0: 5, x1: 26 };
// The snowfield the round opens with, around the two surface pads and south of
// them.
const FIELD = { x0: 1, x1: 54, y0: 24, y1: 98 };
// The tanker's two berths, east of every other lane. It has no door for people,
// so its berths stand in glass passages that run on from the pier's room and from
// the upper hall.
const OIL = {
  ship: "tanker", width: 7, height: 11,
  apron: { x: 47, y: 43, z: 0, facing: "south", turns: 2 },
  terminal: { x: 47, y: 9, z: 2, facing: "north", turns: 0 },
};

const levels = new Map();
for (let z = LOWEST; z <= TOP; z++) {
  levels.set(z, {
    rows: Array.from({ length: HEIGHT }, () => Array(WIDTH).fill(GROUND)),
    tagged_areas: [],
    structures: [], machines: [], items: [], painted: [], conduits: [], cycle: [],
  });
}
const at = (z) => levels.get(z);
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
const fill = (z, x0, y0, x1, y1, glyph) => {
  for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) at(z).rows[y][x] = glyph;
};
const place = (z, x, y, id, props = "", state = "") =>
  at(z).structures.push(`(${x}, ${y}, "${id}"${state ? `, "${state}"` : ""}${props ? `, { ${props} }` : ""})`);
const cable = (z, x, y, channel = "l1") => at(z).conduits.push([x, y, channel].join());
const cableRow = (z, x0, x1, y, channel) => { for (let x = x0; x <= x1; x++) cable(z, x, y, channel); };
const cableColumn = (z, x, y0, y1, channel) => { for (let y = y0; y <= y1; y++) cable(z, x, y, channel); };

// A surface pad is the plain ground of the field: people walk onto it, snow
// lies on it, and the generated block one level down carries the ship. The two
// upper decks hang in open air over a glazed foundation.
const sites = [];
const pads = new Set();
const flights = [];
const turned = (berth, z) => z === 0 && berth.apron !== undefined;
for (const berth of BERTHS) {
  const half = (berth.width - 1) / 2;
  for (const { site, y: bow, z } of DECKS) {
    const volume = [];
    const surface = z === 0;
    flights.push({
      service: berth.letter, site: `${site}_${berth.letter}`, ...(turned(berth, z) ? berth.apron : { x: berth.x, y: bow }),
      z, turns: turned(berth, z) ? 2 : 0, width: berth.width, height: berth.height,
    });
    const south = turned(berth, z);
    const gate = south ? berth.apron : { x: berth.x, y: bow };
    const x0 = gate.x - half;
    const y = south ? gate.y - berth.height + 1 : gate.y;
    const x1 = gate.x + half;
    const { height } = berth;
    if (!surface) fill(z - 1, x0, y, x1, y + height - 1, GLASS);
    for (const layer of [z, z + 1]) {
      if (!surface) fill(layer, x0, y, x1, y + height - 1, OPEN);
      for (let row = y; row < y + height; row++) {
        const cells = [];
        for (let x = x0; x <= x1; x++) {
          cells.push(`(x: ${x}, y: ${row}, z: ${layer})`);
          if (layer === 0) pads.add(`${x},${row}`);
        }
        volume.push(`${cells.join(", ")},`);
      }
    }
    const reference = (level) => `(x: ${gate.x}, y: ${gate.y}, z: ${level})`;
    sites.push([`${site}_${berth.letter}`, reference(z), volume, reference(z - 1), south ? "South" : "North"]);
    if (surface) {
      at(0).tagged_areas.push({
        key: `apron_${berth.letter}`,
        nameKey: `lunatic/tfs:area.apron_${berth.letter}.name`,
        priority: -5,
        spans: rectSpans(x0, y, x1, y + height - 1),
        tags: ["exterior"],
      });
    }
  }
}

// A lit glass hall north of the two bows, on the ground and at the top.
// The pier is two tiles wide between glass walls. It opens into the concourse,
// passes the ship and ends in a room under its bow.
function pier(gate, bow) {
  const [x0, x1, room, y1] = [gate.x - 11, gate.x + 4, gate.y + 1, gate.y + 4];
  fill(0, x0, bow, x0 + 3, room, GLASS);
  fill(0, x0, room, x1, y1, GLASS);
  fill(0, x0 + 1, bow - 1, x0 + 2, y1 - 1, FLOOR);
  fill(0, x0 + 1, room + 1, x1 - 1, y1 - 1, FLOOR);
  fill(1, x0, bow, x0 + 3, room, PLATING);
  fill(1, x0, room, x1, y1, PLATING);
  for (let y = bow - 1; y < y1; y++) breathable(0, x0 + 1, y), breathable(0, x0 + 2, y);
  for (let y = room + 1; y < y1; y++) for (let x = x0 + 3; x < x1; x++) breathable(0, x, y);
  place(0, x0 + 1, y1 - 1, "floodlight");
  place(0, x1 - 1, y1 - 1, "floodlight");
  at(0).tagged_areas.push({
    key: "south_pier",
    nameKey: "lunatic/tfs:area.south_pier.name",
    priority: 10,
    spans: [
      ...rectSpans(x0 + 1, bow - 1, x0 + 2, y1 - 1),
      ...rectSpans(x0 + 1, room + 1, x1 - 1, y1 - 1),
    ],
    tags: ["room"],
    kind: "room",
    fields: { department: "general" },
  });
}
const breathable = (z, x, y) => at(z).painted.push(`(${x}, ${y}, "hall_air")`);
function concourse(z, bow, title) {
  const top = bow - 6;
  fill(z, HALL.x0, top, HALL.x1, bow - 1, WALL);
  fill(z, HALL.x0 + 1, top + 1, HALL.x1 - 1, bow - 2, FLOOR);
  fill(z, HALL.x0 + 1, bow - 1, HALL.x1 - 1, bow - 1, GLASS);
  fill(z, HALL.x0, top + 2, HALL.x0, bow - 3, GLASS);
  fill(z, HALL.x1, top + 2, HALL.x1, bow - 3, GLASS);
  fill(z + 1, HALL.x0, top, HALL.x1, bow - 1, PLATING);
  for (let y = top + 1; y <= bow - 2; y++) for (let x = HALL.x0 + 1; x < HALL.x1; x++) breathable(z, x, y);
  // The wall lights plug into two floor outlets on a circuit of their own. A
  // power box feeds it, and draws on the generator in the east corner over a
  // second cable layer.
  for (const x of [7, 15, 23]) place(z, x, top + 1, "light", `"mount": "north"`);
  place(z, HALL.x1 - 1, top + 1, "generator");
  for (const x of [11, 19]) place(z, x, top + 1, "utility_outlet_port");
  place(z, 22, top + 1, "apc", `"mount": "north"`);
  cableRow(z, 7, 23, top + 1);
  cableRow(z, 22, HALL.x1 - 1, top + 1, "l2");
  place(z, 16, top + 1, "digital_clock", `"mount": "north"`);
  for (const berth of BERTHS) {
    const south = turned(berth, z);
    if (south) pier(berth.apron, bow);
    // `out` counts from the ship's gate into the hall, `along` to its starboard.
    const [gx, gy] = south ? [berth.apron.x, berth.apron.y] : [berth.x, bow];
    const spot = (along, out) => (south ? [gx - along, gy + out] : [gx + along, gy - out]);
    place(z, ...spot(-1, 2), "generator");
    cable(z, ...spot(-1, 2));
    cable(z, ...spot(0, 2));
    for (const along of [0, 1]) {
      const [x, y] = spot(along, 1);
      fill(z, x, y, x, y, PLATING);
      breathable(z, x, y);
    }
    place(z, ...spot(0, 1), "airlock", `"paint": "public_glass", "bolted": true`);
    place(z, ...spot(1, 1), "berth_console", "", `${z === 0 ? "apron" : "terminal"}_${berth.letter}`);
    place(z, ...spot(1, 1), "window_reinforced", `"dir": "${south ? "north" : "south"}"`);
    place(z, berth.x, top + 1, "status_display",
      `"mount": "north", "line1": "${berth.line1}", "line2": "${title[berth.letter]}"`);
  }
  for (const x of [13, 14, 17, 18]) place(z, x, bow - 3, "shuttle_seat");
  at(z).tagged_areas.push({
    key: z === 0 ? "ground_concourse" : "upper_concourse",
    nameKey: z === 0 ? "lunatic/tfs:area.ground_concourse.name" : "lunatic/tfs:area.upper_concourse.name",
    priority: 10,
    spans: rectSpans(HALL.x0 + 1, top + 1, HALL.x1 - 1, bow - 2),
    tags: ["room"],
    kind: "room",
    fields: { department: "general" },
  });
}
concourse(2, 9, { a: "TO THE SURFACE", b: "TO THE SURFACE" });
concourse(0, 30, { a: "ARRIVALS", b: "DEPARTURES" });

// Service C, by the rows of the berth tool.
const oilSites = [];
for (const stop of ["apron", "terminal"]) {
  const { x, y, z, facing, turns } = OIL[stop];
  const { site, structures } = serviceBerth(`${stop}_c`, x, y, z, facing, OIL.ship);
  flights.push({ service: "c", site: `${stop}_c`, x, y, z, turns, width: OIL.width, height: OIL.height });
  oilSites.push(...site);
  at(z).structures.push(...structures.map((row) => row.replace(/,$/, "")));
  const half = (OIL.width - 1) / 2;
  const [y0, y1] = turns === 2 ? [y - OIL.height + 1, y] : [y, y + OIL.height - 1];
  if (z === 0) {
    for (let row = y0; row <= y1; row++) for (let column = x - half; column <= x + half; column++) pads.add(`${column},${row}`);
    at(0).tagged_areas.push({
      key: "apron_c",
      nameKey: "lunatic/tfs:area.apron_c.name",
      priority: -5,
      spans: rectSpans(x - half, y0, x + half, y1),
      tags: ["exterior"],
    });
  } else {
    fill(z - 1, x - half, y0, x + half, y1, GLASS);
    for (const layer of [z, z + 1]) fill(layer, x - half, y0, x + half, y1, OPEN);
  }
}
const passage = (z, x0, y0, x1, y1) => {
  fill(z, x0, y0, x1, y1, FLOOR);
  for (let y = y0; y <= y1; y++) for (let x = x0; x <= x1; x++) breathable(z, x, y);
};
// The tank's tile and the console's, in the glass wall between hall and ship.
const oilGate = (z, y, ...columns) => {
  for (const x of columns) fill(z, x, y, x, y, PLATING), breathable(z, x, y);
};
fill(0, 35, 44, 52, 47, GLASS);
fill(1, 35, 44, 52, 47, PLATING);
passage(0, 34, 45, 51, 46);
oilGate(0, 44, 46, 47);
place(0, 51, 46, "floodlight");
fill(2, 27, 4, 42, 7, GLASS);
fill(3, 27, 4, 42, 7, PLATING);
fill(2, 43, 3, 51, 8, WALL);
fill(3, 43, 3, 51, 8, PLATING);
fill(2, 44, 8, 50, 8, GLASS);
passage(2, 26, 5, 43, 6);
passage(2, 44, 4, 50, 7);
oilGate(2, 8, 47, 48);
place(2, 34, 6, "floodlight");
place(2, 44, 4, "floodlight");
at(0).tagged_areas.push({
  key: "oil_passage_ground",
  nameKey: "lunatic/tfs:area.oil_passage_ground.name",
  priority: 10,
  spans: rectSpans(34, 45, 51, 46),
  tags: ["room"],
  kind: "room",
  fields: { department: "supply" },
});
at(2).tagged_areas.push({
  key: "oil_passage_upper",
  nameKey: "lunatic/tfs:area.oil_passage_upper.name",
  priority: 10,
  spans: [
    ...rectSpans(26, 5, 43, 6),
    ...rectSpans(44, 4, 50, 7),
  ],
  tags: ["room"],
  kind: "room",
  fields: { department: "supply" },
});

// The way outside: a two-door lock in the east wall, with the gear for the
// cold beside it.
const LOCK = { y: 27, inner: 26, outer: 29 };
fill(0, LOCK.inner, LOCK.y - 1, LOCK.outer, LOCK.y + 1, WALL);
fill(1, LOCK.inner, LOCK.y - 1, LOCK.outer, LOCK.y + 1, PLATING);
fill(0, LOCK.inner, LOCK.y, LOCK.outer, LOCK.y, FLOOR);
place(0, LOCK.inner, LOCK.y, "airlock.glass");
place(0, LOCK.outer, LOCK.y, "airlock.glass");
at(0).cycle.push(`(${LOCK.inner}, ${LOCK.y}, East)`, `(${LOCK.outer}, ${LOCK.y}, West)`);
for (let x = LOCK.inner; x <= LOCK.outer; x++) breathable(0, x, LOCK.y);
at(0).tagged_areas.push({
  key: "east_airlock",
  nameKey: "lunatic/tfs:area.east_airlock.name",
  priority: 10,
  spans: rectSpans(LOCK.inner, LOCK.y, LOCK.outer, LOCK.y),
  tags: ["room"],
  kind: "room",
  fields: { department: "general" },
});
// The generator that feeds the hall's lights feeds the lock too.
cableColumn(0, LOCK.inner - 1, 25, LOCK.y, "l2");
cableRow(0, LOCK.inner, LOCK.outer, LOCK.y, "l2");
place(0, LOCK.inner - 1, 26, "status_display", `"mount": "east", "line1": "OUTSIDE ${OUTSIDE_K} K", "line2": "SUIT, MASK, OXYGEN"`);
place(0, LOCK.inner - 1, 28, "hazard_diamond", `"mount": "east", "blend": "snowfield"`);
for (const x of [21, 22, 24]) {
  place(0, x, 25, "rack");
  for (const id of ["eva_suit", "oxygen_tank"]) at(0).items.push(`(${x}, 25, "${id}")`);
}
// A tower for the common channel on the lights' cables, and headsets beside it.
at(0).machines.push(`(13, 25, "transceiver.common")`);
place(0, 12, 25, "rack");
for (let i = 0; i < 4; i++) at(0).items.push(`(12, 25, "headset")`);
// What it takes to build onto a ship and to mend its hull (docs/SHUTTLES.md),
// each on a rack of its own: on a pile only the top can be clicked. A row without
// a count lays down a full stack, and the second is for the next builder.
for (const [x, id] of [[9, "welder"], [14, "metal"], [17, "floor_tile"], [18, "rod"], [20, "titanium"]]) {
  place(0, x, 25, "rack");
  for (let i = 0; i < 2; i++) at(0).items.push(`(${x}, 25, "${id}")`);
}
place(0, 18, 25, "status_display", `"mount": "north", "line1": "BERTH C", "line2": "OIL, END OF THE PIER"`);
place(0, 15, 27, "player_spawn", `"fallback": true`);
place(0, 15, 28, "player_spawn");
place(0, 16, 28, "player_spawn");

// Floodlights beside the pads and one beyond each stern.
for (const [x, y] of [[4, 35], [10, 44], [36, 34], [36, 42], [52, 34], [52, 42]]) place(0, x, y, "floodlight");
// Marks for a pilot over the open snow: masts, and boulders between them. The
// middle stays free, to set a ship down.
for (const [x, y] of [[4, 66], [37, 66], [51, 66], [4, 82], [37, 82], [51, 82], [20, 95]]) place(0, x, y, "floodlight");
for (const [x, y, state] of [
  [6, 72, "cluster"], [7, 73], [5, 74], [35, 73, "cluster"], [36, 75], [34, 88], [35, 89, "cluster"], [37, 90],
  [8, 90], [9, 91, "cluster"], [11, 93], [28, 94, "cluster"], [30, 95],
]) place(0, x, y, state ? `outcrop.${state}` : "outcrop");

// Snow lies on every bare ground tile of the field but the pads. A site's own cells admit
// no painted matter, so the pads collect theirs from the sky: the first
// batch falls within ten seconds of the start.
for (let y = FIELD.y0; y <= FIELD.y1; y++) {
  for (let x = FIELD.x0; x <= FIELD.x1; x++) {
    if (at(0).rows[y][x] === GROUND && !pads.has(`${x},${y}`)) at(0).painted.push(`(${x}, ${y}, "snowfield")`);
  }
}
at(0).tagged_areas.push({
  key: "snowfield",
  nameKey: "lunatic/tfs:area.snowfield.name",
  priority: -10,
  spans: maskSpans(FIELD.x0, FIELD.y0, FIELD.x1, FIELD.y1, (x, y) => at(0).rows[y][x] === GROUND),
  tags: ["exterior"],
});

const q = (s) => JSON.stringify(s);
const byBytes = (a, b) => (a < b ? -1 : a > b ? 1 : 0);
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
const taggedAreasBlock = (areas) =>
  block("tagged_areas", [...areas].sort((a, b) => byBytes(a.key, b.key)).map(formatTaggedArea), 1);
const wrap = (entries, indent, per) => {
  const lines = [];
  for (let i = 0; i < entries.length; i += per) lines.push(`${indent}${entries.slice(i, i + per).join(", ")},`);
  return lines;
};
const block = (name, entries, per) =>
  entries.length === 0 ? [] : [`            ${name}: [`, ...wrap(entries, "                ", per), "            ],"];
const conduits = (keys) => [...new Set(keys)].map((key) => {
  const [x, y, channel] = key.split(",");
  return `(x: ${x}, y: ${y}, conduit: "power", channel: "${channel}", kind: "cable", facing: 15)`;
});

const out = [
  "// Shuttle yard. Generated by tools/maps/shuttle-yard.mjs.",
  "// Play it in Free Build. You start in the ground concourse at (15, 27), facing",
  "// pads in the snow: A at (10, 30), and B at (30, 43) and C at (47, 43), whose",
  "// ships point south. The courier leaves the upper terminal for A by itself nine",
  "// seconds after the first player is in, and the tanker for C ten seconds later;",
  "// the liner waits at B. Work the consoles with an empty hand. Before using the",
  "// lock at (26, 27), keep your mask on, suit up and open a tank from the racks. The",
  "// headsets on the rack at (12, 25) speak over the transceiver beside it. The",
  "// other racks in that row hold what it takes to build onto a ship. The oil",
  "// tanker's console is at (46, 44), east of B's along the pier.",
  "(",
  `    name: "shuttle yard",`,
  `    needs: ["gravity"],`,
  "    environment: (",
  "        kind: Exact(terrestrial),",
  `        surface_temperature_k: Exact(${OUTSIDE_K}.0),`,
  "    ),",
  "    legend: {",
  ...Object.entries(legend).map(([glyph, value]) => `        '${glyph}': ${value},`),
  "    },",
  "    blends: {",
  "        // content/blends/breathable_air.luau",
  `        "hall_air": (rows: [("o2", 8.730437114532117), ("n2", 32.84307295466844)], temperature_k: 293.15, amount: per_m3),`,
  "        // What the tanker carries, by docs/SHUTTLE-ROUTES.md.",
  `        "supply": (rows: [("crude_oil", 8000.0)], temperature_k: 293.15, amount: total),`,
  `        "intake": (temperature_k: 293.15, amount: total),`,
  "        // content/blends/cryo_air.luau over 5 L of frost a tile (166.5 mol in 3 m3).",
  `        "snowfield": (rows: [("n2", ${gasDensity(NITROGEN_PA)}), ("methane:gas", ${gasDensity(METHANE_PA)}), ("hcn:gas", ${gasDensity(HCN_PA)}), ("hcn:solid", 55.5)], temperature_k: ${OUTSIDE_K}.0, amount: per_m3),`,
  "    },",
  `    levels_below_ground: ${-LOWEST},`,
  "    levels: [",
  ...[...levels.values()].flatMap((level) => [
    "        (",
    "            rows: [",
    ...level.rows.map((r) => `                ${q(r.join(""))},`),
    "            ],",
    ...taggedAreasBlock(level.tagged_areas),
    ...block("structures", level.structures, 1),
    ...block("machines", level.machines, 1),
    ...block("items", level.items, 3),
    ...block("conduits", conduits(level.conduits), 2),
    ...block("painted", level.painted, 6),
    ...block("cycle_links", level.cycle, 1),
    "        ),",
  ]),
  "    ],",
  "    regions: (",
  "        sites: {",
  ...sites.flatMap(([key, reference, volume, support, facing]) => [
    `            "${key}": (`,
    `                reference: ${reference},`,
    `                facing: ${facing},`,
    "                volume: [",
    ...volume.map((row) => `                    ${row}`),
    "                ],",
    `                supports: [${support}],`,
    "            ),",
  ]),
  ...oilSites.map((row) => `            ${row}`),
  "        },",
  "    ),",
  ")",
  "",
];

const motions = fileURLToPath(new URL("../../content/regions/motions.ron", import.meta.url));
for (const { pads: [one, other], tiles, at: tile } of crossings(flights, flightPaths(motions))) {
  throw Error(`ships of ${one} and ${other} can meet in the air over ${tiles} tiles, first at ${tile}: move or turn a pad`);
}

const target = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "maps", "shuttle_yard.ron");
writeFileSync(target, out.join("\n"));
console.log(`wrote ${target}`);
