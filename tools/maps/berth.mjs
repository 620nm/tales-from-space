// Prints the rows of one shuttle berth, to paste into a map file
// (docs/SHUTTLE-ROUTES.md):
//   node tools/maps/berth.mjs apron_b 12 24 0 north liner
// The numbers are the tile of the ship's gate, the word after them is where its
// bow points, and the last is the ship whose size the berth gets. The liner's
// leaves room to build onto a smaller one.
import { pathToFileURL } from "node:url";

const SHIPS = { liner: [9, 13], courier: [7, 11], tanker: [7, 11] };
const FACINGS = ["north", "east", "south", "west"];

/** The site of a berth, and what stands at its gate, as rows of the level the gate is on. */
export function berth(name, x, y, z, facing, ship) {
  const turns = FACINGS.indexOf(facing);
  const [, stop, letter] = /^(apron|terminal)_([abc])$/.exec(name) ?? [];
  const size = SHIPS[ship];
  if (!stop) throw Error(`${name}: a berth is apron_ or terminal_ and one of a, b, c`);
  if (![x, y, z].every(Number.isInteger)) throw Error("the gate is three whole numbers: x y z");
  if (turns < 0) throw Error(`${facing}: a bow points ${FACINGS.join(", ")}`);
  if (!size || ship === (letter === "c" ? "courier" : "tanker")) throw Error(`${ship}: a berth is as large as the liner, or as c's tanker or a's and b's courier`);
  // A tile by its place beside and behind the gate, for a ship that points north.
  const at = (across, along) => {
    let [dx, dy] = [across, along];
    for (let turn = 0; turn < turns; turn++) [dx, dy] = [-dy, dx];
    return [x + dx, y + dy];
  };
  const cell = ([column, row], level) => `(x: ${column}, y: ${row}, z: ${level})`;
  const [width, length] = size;
  const half = (width - 1) / 2;
  const volume = [];
  for (const level of [z, z + 1]) {
    for (let along = 0; along < length; along++) {
      const row = [];
      for (let across = -half; across <= half; across++) row.push(cell(at(across, along), level));
      volume.push(`        ${row.join(", ")},`);
    }
  }
  const place = (across, along, rest) => `(${at(across, along).join(", ")}, ${rest}),`;
  // A console or a tank stops no air, so a pane on the ship's side of its tile does.
  const pane = (across) => place(across, -1, `"window_reinforced", { "dir": "${FACINGS[(turns + 2) % 4]}" }`);
  const gate = letter === "c"
    ? [place(0, -1, `"stationary_tank", { "blend": "${stop === "apron" ? "supply" : "intake"}", "unlimited": true }`), pane(0)]
    : [place(0, -1, `"airlock", { "paint": "public_glass", "bolted": true }`), place(-1, -2, `"generator"`)];
  const cable = ([column, row]) => `(x: ${column}, y: ${row}, conduit: "power", channel: "l1", kind: "cable", facing: 15),`;
  return {
    site: [
      `"${name}": (`,
      `    reference: ${cell([x, y], z)},`,
      `    facing: ${facing[0].toUpperCase()}${facing.slice(1)},`,
      "    volume: [", ...volume, "    ],",
      `    supports: [${cell([x, y], z - 1)}],`,
      "),",
    ],
    structures: [...gate, place(1, -1, `"berth_console", "${name}"`), pane(1)],
    conduits: letter === "c" ? [] : [cable(at(-1, -2)), cable(at(0, -2))],
  };
}

if (import.meta.url === pathToFileURL(process.argv[1] ?? "").href) {
  const [name, x, y, z, facing, ship] = process.argv.slice(2);
  try {
    const { site, structures, conduits } = berth(name, Number(x), Number(y), Number(z), facing, ship);
    console.log(["// regions: ( sites: {", ...site, "", `// structures: [  on level ${z}`, ...structures].join("\n"));
    if (conduits.length > 0) console.log(["", `// conduits: [  on level ${z}`, ...conduits].join("\n"));
  } catch (error) {
    console.error(`berth: ${error.message}`);
    process.exit(1);
  }
}
