# Public player handbook

The pack authors the public handbook in `wiki/`. The release compiler combines reviewed article text with explicitly selected facts from the same pack definitions the game loads. A page becomes public only when its frontmatter says `reveal: always`.

## Disclosure and facts

`wiki/public.json` is the publication allowlist. Each entry selects one prototype, its page, and the fields the release may show. Keep `tags` to selected static tags. Use `groups` for explicit handbook groupings such as `engineering`. Groups are documentation labels and do not change gameplay. Do not infer a group from a filename or include hint tags.

Every selected entry needs a page in each published locale and one matching `infobox` block. The infobox reads the selected facts from the pack declaration. Write explanations around it without copying numeric facts into prose. A `fuel` link publishes only when the item and its fuel substance are both selected. The Naphtha article uses `used_by` to show approved fuel links.

## Page authoring

Create one UTF-8 Markdown file per page under `wiki/<locale>/`. Keep the first lines to the four required frontmatter values `id`, `title`, `summary`, and `reveal`. Page IDs are lowercase and remain stable when a title is translated.

Use local `wiki:<page-id>` links. Supported blocks include headings, paragraphs, simple unordered lists, and the typed `infobox`, `index`, and `used_by` blocks. Keep each directive on its own line with a blank line around it. Remote links, embedded media, raw HTML, and custom queries are not supported.

The Tools page selects entries with the handbook group `engineering` and any tool capability. The Pipe article has the engineering group and no tool capability, so it stays out of the index. The Circular saw guide is available separately for surgical work. The Welding tool and Naphtha pages link in both directions through the published fuel relationship.

Water's infobox gives the pack's molar mass and phase points. Phase temperatures use kelvin at one atmosphere and are the in-game values selected by this pack. Naphtha is modeled as a light hydrocarbon blend, so its published mass is the pack's convention for that blend.

## Preview

Run `sh tools/check.sh bake roster` with the matching engine to generate and check `target/gate/wiki.json`. The pilot uses text and hand-picked facts only. It supplies no images and grants no rights to distribute the game's assets.

For a separate release file, set `LUNATIC_PACK` to this pack and run the following from the matching Lunatic checkout after baking.

```sh
cargo run -p xtask -- build-wiki --pack "$LUNATIC_PACK" --web "$LUNATIC_PACK/target/web" --out target/wiki.json
```

The command reads the pack's declarations and handbook sources without starting a game round. Review the generated preview after changing a selected field, relationship, group, or page link.

## Rehearse changes

From the pack root, set `LUNATIC_ENGINE` to the matching engine checkout. After the gate has built the debug server and xtask and completed the bake, choose a new, private output directory.

```sh
python3 tools/rehearse-wiki.py --engine "$LUNATIC_ENGINE" --out target/wiki-rehearsal
```

The rehearsal makes a disposable copy under `target/`. It changes Water's shared phase definition, one handbook group, a paragraph and two consumers' fuels. It checks that an unlisted consumer, a hint tag and a restricted guide contribute no public data. It saves the release files with hashes and elapsed times in `receipts.json`. The variants inherit the source checkout revision. Their content and guide digests identify the experimental edits. Never publish these fixtures. Pass `--water-only` to run just the first two single-page exports.

The website supplies its own station illustration. The pack emits no artwork, asset URLs or permission to redistribute game files.
