// Two lit work areas separated by more than the maximum local sound range.
// The wall stops the shell one tile south of the second wrench.
import { writeFile } from "node:fs/promises";
import { join, relative } from "node:path";

import { PACK } from "./harness.mjs";

export const farStop = 39;

function wiring(x) {
  return [0, 1, 1, 2, 3, 4].map((dx, i) =>
    `(x: ${x + dx}, y: 3, conduit: "power", channel: "l${i < 2 ? 1 : 2}", kind: "cable", facing: 15),`
  ).join("\n            ");
}

export async function writePerspectiveMap(dir, root = PACK) {
  const path = join(dir, "perspectives.ron");
  const width = farStop + 6;
  const wall = "#".repeat(width);
  const floor = "#" + ".".repeat(width - 2) + "#";
  const stop = floor.slice(0, farStop + 1) + "#" + floor.slice(farStop + 2);
  await writeFile(path, `(
    name: "Android control",
    needs: ["gravity"],
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(
        rows: ${JSON.stringify([wall, floor, stop, floor, floor, wall])},
        structures: [
            (4, 3, "player_spawn", { "fallback": true }),
            (4, 3, "utility_outlet_port"),
            ${[4, farStop - 1].map(x => `
            (${x + 1}, 3, "apn", { "l1_reserve": true, "l2": "input" }),
            (${x}, 4, "light"),
            (${x + 4}, 3, "generator"),`).join("")}
        ],
        conduits: [
            ${wiring(4)}
            ${wiring(farStop - 1)}
        ],
        mobs: [(4, 2, "android_shell")],
        items: [(3, 3, "laptop"), (5, 2, "wrench"), (${farStop}, 1, "wrench")],
    )],
    roof: ${JSON.stringify(Array(6).fill(".".repeat(width)))},
)`);
  return relative(root, path);
}
