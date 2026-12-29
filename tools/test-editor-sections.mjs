import assert from "node:assert/strict";
import { test } from "node:test";
import { servedRoster } from "./served-roster.mjs";

// The declaration is content/editor.luau; the engine serves it decoded.
const served = servedRoster();
if (served.missing) console.log(`SKIP editor sections: ${served.missing}`);
const skip = served.missing ?? false;
const manifest = served.roster?.editor;
assert(skip || manifest, "the served roster carries content/editor.luau's editor declaration");

// Canonical palette rail sections in declared order, with their locale keys,
// icon sprites, and optional relevance hints (lenses or elevation bands).
const EXPECTED_SECTIONS = [
  { key: "build", label: "lunatic/tfs:editor.section.build", icon: "wall-0", bands: ["open_air", "terrain"] },
  { key: "natural", label: "lunatic/tfs:editor.section.natural", icon: "terrain_silicate_rough_flat_1", bands: ["subterrain", "terrain"] },
  { key: "piping", label: "lunatic/tfs:editor.section.piping", icon: "vent_off", lenses: ["subfloor", "blend"] },
  { key: "power", label: "lunatic/tfs:editor.section.power", icon: "apc", lenses: ["subfloor", "device_links"] },
  { key: "machines", label: "lunatic/tfs:editor.section.machines", icon: "chem_dispenser" },
  { key: "furniture", label: "lunatic/tfs:editor.section.furniture", icon: "locker" },
  { key: "equipment", label: "lunatic/tfs:editor.section.equipment", icon: "toolbox" },
  { key: "mobs", label: "lunatic/tfs:editor.section.mobs", icon: "android" },
  { key: "markers", label: "lunatic/tfs:editor.section.markers", icon: "marker_player_spawn" },
  { key: "decor", label: "lunatic/tfs:editor.section.decor", icon: "nfpa_704_placard" },
];

const EXPECTED_HOMES = {
  compositions: "build",
  terrain: "natural",
  matter_blends: "piping",
  conduits: "power",
  decals: "decor",
  structures: "build",
  machines: "machines",
  items: "equipment",
  mobs: "mobs",
};

const EXPECTED_CONDUIT_SECTIONS = {
  power: "power",
  pipe: "piping",
};

// Station staples file under declared section keys, not their simulation
// domains: a mapper building a room navigates Build, Natural, Piping, Power,
// Machines, Furniture, Equipment, Mobs, Markers, and Decor.
const STRUCTURE_SECTIONS = {
  build: [
    "airlock",
    "airlock.engineering",
    "airlock.engineering_glass",
    "airlock.glass",
    "airlock.interior_glass",
    "airlock_wide",
    "airlock_button",
    "blast_door",
    "shutters",
    "firelock",
    "firelock.heavy",
    "firelock_edge",
  ],
  natural: ["outcrop", "outcrop.cluster"],
  piping: [
    "air_alarm",
    "air_injector",
    "air_scrubber",
    "air_sensor",
    "canister",
    "passive_vent",
    "bidirectional_vent",
    "vent",
    "pump",
    "volume_pump",
    "manual_valve",
    "digital_valve",
    "stationary_tank",
    "floor_drain",
    "scupper",
    "sump_pump",
    "liquid_pump",
    "connector_port",
  ],
  power: [
    "apc",
    "apc_no_cell",
    "apn",
    "area_box",
    "generator",
    "grav_smes",
    "smes",
    "solar",
    "utility_outlet_port",
    "steam_core",
    "access_point",
  ],
  machines: ["cadaver_chamber", "optable", "iv_drip", "conveyor_belt", "belt_lever", "belt_button"],
  furniture: [
    "table",
    "wood_table",
    "reinforced_table",
    "locker",
    "crate",
    "freezer",
    "rack",
  ],
  markers: ["player_spawn", "threat_spawn"],
  decor: ["light", "hazard_diamond", "status_display", "digital_clock"],
};

const MACHINE_SECTIONS = {
  power: ["network_router"],
  machines: ["transceiver", "chem_dispenser", "vendor"],
};

const ITEM_SECTIONS = {
  equipment: [
    "id_assistant",
    "id_captain",
    "id_engineering",
    "id_medical",
    "id_security",
    "laptop",
    "emergency_tank",
    "emergency_tank.oxygen",
    "oxygen_tank",
  ],
};

const MOB_SECTIONS = {
  mobs: ["android_shell", "devil", "arch_devil"],
};

const EXPECTED_VIEWS = [
  {
    key: "piping",
    label: "lunatic/tfs:editor.view.piping",
    lens: "subfloor",
    show: { conduits: ["pipe"] },
    dim: ["placed", "decals"],
  },
  {
    key: "power",
    label: "lunatic/tfs:editor.view.power",
    lens: "subfloor",
    show: { conduits: ["power"] },
    dim: ["placed", "decals"],
  },
  {
    key: "links",
    label: "lunatic/tfs:editor.view.links",
    lens: "device_links",
    dim: ["decals", "item"],
  },
  {
    key: "atmosphere",
    label: "lunatic/tfs:editor.view.atmosphere",
    lens: "blend",
    dim: ["placed", "decals"],
  },
];

