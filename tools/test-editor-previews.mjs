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
  security: ["door_security", "door_bolt_lights"],
  security_glass: ["door_security_glass", "door_bolt_lights"],
  titanium_glass: ["door_titanium_glass", "door_titanium_bolt_lights"],
  external_glass: ["door_external_glass", "door_external_bolt_lights"],
  freezer: ["door_freezer", "door_bolt_lights"],
  vault: ["door_vault", "door_vault_bolt_lights"],
};
function preview(schema, values) {
  return schema.previews.find((rule) => Object.entries(rule.when ?? {}).every(([key, value]) => values[key] === value))?.layers;
}
// With no roster one skipped test records why, instead of zero tests.
if (skip) test("editor previews", { skip }, () => {});
test("the editor declaration serves its revision and no level bands", { skip }, () => {
  assert.equal(manifest.revision, "20", "the served declaration revision");
  assert.equal(manifest.levels, undefined, "a new level is blank; the environment's ground fills it");
});
if (manifest) {
  test("each deck fitting serves one brush for every pipe and power layer", () => {
    const layout = manifest.palette_layout;
    const categories = layout.sections.flatMap((section) => section.categories ?? []);
    const [shared] = layout.shared_categories;
    const gathered = shared.from.map((place) => `${place.section}:${place.category}`);
    const networks = served.roster.compositions.conduits.filter((row) => ["pipe", "power"].includes(row.id));
    assert.equal(networks.length, 2);
    for (const network of networks) {
      const vertical = network.kinds.filter((kind) => kind.cross_level_adapter);
      assert.deepEqual(vertical.map((kind) => kind.id).sort(), ["hatch", "spine"]);
      for (const kind of vertical) {
        assert.deepEqual(kind.allowed_channels, network.channels);
        assert.equal(kind.endpoint.group, "deck");
        assert.equal(kind.endpoint.side, kind.id === "spine" ? "above" : "below");
        assert.ok(!categories.includes(`${network.id}/${kind.id}`), "no category of its own");
        if (network.id === "pipe") {
          assert.ok(gathered.includes(`piping:pipe/${kind.id}`));
          assert.equal(kind.endpoint.housing.preview, `deck_${kind.id}`);
          assert.equal(kind.endpoint.housing.material_component, "station_base");
        } else {
          assert.equal(kind.endpoint.housing, undefined);
        }
      }
    }
    assert.deepEqual(shared.shown_in.map((place) => `${place.section}:${place.category}`), [
      "piping:pipe/multi_level",
      "power:power/multi_level",
    ]);
    for (const { section, category } of shared.shown_in) {
      const owner = layout.sections.find((row) => row.key === section);
      assert.ok(owner.categories.includes(category), `${section} orders ${category}`);
    }
  });

  test("wall box part choices cover all four fitted configurations", () => {
    const family = manifest.part_families.find((row) => row.members.includes("apc"));
    const slots = Object.keys(family.slots).sort();
    assert.deepEqual(slots, ["device_link_1", "power_cell_1"]);
    assert.deepEqual(family.aliases, { lock_access: "access" });
    const fitted = Object.fromEntries(family.members.map((id) => {
      const entry = served.roster.structures.find((row) => row.id === id);
      return [id, slots.filter((key) => entry.props.some((row) => row.key === key && row.item_options))];
    }));
    assert.deepEqual(fitted, {
      apc_no_cell: [], apc: ["power_cell_1"], access_point: ["device_link_1"], apn: slots,
    });
    const names = family.members.map((id) => served.roster.structures.find((row) => row.id === id).name);
    assert.equal(new Set(names).size, 4, "the palette distinguishes the two APC configurations");
  });

  test("pipe presets serve reciprocal mirrors, ordered ports and real defaults", () => {
    const pairs = [
      { id: "filter", mirror: "filter.flipped", defaults: { on: false, filter: "" } },
      { id: "filter.co2", mirror: "filter.co2_flipped", defaults: { on: true, filter: "co2" } },
      { id: "filter.n2", mirror: "filter.n2_flipped", defaults: { on: true, filter: "n2" } },
      { id: "mixer", mirror: "mixer.flipped", defaults: { on: false, ratio: 0.5, target_kpa: 101.325 } },
      { id: "mixer.airmix", mirror: "mixer.airmix_flipped", defaults: { on: true, ratio: 0.79, target_kpa: 4500 } },
    ];
    for (const { id, mirror, defaults } of pairs) {
      for (const [prototype, twin, ports] of [[id, mirror, [1, 2, 8]], [mirror, id, [2, 1, 8]]]) {
        const rosterEntry = served.roster.structures.find((entry) => entry.id === prototype);
        const declaration = manifest.prototypes.find(
          (entry) => entry.kind === "structure" && entry.id === prototype,
        );
        assert.equal(rosterEntry?.hand_key, "flipped", prototype);
        assert.equal(rosterEntry?.mirror, twin);
        assert.equal(declaration?.mirror, twin);
        assert.deepEqual(
          rosterEntry?.conduit_ports?.map((port) => port.facing),
          ports,
          `${prototype} port order`,
        );
        for (const rows of [rosterEntry.props, declaration.properties]) {
          assert(!rows?.some((row) => row.key === "flipped" || "mirror_toggle" in row), prototype);
        }
        for (const [key, value] of Object.entries(defaults)) {
          const rosterRow = rosterEntry.props.find((row) => row.key === key);
          assert(rosterRow, `${prototype} serves ${key}`);
          assert.equal(rosterRow.default, value, `${prototype} ${key} preset`);
          const declarationRow = declaration.properties?.find((row) => row.key === key);
          if (key !== "target_kpa") assert(declarationRow, `${prototype} editor serves ${key}`);
          if (declarationRow) assert.equal(declarationRow.default, value, `${prototype} editor ${key} preset`);
        }
        assert(!declaration.summary?.includes("flipped"), prototype);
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
