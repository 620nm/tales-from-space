// Edit this file and run `node tools/maps/shuttle-yard.mjs` to regenerate
// maps/shuttle_yard.ron. A run overwrites any editor save of the map.
import { writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { crossings, flightPaths } from "./flight-lanes.mjs";

const WIDTH = 42;
// The liner leaves pad B southward and is 48 tiles on when its takeoff ends
// (content/regions/motions.ron). It is over the map until then, and so is all
// that its pilot sees.
const HEIGHT = 100;
const LOWEST = -1;
const TOP = 3;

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
const FIELD = { x0: 1, x1: 40, y0: 24, y1: 98 };

const levels = new Map();
for (let z = LOWEST; z <= TOP; z++) {
  levels.set(z, {
    rows: Array.from({ length: HEIGHT }, () => Array(WIDTH).fill(GROUND)),
    structures: [], machines: [], items: [], painted: [], conduits: [], cycle: [],
  });
}
const at = (z) => levels.get(z);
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
}
concourse(2, 9, { a: "TO THE SURFACE", b: "TO THE SURFACE" });
concourse(0, 30, { a: "ARRIVALS", b: "DEPARTURES" });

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
// The generator that feeds the hall's lights feeds the lock too.
cableColumn(0, LOCK.inner - 1, 25, LOCK.y, "l2");
cableRow(0, LOCK.inner, LOCK.outer, LOCK.y, "l2");
place(0, LOCK.inner - 1, 26, "status_display", `"mount": "east", "line1": "OUTSIDE 94 K", "line2": "SUIT, MASK, OXYGEN"`);
place(0, LOCK.inner - 1, 28, "hazard_diamond", `"mount": "east", "blend": "snowfield"`);
for (const x of [21, 22, 24]) {
  place(0, x, 25, "rack");
  for (const id of ["eva_suit", "oxygen_tank"]) at(0).items.push(`(${x}, 25, "${id}")`);
}
// A tower for the common channel on the lights' cables, and headsets beside it.
at(0).machines.push(`(13, 25, "transceiver.common")`);
place(0, 12, 25, "rack");
for (let i = 0; i < 4; i++) at(0).items.push(`(12, 25, "headset")`);
place(0, 15, 27, "player_spawn", `"fallback": true`);
place(0, 15, 28, "player_spawn");
place(0, 16, 28, "player_spawn");

// Floodlights beside the pads and one beyond each stern.
for (const [x, y] of [[4, 35], [10, 44], [36, 34], [36, 42]]) place(0, x, y, "floodlight");
// Marks for a pilot over the open snow: masts, and boulders between them. The
// middle stays free, to set a ship down.
for (const [x, y] of [[4, 66], [37, 66], [4, 82], [37, 82], [20, 95]]) place(0, x, y, "floodlight");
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

const q = (s) => JSON.stringify(s);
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
  "// two pads in the snow: A at (10, 30) and B, whose ship points south, at (30, 43). The courier leaves the",
  "// upper terminal for A by itself nine seconds in; the liner waits at B. Work the",
  "// consoles with an empty hand. The lock at (26, 27) leads outside: wear the EVA",
  "// suit and mask from the racks beside it and open the oxygen tank first. The",
  "// headsets on the rack at (12, 25) speak over the transceiver beside it.",
  "(",
  `    name: "shuttle yard",`,
  `    needs: ["gravity"],`,
  "    environment: (",
  "        kind: Exact(terrestrial),",
  "        surface_temperature_k: Exact(94.0),",
  "    ),",
  "    legend: {",
  ...Object.entries(legend).map(([glyph, value]) => `        '${glyph}': ${value},`),
  "    },",
  "    blends: {",
  "        // content/blends/breathable_air.luau",
  `        "hall_air": (rows: [("o2", 8.730437114532117), ("n2", 32.84307295466844)], temperature_k: 293.15, amount: per_m3),`,
  "        // content/blends/cryo_air.luau over 5 L of frost a tile (166.5 mol in 3 m3).",
  `        "snowfield": (rows: [("n2", 182.33791758582038), ("methane:gas", 9.596732504516863), ("hcn:solid", 55.5)], temperature_k: 94.0, amount: per_m3),`,
  "    },",
  `    levels_below_ground: ${-LOWEST},`,
  "    levels: [",
  ...[...levels.values()].flatMap((level) => [
    "        (",
    "            rows: [",
    ...level.rows.map((r) => `                ${q(r.join(""))},`),
    "            ],",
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
