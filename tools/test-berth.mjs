// The rows the berth tool prints are the ones the shipped yard flies by.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { berth } from "./maps/berth.mjs";

const flat = (text) => text.replace(/\s+/g, "");
const yard = flat(readFileSync(new URL("../maps/shuttle_yard.ron", import.meta.url), "utf8"));

for (const [name, x, y, z, facing, ship] of [
  ["terminal_a", 10, 9, 2, "north", "courier"],
  ["apron_b", 30, 43, 0, "south", "liner"],
]) {
  test(`${name} comes out as it stands in the yard`, () => {
    const { site, structures, conduits } = berth(name, x, y, z, facing, ship);
    for (const row of [...structures, ...conduits]) assert.ok(yard.includes(flat(row)), row);
    const text = flat(site.join(""));
    const start = yard.indexOf(text.slice(0, text.indexOf("volume")));
    assert.ok(start >= 0, "the gate and the way the bow points");
    const cells = (rows) => rows.slice(rows.indexOf("volume"), rows.indexOf("supports")).match(/\([^)]*\)/g).sort();
    assert.deepEqual(cells(text), cells(yard.slice(start)));
    assert.ok(yard.includes(text.slice(text.indexOf("supports"))), "the support");
  });
}

test("a bow that points east has its door east and its console south of that", () => {
  const { site, structures } = berth("terminal_a", 13, 12, 2, "east", "courier");
  assert.match(structures[0], /^\(14, 12, "airlock"/);
  assert.match(structures.at(-2), /^\(14, 13, "berth_console"/);
  assert.equal(structures.at(-1), '(14, 13, "window_reinforced", { "dir": "west" }),', "the pane is between the hall and the ship");
  const columns = [...site.join("").matchAll(/\(x: (\d+), y: (\d+), z: [23]\)/g)].map(([, x]) => Number(x));
  assert.deepEqual([Math.min(...columns), Math.max(...columns)], [3, 13], "the hull lies west of its gate");
});
