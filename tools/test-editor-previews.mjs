import assert from "node:assert/strict";
import { test } from "node:test";
import { servedRoster } from "./served-roster.mjs";

// The declaration is content/editor.luau; the engine serves it decoded.
const served = servedRoster();
const skip = served.missing ?? false;
const manifest = served.roster?.editor;
assert(skip || manifest, "the served roster carries content/editor.luau's editor declaration");
const defaults = {
  airlock: { paint: "public" },
  "airlock.engineering": { paint: "engineering" },
  "airlock.engineering_glass": { paint: "engineering_glass" },
  "airlock.interior_glass": { paint: "interior_glass" },
};
const art = {
  public: ["door", "door_bolt_lights"],
  public_glass: ["door_glass", "door_bolt_lights"],
  engineering: ["door_eng", "door_bolt_lights"],
  engineering_glass: ["door_eng_glass", "door_bolt_lights"],
  interior: ["door_int", "door_int_bolt_lights"],
  interior_glass: ["door_int_glass", "door_int_bolt_lights"],
};
function preview(schema, values) {
  return schema.previews.find((rule) => Object.entries(rule.when ?? {}).every(([key, value]) => values[key] === value))?.layers;
}
// With no roster one skipped test records why, instead of zero tests.
if (skip) test("editor previews", { skip }, () => {});
test("the editor declaration serves its revision and no level bands", { skip }, () => {
  assert.equal(manifest.revision, "14", "the served declaration revision");
  assert.equal(manifest.levels, undefined, "a new level is blank; the environment's ground fills it");
});
if (manifest) {
  test("filter and mixer serve reciprocal mirrors and marked toggle defaults", () => {
    for (const id of ["filter", "mixer"]) {
      const mirror = `${id}.flipped`;
      for (const [prototype, twin, value] of [[id, mirror, false], [mirror, id, true]]) {
        const rosterEntry = served.roster.structures.find((entry) => entry.id === prototype);
        const declaration = manifest.prototypes.find((entry) => entry.kind === "structure" && entry.id === prototype);
        assert.equal(rosterEntry?.mirror, twin);
        assert.equal(declaration?.mirror, twin);
        const row = declaration?.properties?.find((row) => row.mirror_toggle);
        assert.equal(row?.key, "flipped");
        assert.equal(row?.default, value);
      }
    }
  });

  test("the editor previews every airlock livery, position and bolt setting", () => {
    for (const [id, props] of Object.entries(defaults)) {
      const schema = manifest.prototypes.find((p) => p.kind === "structure" && p.id === id);
      assert(schema, `${id} has a preview`);
      const base = art[props.paint][0];
      assert.deepEqual(preview(schema, { open: false, bolted: false, ...props }), [base], `${id} defaults`);
      for (const [paint, [leaf, light]] of Object.entries(art)) {
        for (const open of [false, true]) for (const bolted of [false, true]) {
          const expected = [leaf + (open ? "_open" : "")];
          if (bolted && !open) expected.push(light);
          assert.deepEqual(preview(schema, { ...props, paint, open, bolted }), expected,
            JSON.stringify({ id, paint, open, bolted }));
        }
      }
    }
  });
}
