# Run the flying and beam crossing proofs in a copied pack. Players never
# obtain the hover harness or laser emitter: both items, the `fly` and `beam`
# crossing rows and their strings exist only in this copy. Source names omit
# `_test.luau`; only the overlay copies are ordinary specs.
crossing_items_fixture_check() {
  (
    set -eu

    fixture=$PACK/tests/fixtures/crossing-items
    mkdir -p "$PACK/target"
    scratch=$(mktemp -d "$PACK/target/crossing-items-fixture.XXXXXXXX")
    trap 'rm -rf "$scratch"' EXIT
    overlay=$scratch/pack
    mkdir -p "$overlay/tests/levels" "$overlay/tests/weapons"

    for tree in content assets maps locale reference ui; do
      cp -a "$PACK/$tree" "$overlay/$tree"
    done
    cp -a "$PACK/mod.toml" "$PACK/modlist.toml" "$PACK/.luaurc" "$overlay/"
    cp -a "$PACK/tests/.luaurc" "$PACK/tests/helpers" "$overlay/tests/"
    cp -a "$PACK/tests/maps" "$overlay/tests/maps"
    mkdir -p "$overlay/content/items/crossing_fixture"
    cp "$fixture/hover_harness.luau.in" "$overlay/content/items/crossing_fixture/hover_harness.luau"
    cp "$fixture/laser_emitter.luau.in" "$overlay/content/items/crossing_fixture/laser_emitter.luau"
    cp "$fixture/flight_crossing.luau" "$overlay/tests/levels/crossing_fixture_flight_test.luau"
    cp "$fixture/beam.luau" "$overlay/tests/weapons/crossing_fixture_beam_test.luau"

    node - "$overlay" "$fixture/en.json" <<'EOF'
const fs = require("node:fs");
const [overlay, strings] = process.argv.slice(2);
const compositions = `${overlay}/content/compositions.luau`;
const walk = '        { id = "walk", engine = "movement", passes = {} },\n';
const source = fs.readFileSync(compositions, "utf8");
if (source.split(walk).length !== 2) throw new Error("crossing items fixture: walk crossing row not found once");
fs.writeFileSync(compositions, source.replace(walk, `${walk}        { id = "fly", passes = { "table" } },\n        { id = "beam", passes = { "table", "glass", "grille" } },\n`));
const locale = `${overlay}/locale/en.json`;
const catalog = JSON.parse(fs.readFileSync(locale, "utf8"));
for (const [key, text] of Object.entries(JSON.parse(fs.readFileSync(strings, "utf8")))) {
  if (key in catalog) throw new Error(`crossing items fixture: ${key} already ships`);
  catalog[key] = text;
}
fs.writeFileSync(locale, `${JSON.stringify(catalog, null, 2)}\n`);
EOF

    node "$ENGINE/tools/luau.mjs" check "$overlay" content \
      content/items/crossing_fixture/hover_harness.luau content/items/crossing_fixture/laser_emitter.luau

    report=$GATE/spec-crossing-items.json
    rm -f "$report"
    (export LUNATIC_CUSTODY_INVARIANT=1; server test "$overlay" crossing_fixture \
      --web "$PACK_WEB" --json "$report")
  )
}
