// Check the compiled public handbook and its explicit pack allowlist.
import assert from "node:assert/strict";
import { existsSync, readFileSync } from "node:fs";

const release = JSON.parse(readFileSync(process.argv[2], "utf8"));
const manifest = JSON.parse(readFileSync(new URL("../wiki/public.json", import.meta.url), "utf8"));
const sharedFields = [
  "label", "molar_mass", "melting_point", "boiling_point",
  "sublimation_point", "critical_temperature", "solid_density",
  "liquid_density", "solid_heat_capacity", "liquid_heat_capacity",
  "gas_heat_capacity", "heat_of_fusion", "heat_of_vaporization",
  "viscosity", "surface_tension", "contact_angle", "decay_heat",
];
const swatchesSelected = manifest.field_sets.some(({ fields }) => fields.includes("swatch"));
if (swatchesSelected) sharedFields.push("swatch");
assert.equal(release.schema, swatchesSelected ? 3 : 2);
assert.equal(release.release.pack_id, "lunatic/tfs");
assert.equal(release.documents.default_locale, "en");
assert.deepEqual(release.documents.locales.map(({ locale }) => locale), manifest.locales);

const substanceIds = [
  "acetone", "aiuri", "aluminium", "ammonia", "ash", "basalt", "blood",
  "bromine", "carbon", "chlorine", "co2", "copper", "crude_oil",
  "diethylamine", "epinephrine", "ethane", "ethanol", "fluorine", "grass",
  "hcn", "hydrogen", "iodine", "iron", "iron_oxide", "libital", "lithium",
  "lube", "lye", "mercury", "methane", "moss", "multiver", "n2", "n2o",
  "naphtha", "o2", "phenol", "phosphorus", "plasma", "polymer_catalyst",
  "polymer_resin", "potassium", "radium", "salglu", "salt", "saltpeter",
  "sand", "silica", "silicon", "sodium", "soil", "space_cleaner", "sugar",
  "sulfur", "sulfuric_acid", "synthesis_catalyst", "thermite", "tholin",
  "tholin_slurry", "toner", "toxin", "tritium", "uf6", "water", "wax",
];
const autoignitionRules = new Map([
  ["ethane", "ethane_autoignition"],
  ["ethanol", "ethanol_autoignition"],
  ["hcn", "hcn_autoignition"],
  ["hydrogen", "hydrogen_autoignition"],
  ["methane", "methane_autoignition"],
]);
assert.equal(new Set(substanceIds).size, 65);
assert.deepEqual(manifest.field_sets, [{ id: "substance-physics", fields: sharedFields }]);

const representativeSwatches = new Map([
  ["water", { source: "substance", hex: "#AAAAAA" }],
  ["salt", { source: "substance", hex: "#FFFFFF" }],
  ["tholin_slurry", { source: "substance", hex: "#1E1518" }],
  ["plasma", { source: "gas", hex: "#BF59F2" }],
  ["tritium", { source: "untinted" }],
]);
const expectedSwatchCounts = new Map([["substance", 63], ["gas", 1], ["untinted", 1]]);

const manifestSubstances = manifest.entries.filter((entry) => entry.kind === "substance");
assert.deepEqual(manifestSubstances.map(({ id }) => id), substanceIds);
for (const row of manifestSubstances) {
  assert.equal(row.page, row.id);
  assert.equal(row.field_set, "substance-physics");
  assert.deepEqual(row.fields, autoignitionRules.has(row.id) ? ["autoignition_temperature"] : []);
  assert.deepEqual(row.tags, []);
  assert.deepEqual(row.groups, []);

  const expectedKeys = ["kind", "id", "page", "field_set", "fields", "tags", "groups"];
  if (autoignitionRules.has(row.id)) {
    expectedKeys.push("autoignition_rule");
    assert.equal(row.autoignition_rule, autoignitionRules.get(row.id));
  } else {
    assert.ok(!Object.hasOwn(row, "autoignition_rule"), `${row.id} has no self-lit rule`);
  }
  if (row.id === "water" || row.id === "naphtha") {
    assert.ok(!Object.hasOwn(row, "generate"));
    assert.ok(existsSync(new URL(`../wiki/en/${row.id}.md`, import.meta.url)));
  } else {
    expectedKeys.push("generate");
    assert.equal(row.generate, "always");
    assert.ok(!existsSync(new URL(`../wiki/en/${row.id}.md`, import.meta.url)));
  }
  assert.deepEqual(Object.keys(row).sort(), expectedKeys.sort());
}

