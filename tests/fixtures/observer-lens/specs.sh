# Run the observer visibility, prior-body and machine UI proofs in a copied pack.
# Source names omit `_test.luau`; only the overlay copies are ordinary specs.
observer_lens_fixture_check() {
  (
    set -eu

    fixture=$PACK/tests/fixtures/observer-lens
    mkdir -p "$PACK/target"
    scratch=$(mktemp -d "$PACK/target/observer-lens-fixture.XXXXXXXX")
    trap 'rm -rf "$scratch"' EXIT
    overlay=$scratch/pack
    mkdir -p "$overlay/tests/rounds"

    for tree in content assets maps locale reference ui; do
      cp -a "$PACK/$tree" "$overlay/$tree"
    done
    mkdir -p "$overlay/content/lib/observer_lens_fixture"
    cp -a "$PACK/mod.toml" "$PACK/modlist.toml" "$PACK/.luaurc" "$overlay/"
    cp -a "$PACK/tests/.luaurc" "$PACK/tests/helpers" "$overlay/tests/"
    cp -a "$PACK/tests/maps" "$overlay/tests/maps"
    cp "$fixture/selected_viewer.luau" "$overlay/tests/rounds/observer_lens_selected_viewer_test.luau"
    cp "$fixture/clear_concealed.luau" "$overlay/tests/rounds/observer_lens_clear_concealed_test.luau"
    cp "$fixture/prior_join_refusal.luau" "$overlay/tests/rounds/observer_lens_prior_join_test.luau"
    cp "$fixture/ui_act_gate.luau" "$overlay/tests/rounds/observer_lens_ui_act_gate_test.luau"
    cp "$fixture/observe-anchors.luau" "$overlay/content/lib/observer_lens_fixture/observe_anchors.luau"
    cp "$fixture/selected_viewer_handler.luau" "$overlay/content/lib/observer_lens_fixture/selected_viewer_handler.luau"
    cp "$fixture/clear_concealed_handler.luau" "$overlay/content/lib/observer_lens_fixture/clear_concealed_handler.luau"
    cp "$fixture/prior_join_handler.luau" "$overlay/content/lib/observer_lens_fixture/prior_join_handler.luau"

    observe="$overlay/content/lib/observation/observe.luau"
    cp "$observe" "$overlay/content/lib/observation/observe_production.luau"
    cp "$fixture/observe-overlay.luau.in" "$observe"

    for spec in observer_lens_selected_viewer_test.luau observer_lens_clear_concealed_test.luau \
      observer_lens_prior_join_test.luau observer_lens_ui_act_gate_test.luau; do
      [ -f "$overlay/tests/rounds/$spec" ] || {
        echo "observer lens fixture: missing $spec" >&2
        exit 1
      }
    done

    node "$ENGINE/tools/luau.mjs" check "$overlay" content content/lib/observation/observe.luau
    node "$ENGINE/tools/luau.mjs" check "$overlay" spec tests/rounds/observer_lens_ui_act_gate_test.luau

    report=$GATE/spec-observer-lens.json
    rm -f "$report"
    (export LUNATIC_CUSTODY_INVARIANT=1; server test "$overlay" observer_lens \
      --web "$PACK_WEB" --json "$report")
  )
}
