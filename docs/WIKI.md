# Public player handbook

The pack authors the public handbook in `wiki/`. The release compiler combines reviewed article text with explicit selections from the same pack definitions the game loads. An authored page requires `reveal: always`. A generated data sheet requires `generate: "always"` on the corresponding manifest entry.

## Disclosure and facts

`wiki/public.json` is a positive publication allowlist. It has an explicit row for each selected prototype and page. Runtime discovery never adds rows. A row's optional `field_set` shares field names, while its required `fields` list adds row-specific fields. Keep `tags` to selected static tags and use `groups` for handbook labels such as `engineering`. Groups do not change gameplay.

Every selected row needs a page in each published locale and a matching `infobox` block. The infobox reads selected values from the loaded pack definition. A selected property with no value is omitted from the release. Keep physical values out of the manifest and Markdown so balance changes flow through from the game data.

The `substance-physics` field set selects `label`, `molar_mass`, `melting_point`, `boiling_point`, `sublimation_point`, `critical_temperature`, both phase densities, all three phase heat capacities, both latent heats, viscosity, surface tension, contact angle, decay heat, and `swatch`. The allowlist names all 65 loaded substances explicitly. Five fuel gases also select `autoignition_temperature`. Their `autoignition_rule` points to the corresponding self-lit rule used to obtain that value. The rule ID guides projection and is not published as a fact. Other spark or flame ignition rules do not make a fuel self-lit.

Each selected substance publishes one swatch from its loaded definition. The 63 substances with a fill color use `{"source":"substance","hex":"#RRGGBB"}`. Plasma uses its visible gas tint, `{"source":"gas","hex":"#BF59F2"}`. Tritium uses `{"source":"untinted"}`. A fill color takes precedence over a gas tint. Item entries never publish swatches. This pack uses schema 3 with swatches and schema 2 without them.

Rows with `generate: "always"` have an ID-named page generated from the selected record. Each generated page contains only its infobox. Do not add authored Markdown for those IDs. Water and Naphtha keep their authored articles and use the same shared field set. A fuel link publishes only when both its item and fuel substance are selected. The Naphtha article uses `used_by` for the approved link.

The Tools page selects entries with the handbook group `engineering` and any tool capability. The Pipe article has that group and no tool capability, so it stays out of the index. The Circular saw guide is available separately. The Welding tool and Naphtha pages link in both directions through the published fuel relationship.

## Page authoring

Create one UTF-8 Markdown file per authored page under `wiki/<locale>/`. Keep the first lines to the four required frontmatter values `id`, `title`, `summary`, and `reveal`. Page IDs are lowercase and remain stable when a title is translated.

Use local `wiki:<page-id>` links. Supported blocks include headings, paragraphs, simple unordered lists, and the typed `infobox`, `value`, `measure`, `index` and `used_by` blocks. Keep each directive on its own line with a blank line around it. Remote links, embedded media, raw HTML, and custom queries are not supported.

Use `{{infobox kind="substance" id="water"}}` to reuse a complete data row. For a single field use `{{value kind="substance" id="water" field="boiling_point"}}`. This fails if that measurement is unavailable. Use `{{measure value="0.00075" unit="s" precision="2"}}` for a literal duration. The reader handles unit selection and rounding. Published density and molar heat capacity use the simulation’s effective values, including defaults for modeled phases.

## Preview

Run `sh tools/check.sh bake roster` with the matching engine to generate and check `target/gate/wiki.json`. The handbook release contains text and selected data only. It supplies no images and grants no rights to distribute the game's assets.

For a separate release file, set `LUNATIC_PACK` to this pack and run the following from the matching Lunatic checkout after baking.

```sh
cargo run -p xtask -- build-wiki --pack "$LUNATIC_PACK" --web "$LUNATIC_PACK/target/web" --out target/wiki.json
```

The command reads the pack's declarations and handbook sources without starting a game round. Review the generated preview after changing a selected field, relationship, group, or page link. Shared field sets compile into ordinary entry data and pages. The release does not publish the field-set references or source rule details.

## Rehearse changes

From the pack root, set `LUNATIC_ENGINE` to the matching engine checkout. After the gate has built the debug server and xtask and completed the bake, choose a new, private output directory.

```sh
python3 tools/rehearse-wiki.py --engine "$LUNATIC_ENGINE" --out target/wiki-rehearsal
```

The rehearsal makes a disposable copy under `target/`. It builds Water variants to check the phase value and to prove a loaded fill color edit reaches the swatch without changing the guide. Its `legacy-schema` release removes swatch selection, keeps all 65 substance IDs, and uses schema 2. The full run also changes ethanol's self-lit threshold, one handbook group, a paragraph and two consumers' fuels. It checks that an unlisted consumer, a hint tag and a restricted guide contribute no public data. It saves the release files with hashes and elapsed times in `receipts.json`. The variants inherit the source checkout revision. Their content and guide digests identify the experimental edits. Never publish these fixtures. Pass `--water-only` to run just the Water exports.

The website supplies its own station illustration. The pack emits no artwork, asset URLs or permission to redistribute game files.