const factSpecs = new Map([
  ["molar_mass", { unit: "g/mol", precision: 3, positive: true }],
  ["melting_point", { unit: "K", precision: 2, pressure: true, positive: true }],
  ["boiling_point", { unit: "K", precision: 2, pressure: true, positive: true }],
  ["sublimation_point", { unit: "K", precision: 2, pressure: true, positive: true }],
  ["critical_temperature", { unit: "K", precision: 2, positive: true }],
  ["autoignition_temperature", { unit: "K", precision: 2, positive: true }],
  ["solid_density", { unit: "g/mL", precision: 3, positive: true }],
  ["liquid_density", { unit: "g/mL", precision: 3, positive: true }],
  ["solid_heat_capacity", { unit: "J/(mol·K)", precision: 2, positive: true }],
  ["liquid_heat_capacity", { unit: "J/(mol·K)", precision: 2, positive: true }],
  ["gas_heat_capacity", { unit: "J/(mol·K)", precision: 2, positive: true }],
  ["heat_of_fusion", { unit: "J/mol", precision: 2, nonnegative: true }],
  ["heat_of_vaporization", { unit: "J/mol", precision: 2, nonnegative: true }],
  ["viscosity", { unit: "mPa·s", precision: 3, positive: true }],
  ["surface_tension", { unit: "mN/m", precision: 2, nonnegative: true }],
  ["contact_angle", { unit: "°", precision: 2, angle: true }],
  ["decay_heat", { unit: "W/mol", precision: 3, nonnegative: true }],
]);
const forbiddenOutputKeys = /^(source|sources|source_path|source_file|rule|rules|rule_id|autoignition_rule|reaction|reactions)$/i;
function rejectSourceAndRuleFields(value, where = "documents") {
  if (Array.isArray(value)) {
    value.forEach((item, index) => rejectSourceAndRuleFields(item, `${where}[${index}]`));
  } else if (value && typeof value === "object") {
    for (const [key, item] of Object.entries(value)) {
      const selectedSwatchSource = key === "source" && where.endsWith(".swatch");
      assert.ok(selectedSwatchSource || !forbiddenOutputKeys.test(key), `${where} exposes ${key}`);
      rejectSourceAndRuleFields(item, `${where}.${key}`);
    }
  }
}
rejectSourceAndRuleFields(release, "release");

