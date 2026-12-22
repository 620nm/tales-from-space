# Run the devils' held-item proof in a copied pack. Players never ride a
# devil: the two modes that seat them in one exist only in this copy. The
# source name omits `_test.luau`; only the overlay copy is an ordinary spec.
devil_hands_fixture_check() {
  (
    set -eu

    fixture=$PACK/tests/fixtures/devil-hands
    mkdir -p "$PACK/target"
    scratch=$(mktemp -d "$PACK/target/devil-hands-fixture.XXXXXXXX")
    trap 'rm -rf "$scratch"' EXIT
    overlay=$scratch/pack
    mkdir -p "$overlay/tests/bodies"

    for tree in content assets maps locale reference ui; do
      cp -a "$PACK/$tree" "$overlay/$tree"
    done
    cp -a "$PACK/mod.toml" "$PACK/modlist.toml" "$PACK/.luaurc" "$overlay/"
    cp -a "$PACK/tests/.luaurc" "$PACK/tests/helpers" "$overlay/tests/"
    cp -a "$PACK/tests/maps" "$overlay/tests/maps"
    for body in devil arch_devil; do
      cp "$fixture/${body}_mode.luau.in" "$overlay/content/gamemodes/fixture_$body.luau"
    done
    cp "$fixture/hands.luau" "$overlay/tests/bodies/devil_hands_fixture_test.luau"

    node "$ENGINE/tools/luau.mjs" check "$overlay" content \
      content/gamemodes/fixture_devil.luau content/gamemodes/fixture_arch_devil.luau

    report=$GATE/spec-devil-hands.json
    rm -f "$report"
    (export LUNATIC_CUSTODY_INVARIANT=1; server test "$overlay" devil_hands_fixture \
      --web "$PACK_WEB" --json "$report")
  )
}