const EXPECTED_PROGRAM_ENVS = {
  alarm: ["event", "readings", "limits"],
  controller: ["event", "devices", "directory", "mem"],
  carry: ["content", "channel", "source", "pass", "mem"],
  firelock: ["networks", "mem"],
};

test("palette_layout declares the ten canonical sections and built-in homes", { skip }, () => {
  const layout = manifest.palette_layout;
  assert(layout, "editor manifest declares palette_layout");
  assert.equal(layout.sections.length, EXPECTED_SECTIONS.length, "ten canonical palette sections");
  for (const [index, want] of EXPECTED_SECTIONS.entries()) {
    const got = layout.sections[index];
    assert.equal(got.key, want.key, `section[${index}] key`);
    assert.equal(got.label, want.label, `${want.key} locale label`);
    assert.equal(got.icon, want.icon, `${want.key} icon sprite`);
    assert(Array.isArray(got.categories) && got.categories.length > 0, `${want.key} orders categories`);
    assert.deepEqual(got.lenses, want.lenses, `${want.key} relevance lenses`);
    assert.deepEqual(got.bands, want.bands, `${want.key} relevance bands`);
  }
  assert.deepEqual(layout.homes, EXPECTED_HOMES, "built-in palette sources map to declared homes");
  assert.deepEqual(
    layout.conduit_sections,
    EXPECTED_CONDUIT_SECTIONS,
    "conduit families route to their declared sections",
  );

  const declaredKeys = new Set(EXPECTED_SECTIONS.map((s) => s.key));
  for (const proto of manifest.prototypes) {
    if (proto.section !== undefined && proto.section !== null) {
      assert(declaredKeys.has(proto.section), `${proto.kind}:${proto.id} uses declared section ${proto.section}`);
    }
  }
});

test("station staples declare their palette sections", { skip }, () => {
  const byKey = new Map(manifest.prototypes.map((p) => [`${p.kind}:${p.id}`, p]));
  for (const [kind, groups] of [
    ["structure", STRUCTURE_SECTIONS],
    ["machine", MACHINE_SECTIONS],
    ["item", ITEM_SECTIONS],
    ["mob", MOB_SECTIONS],
  ]) {
    for (const [section, ids] of Object.entries(groups)) {
      for (const id of ids) {
        const entry = byKey.get(`${kind}:${id}`);
        assert(entry, `${kind}:${id} is declared in the editor manifest`);
        assert.equal(entry.section, section, `${kind}:${id} files under ${section}`);
        assert.equal(entry.kind, kind, `${id} keeps kind ${kind}`);
      }
    }
  }
});

test("drainage fixtures file under piping / drainage", { skip }, () => {
  const byKey = new Map(manifest.prototypes.map((p) => [`${p.kind}:${p.id}`, p]));
  for (const id of ["floor_drain", "scupper", "sump_pump", "liquid_pump"]) {
    const entry = byKey.get(`structure:${id}`);
    assert.equal(entry?.section, "piping", `${id} files under piping`);
    assert.equal(entry?.category, "drainage", `${id} files under drainage`);
  }
});

test("spawn markers file under the markers section", { skip }, () => {
  const byKey = new Map(manifest.prototypes.map((p) => [`${p.kind}:${p.id}`, p]));
  for (const id of ["player_spawn", "threat_spawn"]) {
    const entry = byKey.get(`structure:${id}`);
    assert.equal(entry?.section, "markers", `${id} files under markers`);
    assert.equal(entry?.category, "spawns", `${id} files under spawns`);
  }
});

test("editor views declare piping, power, links, and atmosphere", { skip }, () => {
  assert.deepEqual(manifest.views, EXPECTED_VIEWS, "four canonical editor view presets");
});

test("editor programs declare alarm, controller, carry and firelock slots with samples and env docs", { skip }, () => {
  const slots = manifest.programs?.slots;
  assert(slots && typeof slots === "object", "editor manifest declares programs.slots");
  assert.deepEqual(Object.keys(slots).sort(), Object.keys(EXPECTED_PROGRAM_ENVS).sort());
  for (const [name, envNames] of Object.entries(EXPECTED_PROGRAM_ENVS)) {
    const slot = slots[name];
    assert(Array.isArray(slot.samples) && slot.samples.length > 0, `${name} declares trial samples`);
    for (const sample of slot.samples) {
      assert.equal(typeof sample.label, "string", `${name} sample carries a locale label`);
      assert(
        sample.label.startsWith(`lunatic/tfs:editor.program.sample.${name}.`),
        `${name} sample label ${sample.label} uses pack program sample key prefix`,
      );
      assert(
        sample.env && typeof sample.env === "object" && !Array.isArray(sample.env),
        `${name} sample env is a JSON object`,
      );
    }
    assert(Array.isArray(slot.env) && slot.env.length > 0, `${name} declares env docs`);
    assert.deepEqual(
      slot.env.map((doc) => doc.name),
      envNames,
      `${name} documents its expected environment globals`,
    );
    for (const doc of slot.env) {
      assert(
        typeof doc.doc === "string" && doc.doc.startsWith(`lunatic/tfs:editor.program.env.${name}.`),
        `${name} env doc ${doc.name} uses pack program env key prefix`,
      );
    }
  }
});

