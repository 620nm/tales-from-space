// The lane check of the shuttle yard's map tool sees a crossing.
import assert from "node:assert/strict";
import { fileURLToPath } from "node:url";
import { test } from "node:test";
import { crossings, flightPaths } from "./maps/flight-lanes.mjs";

const paths = flightPaths(fileURLToPath(new URL("../content/regions/motions.ron", import.meta.url)));
const courier = { service: "a", site: "apron_a", x: 10, y: 30, z: 0, turns: 0, width: 7, height: 11 };
const liner = (x, y, turns) => ({ service: "b", site: "apron_b", x, y, z: 0, turns, width: 9, height: 13 });

test("ships that fly side by side never meet", () => {
  assert.deepEqual(crossings([courier, liner(20, 30, 0)], paths), []);
  assert.deepEqual(crossings([courier, liner(30, 43, 2)], paths), []);
});

test("a ship that leaves or comes in over the other pad is found", () => {
  for (const turns of [1, 3]) {
    const [crossing] = crossings([courier, liner(turns === 1 ? 35 : 23, 35, turns)], paths);
    assert.deepEqual(crossing?.pads, ["apron_a", "apron_b"], `${turns} quarters`);
  }
});

test("one service's own two berths may share a lane", () => {
  assert.deepEqual(crossings([courier, { ...courier, site: "terminal_a", y: 9, z: 2 }], paths), []);
});
