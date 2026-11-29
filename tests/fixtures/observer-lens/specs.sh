# Run two reversible, test-only visibility handlers against a copied pack.
# Source names omit `_test.luau`; only the overlay copies are ordinary specs.
observer_lens_fixture_check() {
  (
    set -eu

    fixture=$PACK/tests/fixtures/observer-lens
    mkdir -p "$PACK/target"
    scratch=$(mktemp -d "$PACK/target/observer-lens-fixture.XXXXXXXX")
    trap 'rm -rf "$scratch"' EXIT
    overlay=$scratch/pack
    injection=$scratch/observer-lens-injection.luau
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
    cp "$fixture/observe-anchors.luau" "$overlay/content/lib/observer_lens_fixture/observe_anchors.luau"
    cp "$fixture/selected_viewer_handler.luau" "$overlay/content/lib/observer_lens_fixture/selected_viewer_handler.luau"
    cp "$fixture/clear_concealed_handler.luau" "$overlay/content/lib/observer_lens_fixture/clear_concealed_handler.luau"
    cp "$fixture/prior_join_handler.luau" "$overlay/content/lib/observer_lens_fixture/prior_join_handler.luau"

    for spec in observer_lens_selected_viewer_test.luau observer_lens_clear_concealed_test.luau observer_lens_prior_join_test.luau; do
      [ -f "$overlay/tests/rounds/$spec" ] || {
        echo "observer lens fixture: missing $spec" >&2
        exit 1
      }
    done

    observe="$overlay/content/lib/observe.luau"
    returns=$(grep -Fc 'return observe' "$observe" || true)
    [ "$returns" = 1 ] || {
      echo "observer lens fixture: expected one return observe seam, found ${returns:-0}" >&2
      exit 1
    }
    cat > "$injection" <<'EOF'
require("@lib/observer_lens_fixture/observe_anchors").attach(
    observe,
    sim,
    require("@lib/observer_lens_fixture/selected_viewer_handler"),
    require("@lib/observer_lens_fixture/clear_concealed_handler"),
    require("@lib/observer_lens_fixture/prior_join_handler")
)
return observe
EOF
    awk -v hook_file="$injection" '
      $0 == "return observe" {
        while ((getline hook_line < hook_file) > 0) print hook_line
        close(hook_file)
        next
      }
      { print }
    ' "$observe" > "$observe.new"
    mv "$observe.new" "$observe"

    report=$GATE/spec-observer-lens.json
    rm -f "$report"
    (export LUNATIC_CUSTODY_INVARIANT=1; server test "$overlay" observer_lens \
      --web "$PACK_WEB" --json "$report")
  )
}