test("firelocks expose both device sockets and their stock editable program", { skip }, () => {
  const byId = new Map((served.roster.structures ?? []).map((row) => [row.id, row]));
  for (const [id, name, sprite] of [
    ["firelock", "firelock", "firelock_closed"],
    ["firelock_edge", "edge firelock", "firelock_edge_closed_s"],
  ]) {
    const row = byId.get(id);
    assert(row, `${id} is in the served structure roster`);
    assert.equal(row.name, name, `${id} keeps its authored name`);
    assert.equal(row.sprite, sprite, `${id} keeps its authored palette icon`);
    assert.deepEqual(
      row.props.filter((prop) => prop.key.startsWith("device_link_")).map((prop) => ({
        key: prop.key,
        label: prop.label,
        kind: prop.kind,
        item_options: prop.item_options,
      })),
      [
        { key: "device_link_1", label: "Side A", kind: "choice", item_options: true },
        { key: "device_link_2", label: "Side B", kind: "choice", item_options: true },
      ],
      `${id} exposes both indexed device-link choices to the map editor`,
    );
    assert.deepEqual(row.link, {
      role: "endpoint",
      class: "firelock",
      socketed: true,
      socket: "device_link",
      auto_join: "never",
      interfaces: [
        { name: "Side A", slot: "device_link_1" },
        { name: "Side B", slot: "device_link_2" },
      ],
    });
    assert.deepEqual(row.store.program_slots, ["firelock"]);
    assert.deepEqual(row.store.stock_programs, { firelock: "firelock.disl" });
    assert(row.store.seeds.some((seed) => seed.name === "firelock" && seed.ext === "disl"));
    assert.deepEqual(row.store.reads, ["disl"]);
  }
});

test("grav_smes declares all 12 multi-cell port rows in Power with resolved labels", { skip }, () => {
  const grav = manifest.prototypes.find((p) => p.kind === "structure" && p.id === "grav_smes");
  assert(grav, "grav_smes is declared in editor manifest");
  const byKey = new Map((grav.properties ?? []).map((row) => [row.key, row]));
  const enLabels = served.roster.labels?.en ?? {};
  for (const side of ["north", "east", "south", "west"]) {
    for (const channel of ["l1", "l2", "l3"]) {
      const key = `engine.cell.${side}.${channel}`;
      const row = byKey.get(key);
      assert(row, `grav_smes declares ${key}`);
      assert.equal(row.group, "lunatic/tfs:editor.group.power", `${key} sits in Power`);
      assert.equal(row.label, `lunatic/tfs:editor.prop.${side}_${channel}`, `${key} uses pack label key`);
      assert.deepEqual(row.side, { set: channel, dir: side }, `${key} declares its rotational side set`);
      assert(enLabels[row.label]?.trim(), `${row.label} resolves to non-empty English label`);
    }
  }
});

test("zero served prototypes fall back to category misc", { skip }, () => {
  for (const kind of ["items", "structures", "machines", "mobs"]) {
    const entries = served.roster[kind] ?? [];
    assert(entries.length > 0, `served roster carries ${kind}`);
    const misc = entries.filter((entry) => entry.category === "misc").map((entry) => entry.id);
    assert.deepEqual(misc, [], `${kind} has no prototypes in category "misc"`);
  }
  const android = (served.roster.mobs ?? []).find((entry) => entry.id === "android_shell");
  assert(android, "served roster mobs includes android_shell");
  assert.equal(android.sprite, "android", "android_shell serves the android sprite");
  assert.deepEqual(android.summary, ["id"], "android_shell serves its id summary key");
});

test("tiled floor and dark floor variants keep their own sprites when exposed", { skip }, () => {
  const { presets, components } = served.roster.compositions;
  assert.deepEqual(
    presets.filter((p) => p.variant_of === "floor").map((p) => p.id),
    ["dark_floor", "floor_exposed"],
    "floor folds dark_floor and floor_exposed as variants",
  );
  for (const [id, sprite] of [
    ["floor_tiles", "floor"],
    ["dark_floor", "dark_floor"],
  ]) {
    const comp = components.find((c) => c.id === id);
    assert(comp, `served compositions includes ${id}`);
    assert.equal(comp.sprite, sprite, `${id} serves sprite ${sprite}`);
    const openStates = (comp.cover ?? []).flatMap((control) =>
      (control.states ?? []).filter((state) => state.id === "open"),
    );
    assert(openStates.length > 0, `${id} declares open cover states`);
    for (const state of openStates) {
      assert(state.occupant_sprite == null, `${id} keeps its own sprite on open cover state`);
    }
  }
});
