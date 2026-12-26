// Check the compiled public handbook, independently of the editor roster.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";

const release = JSON.parse(readFileSync(process.argv[2], "utf8"));
assert.equal(release.schema, 1);
assert.equal(release.release.pack_id, "lunatic/tfs");
assert.equal(release.documents.default_locale, "en");

for (const { locale, pages, entries } of release.documents.locales) {
  const articles = new Map(pages.map((page) => [page.id, page.blocks]));
  const facts = new Map(entries.map((entry) => [entry.page, entry]));
  for (const { page } of entries) {
    assert.ok(
      articles.get(page)?.some((block) => block.type === "infobox" && block.page === page),
      `${locale}/${page}.md needs its own infobox`,
    );
  }

  const tools = articles.get("tools").find((block) => block.type === "index");
  assert.equal(tools.kind, "item");
  assert.equal(tools.tag, "engineering");
  assert.equal(tools.capability, "any");
  const matches = entries.filter((entry) =>
    entry.kind === "item" && entry.tool &&
    [...entry.groups, ...entry.tags].includes("engineering"));
  const compare = (a, b) => (a > b) - (a < b);
  const byLabel = (a, b) =>
    compare(a.label.toLowerCase(), b.label.toLowerCase()) || compare(a.page, b.page);
  assert.deepEqual(tools.pages, matches.sort(byLabel).map(({ page }) => page));
  assert.equal(facts.get("wirecutters").tool, "cutters");
  assert.ok(tools.pages.includes("wirecutters"));
  assert.ok(facts.get("pipe").groups.includes("engineering"));
  assert.ok(!tools.pages.includes("pipe"));
  assert.ok(facts.get("circular-saw").tool);
  assert.ok(!tools.pages.includes("circular-saw"));

  const water = facts.get("water").facts;
  assert.deepEqual(water.map((fact) => fact.key), ["molar_mass", "melting_point", "boiling_point"]);
  assert.equal(water[0].unit, "g/mol");
  // The release rehearsal checks the initial balance separately. Keep this
  // gate useful for later releases whose numeric values change.
  assert.ok(water[0].value > 0);
  assert.ok(water[1].value < water[2].value);
  for (const point of water.slice(1)) {
    assert.equal(point.unit, "K");
    assert.equal(point.pressure_pa, 101325);
  }
  const fuel = facts.get("welder").fuel;
  assert.equal(facts.get(fuel).kind, "substance");
  const backlinks = articles.get(fuel).find((block) => block.type === "used_by"
    && block.page === fuel && block.relation === "fuel");
  assert.ok(backlinks?.pages.includes("welder"),
    `${locale}/${fuel}.md needs a backlink to the welding tool`);
  const users = entries.filter((entry) => entry.fuel === fuel).sort(byLabel);
  assert.deepEqual(backlinks.pages, users.map(({ page }) => page));
}