for (const { locale, pages, entries } of release.documents.locales) {
  const pageIds = pages.map(({ id }) => id);
  assert.equal(new Set(pageIds).size, pageIds.length, `${locale} has duplicate pages`);
  const articles = new Map(pages.map((page) => [page.id, page]));
  const facts = new Map(entries.map((entry) => [entry.page, entry]));
  const substances = entries.filter((entry) => entry.kind === "substance");
  assert.deepEqual(substances.map(({ id }) => id).sort(), substanceIds);
  const swatchCounts = new Map([["substance", 0], ["gas", 0], ["untinted", 0]]);

  for (const entry of entries) {
    const page = articles.get(entry.page);
    assert.ok(page, `${locale}/${entry.page}.md is missing`);
    assert.ok(
      page.blocks.some((block) => block.type === "infobox" && block.page === entry.page),
      `${locale}/${entry.page}.md needs its own infobox`,
    );
  }

  for (const entry of substances) {
    assert.ok(entry.label.trim().length > 0, `${entry.id} needs a public label`);
    assert.deepEqual(entry.tags, []);
    assert.deepEqual(entry.groups, []);
    assert.ok(!Object.hasOwn(entry, "generated"));
    assert.ok(!Object.hasOwn(entry, "field_set"));
    assert.ok(!Object.hasOwn(entry, "autoignition_rule"));

    const selected = new Set(sharedFields.slice(1).filter((field) => field !== "swatch"));
    if (autoignitionRules.has(entry.id)) selected.add("autoignition_temperature");
    const values = new Map();
    for (const fact of entry.facts) {
      assert.ok(selected.has(fact.key), `${entry.id} exposes unselected ${fact.key}`);
      assert.ok(!values.has(fact.key), `${entry.id} repeats ${fact.key}`);
      const spec = factSpecs.get(fact.key);
      assert.ok(spec, `${entry.id} exposes unknown ${fact.key}`);
      assert.equal(typeof fact.value, "number", `${entry.id}.${fact.key} is not numeric`);
      assert.ok(Number.isFinite(fact.value), `${entry.id}.${fact.key} is not finite`);
      assert.equal(fact.unit, spec.unit, `${entry.id}.${fact.key} has the wrong unit`);
      assert.equal(fact.precision, spec.precision, `${entry.id}.${fact.key} has the wrong precision`);
      if (spec.pressure) {
        assert.equal(fact.pressure_pa, 101325, `${entry.id}.${fact.key} needs its reference pressure`);
      } else {
        assert.ok(fact.pressure_pa == null, `${entry.id}.${fact.key} has an unrelated pressure`);
      }
      if (spec.positive) assert.ok(fact.value > 0, `${entry.id}.${fact.key} must be positive`);
      if (spec.nonnegative) assert.ok(fact.value >= 0, `${entry.id}.${fact.key} must be nonnegative`);
      if (spec.angle) assert.ok(fact.value >= 0 && fact.value <= 180, `${entry.id}.${fact.key} is outside its range`);
      values.set(fact.key, fact);
    }

    const melting = values.get("melting_point");
    const boiling = values.get("boiling_point");
    if (melting && boiling) {
      assert.ok(melting.value <= boiling.value, `${entry.id} melts above its boiling point`);
    }
    if (values.has("sublimation_point")) {
      assert.ok(!melting && !boiling, `${entry.id} has conflicting transitions at one atmosphere`);
    }
    const autoignition = values.has("autoignition_temperature");
    assert.equal(autoignition, autoignitionRules.has(entry.id), `${entry.id} autoignition selection is incorrect`);
    if (swatchesSelected) {
      assert.ok(entry.swatch && typeof entry.swatch === "object", `${entry.id} has no swatch`);
      const expectedSource = entry.id === "plasma" ? "gas" : entry.id === "tritium" ? "untinted" : "substance";
      assert.equal(entry.swatch.source, expectedSource, `${entry.id} has the wrong swatch source`);
      const expectedShape = expectedSource === "untinted" ? ["source"] : ["hex", "source"];
      assert.deepEqual(Object.keys(entry.swatch).sort(), expectedShape,
        `${entry.id} has an invalid swatch shape`);
      if (expectedSource !== "untinted") {
        assert.match(entry.swatch.hex, /^#[0-9A-F]{6}$/, `${entry.id} has an invalid swatch hex`);
      }
      if (representativeSwatches.has(entry.id)) {
        assert.deepEqual(entry.swatch, representativeSwatches.get(entry.id),
          `${entry.id} has the wrong representative swatch`);
      }
      swatchCounts.set(expectedSource, swatchCounts.get(expectedSource) + 1);
    } else {
      assert.ok(!Object.hasOwn(entry, "swatch"), `${entry.id} has an unselected swatch`);
    }
  }
  if (swatchesSelected) {
    assert.deepEqual(swatchCounts, expectedSwatchCounts, `${locale} has the wrong swatch counts`);
  }

  for (const entry of entries.filter((row) => row.kind === "item")) {
    assert.ok(!Object.hasOwn(entry, "swatch"), `${entry.id} item has a substance swatch`);
  }

  const generatedIds = substanceIds.filter((id) => id !== "naphtha" && id !== "water");
  for (const id of generatedIds) {
    const page = articles.get(id);
    assert.ok(page, `${locale}/${id} generated page is missing`);
    assert.equal(page.summary, id);
    assert.deepEqual(page.blocks, [{ type: "infobox", page: id }],
      `${locale}/${id} must contain only its infobox`);
  }

  const water = new Map(facts.get("water").facts.map((fact) => [fact.key, fact]));
  assert.ok(water.has("molar_mass"));
  assert.ok(water.has("melting_point"));
  assert.ok(water.has("boiling_point"));
  assert.equal(water.get("molar_mass").unit, "g/mol");
  assert.equal(water.get("melting_point").pressure_pa, 101325);
  assert.equal(water.get("boiling_point").pressure_pa, 101325);
  const naphtha = new Map(facts.get("naphtha").facts.map((fact) => [fact.key, fact]));
  assert.ok(naphtha.has("molar_mass"));
  assert.equal(naphtha.get("molar_mass").unit, "g/mol");

  const tools = articles.get("tools").blocks.find((block) => block.type === "index");
  assert.equal(tools.kind, "item");
  assert.equal(tools.tag, "engineering");
  assert.equal(tools.capability, "any");
  const compare = (a, b) => (a > b) - (a < b);
  const byLabel = (a, b) =>
    compare(a.label.toLowerCase(), b.label.toLowerCase()) || compare(a.page, b.page);
  const matches = entries.filter((entry) =>
    entry.kind === "item" && entry.tool &&
    [...entry.groups, ...entry.tags].includes("engineering"));
  assert.deepEqual(tools.pages, matches.sort(byLabel).map(({ page }) => page));
  assert.equal(facts.get("wirecutters").tool, "cutters");
  assert.ok(tools.pages.includes("wirecutters"));
  assert.ok(facts.get("pipe").groups.includes("engineering"));
  assert.ok(!tools.pages.includes("pipe"));
  assert.ok(facts.get("circular-saw").tool);
  assert.ok(!tools.pages.includes("circular-saw"));

  const fuel = facts.get("welder").fuel;
  assert.equal(facts.get(fuel).kind, "substance");
  const backlinks = articles.get(fuel).blocks.find((block) =>
    block.type === "used_by" && block.page === fuel && block.relation === "fuel");
  assert.ok(backlinks?.pages.includes("welder"),
    `${locale}/${fuel}.md needs a backlink to the welding tool`);
  const users = entries.filter((entry) => entry.fuel === fuel).sort(byLabel);
  assert.deepEqual(backlinks.pages, users.map(({ page }) => page));
}
