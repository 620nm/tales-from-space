# Tales from Space

Tales from Space (TfS) is the game: every item, job, substance, reaction,
map, and behavior handler that turns the lunatic engine into something worth
logging into. Its server behavior is authored as a Luau mod with id `lunatic/tfs`
(the engine's `docs/SCRIPTING.md` §5.1 — vendor/mod; the vendor is the
authoring group).
This standalone repository is loaded by the lunatic engine through
`LUNATIC_PACK`; the engine ships no game content of its own.

## Layout

| Directory        | Contents |
| ---------------- | -------- |
| `content/`       | The mod itself: the three optional fixed-name entrypoints (`audiences.luau` for delivery rosters, `visual_effects.luau` for visual effects, then `main.luau` for other top-level declarations), `capabilities.luau`, `part_tree.luau`, `lib/` (shared tables the rosters read), pack rosters (`access/`, `blends/`, `bodies/`, `columns/`, `environments/`, `fixtures/`, `gamemodes/`, `items/`, `kits/`, `machines/`, `reactions/`, `rosters/`, `structures/`, `substances/`) whose `.luau` files return prototype data and register behavior through explicit `Definition:handle` calls, plus `editor.luau` editor declarations and `tuning.luau` feel knobs. |
| `ui/`           | Restricted TypeScript/TSX gameplay presentation and semantic bindings, delivered separately from client wasm. |
| `wiki/`         | Public player handbook pages and their explicit release allowlist. See [docs/WIKI.md](docs/WIKI.md) for authoring and preview steps. |
| `designs/`       | Portable editor regions for embedding in a host map. |
| `content/regions/` | [Pack-selected shuttles](docs/SHUTTLES.md), [their berths](docs/SHUTTLE-ROUTES.md), and [their designs and flight paths](docs/SHUTTLE-SHIPS.md). |
| `maps/`          | Shipped RON maps include `belt_yard.ron`, `cargo_box.ron`, `closet_cut_test.ron`, `radiation_demo.ron`, `ship_flight.ron` (what a shuttle flies on), `shuttle_yard.ron` and `terrain_sampler.ron`. Focused map fixtures live under `tests/maps/`. |
| `reference/`     | ID catalog and raw preset file bodies; guest programs in `scripts/` are standalone Luau sources, separate from trusted content. |
| `assets/`        | Sprite, sound and whole-picture source manifests plus the tracked `tg-revision` (verified by `cargo run -p xtask -- bake-atlas`) and `lunatic-revision` (verified by `engine-revision`). |
| `tests/`         | Luau specs (`tests/**/*_test.luau`) run by the engine's spec runner, with focused RON fixtures in `tests/maps/` or embedded inline where needed. |
| `locale/`, `server_locale/` | Flat catalogs per language (`<tag>.json`): `locale/` holds every public word this pack writes (interface, key bindings, settings-module labels, message keys); `server_locale/` holds authority-only wording and `engine.*` overrides (`docs/WORDS.md`). |
| `docs/`          | This pack's own contracts — what it ships and the numbers it chose: `ART.md` (art direction and the station, department and enemy palettes), `ATMOS.md` (airs, atmos components and their focused specs), `BIOLOGY.md` (body and surgery tuning), `CHEMISTRY.md` (the shelf), `GAMEMODES.md` (the two modes and preparation policy), `POWER.md` (load classes, the panel ladder and emergency cells), `RADIATION.md` (ionizing radiation kinds, shielding, decay chains, departures and `radiation/parity.md`), `TERMS.md` (game-facing control vocabulary), `UI.md` (gameplay surfaces), plus controls and `scripting/` for guest controllers and reference files. A bare `docs/…` citation names a file HERE; an engine contract is always written "the engine's `docs/…`". |
| `tools/`         | `sh tools/check.sh` is this pack's gate (§Running). `node tools/test.mjs <engine>` is its `pack-node` lane and runs every node check: `theme-lint.mjs` (colors only in `ui/theme/tokens.ts`, inline style is placement only), `keyed-messages.mjs --check`, and the `test-*.mjs` tests (`ui/` surfaces, the editor declaration, the roster, the bake, and `map-fixture-coverage.mjs`). To preview a surface, draw its fixture with the engine's GPUI `ui_shot` (`docs/UI.md` §Acceptance loop). |

How many files and subdirectories a directory holds, and how deep a tree
goes, is `AGENTS.md` §Code Organization.

Directories over the 50-file ceiling, each with the change that retires its
row:

<!-- tree-debt-table -->
| Directory | Files | Why |
|---|---|---|
| `content/lib/` | 72 | The flat lib holds every shared module side by side. Remaining matter helpers (`vessel`, `dock`, `matter_examine`, `thermal`, `wading`, `wheeled_tub`) move into `content/lib/matter/` alongside `phase_flush`, panel helpers into `content/lib/panels/`, and the game pieces (`cards`, `dice`, `paper_plane`) into `content/lib/games/`, as `power/` and `process/` already did. |
<!-- end -->

## Running

To host a server, follow the [operator guide](docs/OPERATORS.md) for
launch settings, join rules, status and announcements. [Staff tools](docs/STAFF.md)
covers live changes, case history and profile refusals.

This repository is content only; the engine is
[lunatic](https://github.com/620nm/lunatic), checked out locally at any path.
Every command below runs from the engine checkout. Set absolute paths to this
pack and the read-only tgstation reference so the same setup works from a
primary checkout or a worktree (the engine ships no content and never looks
anywhere it was not told):

```sh
export LUNATIC_PACK=/absolute/path/to/tales-from-space
export LUNATIC_TG=/absolute/path/to/tgstation
cargo run -p xtask -- bake-atlas            # reads $LUNATIC_PACK/assets and $LUNATIC_TG
cargo run -p xtask -- build-ui --pack "$LUNATIC_PACK"   # the optional pack frontend
```

That bake lands in the engine checkout's own served root, which its gate
overwrites with the engine demo on every run (the engine's `docs/gates.md`):
re-bake before serving this pack again, or name a root of your own with
`--web`. This pack's gate always bakes into `target/web` here instead.

Follow the engine's `docs/UI-PRIVACY.md` local setup to stage the snapshot and
start the authenticated game server and browser gateway. Open the gateway on
port 8081. The raw server has no pack map default: its map is positional, and
the pack owns round start (`content/lib/map_boot.luau`). Its modes answer
`round.bootstrap` by instantiating the named map and beginning the round on it,
for example `cargo run -p lunatic-server -- "$LUNATIC_MAP" --mode free_build`.
Nothing names a default map, so export one yourself:
`tests/maps/Box.ron` under this pack stands up a full Space Station round (the
`lobby-live` lane plays it) and `tests/maps/cold_outpost.ron` a Free Build one.
A server started with no map begins no round.

For the [Station AI role and Cyborg controls](docs/STATION-AI.md), use
`tests/maps/relay_workshop.ron` or another map with a networked AI spawn. The
local launcher supports a human crew or a signed model player.
`--playtest` instead has the host install and begin the map itself. The
development launcher accepts `--map "$LUNATIC_MAP"` and plays it under
`--playtest` by default; `--no-playtest` runs the pack's own start. In the editor, choose **Playtest** and a role supported by the map.
See [spawn markers](docs/MAP-MARKERS.md) for requirements. Standalone
playtests default to Free Build and skip the lobby. Ordinary Space Station
rounds collect names and ranked jobs before the countdown.

### Matter vault

Open [matter_vault.ron](maps/matter_vault.ron) in Free Build. Put the two stacks
beside the spawn into the lathe and recycler below them. Watch the lift load
the north wall, then request a batch from the middle lathe's **Materials**
page. See [Matter vault](docs/MATTER-VAULT.md) for construction and recovery.

### Radiation lab

Open [radiation_demo.ron](maps/radiation_demo.ron) in Free Build. Pick up the
Geiger counter, shift dose badge, and protective gear to compare bare versus
shielded readings across the hot room and lead-shielded store, breach a waste
barrel and wash off the resulting surface contamination under the plumbed
shower line, and trigger `lunatic/tfs:radiation_storm_cycle` to test open-sky
flux against roofed decks and the designated shelter. See
[Radiation](docs/RADIATION.md) for physics and departures and
[radiation parity](docs/radiation/parity.md) for upstream coverage.

### Shuttles

Open [shuttle_yard.ron](maps/shuttle_yard.ron) in Free Build to watch and
ride passenger services A and B from a lit hall beside three snowy pads.
Watch A for the inbound courier, board B for a flight to the upper
terminal, and send the oil tanker of service C round from the end of the pier. [Shuttles](docs/SHUTTLES.md) is for whoever rides, steers or stands
under one. [Shuttle
routes](docs/SHUTTLE-ROUTES.md) is for whoever gives a map its berths.

### Belt yard

Open [belt_yard.ron](maps/belt_yard.ron) in Free Build to ride and rebuild
conveyor belts. The loop in front of the spawn is already turning; its lever
and its wall button both stop it. The storeroom's button sends crates under an
open door and into the side of the loop, and the lever by the drop runs the
chute above it. The walkway along the south wall is slow enough to walk back
along. Spare belt, controls and tools lie in the west. How belts work is in
[The station's power](docs/POWER.md#conveyor-belts).

### BoxStation cargo shuttle

Open [cargo_box.ron](maps/cargo_box.ron) in Free Build. Pick up the supply ID
one tile east of the spawn, then walk west through the lower airlock. Switch
to an empty hand and press the upper or lower button between the airlocks
to toggle the corresponding blast door. These doors hold their position
and crush anyone in the opening when they close. The belt in each doorway
runs while the ship is docked, powered by the outlet beside the buttons.
The upper belt carries cargo out and the lower one carries it in. The engines
are stationary. For programmable buttons, see
[blast doors and shutters](docs/scripting/reference-files.md#blast-doors-and-shutters).

To reuse the shuttle, choose **Map → Embed design file** and select
[cargo_box.region](designs/cargo_box.region). The design follows tgstation's
`_maps/shuttles/cargo/cargo_box.dmm:2-189`. Its east-facing reference is the
lower airlock at (6, 6). The 7 × 12 footprint leaves both aft corners free.
Provide a support one level below the reference, connect a layer 1 feeder
at the airlock, and cover the cabin with the host's roof. Give the crew
`station.supply` access. The example embeds the same design under `cargo_box`.

### The gate

`tools/check.sh` is this pack's gate, run from HERE. It finds the engine
through `LUNATIC_ENGINE` (else the checkout beside this one) and refuses to
start when that checkout is absent or its node tooling is not installed. The
engine's own `tools/check.sh` is the other of two gates and asserts nothing
about this pack; what each one proves, and why an ENGINE change runs both, is
the engine's `docs/gates.md`.

```sh
export LUNATIC_ENGINE=/absolute/path/to/lunatic
export LUNATIC_TG=/absolute/path/to/tgstation   # the bake lane reads it
sh tools/check.sh maps specs     # only the lanes whose names contain these
GATE_LANDING=1 sh tools/check.sh # everything: the lander's run
VERBOSE=1 sh tools/check.sh luau # stream every lane's output live
```

A run selecting every lane (naming none, or selectors that match them all)
is the lander's full gate and refuses (exit 2) without `GATE_LANDING=1`
(`CI` or `GATE_PROBE` set exempts it). While building, name the lanes
covering the change, or run strict Luau and focused specs directly
(§Specs). `GATE_FAIL_FAST` defaults to 1 (including under `GATE_LANDING=1`;
explicit `stages` reports siblings in each stage before stopping and explicit
`0` runs every stage): after the first `FAIL` no further lane starts and, on
Linux, every lane in flight has its process tree stopped; each reads `omit`
and the verdict lists it under `OMITTED, SO UNVERIFIED` (the engine's
`docs/gates.md`). Elsewhere lanes in flight finish, and `specs` takes no new
file (`test --fail-fast`). An interrupted run stops every lane's process
tree before it releases its locks.

Lanes run concurrently where nothing orders them: the eight lints beside
`build` and `bake`; once `bake` and `pack-ui-build` finish, `content`,
`hints`, `maps`, `lint-assets`, `roster` → `placeable`, `pack-node` (which
waits for `roster`), `ui-fixture-drift` (serialized by
`target/ui-fixture.lock`) and `specs` run side by side. Then `ui-shots` runs
windowless GPUI shots, followed by the functional live browser lanes
(`world-pointer`, `lobby-live`, `staff-round-live`, `storage-live`, `perspectives-live`).
`GATE_LIVE_JOBS` sets the maximum number of these lanes per batch. Windows
defaults to one so that other browsers do not compete for frame captures.
Other hosts default to all five. The timing-sensitive `push-motion` lane runs
alone last. `VERBOSE=1` runs every lane one at a time.
Lanes run the engine binaries `build` produced
(`lunatic-server`, `lunatic-gateway` and `xtask` in one cargo selection,
so their dependency features match, plus `ui_shot` under `target/gate/gui`)
straight from the engine's cargo target directories (`cargo metadata`); a run
that did not select `build` builds what it needs first.

Quiet is the default: a green lane prints one `ok` line and a failing one its
whole log at the end. A lane that
cannot run says so by name, both in place and in the closing
`SKIPPED, SO UNVERIFIED` line; a lane whose prerequisite failed reads
`BLOCKED`, which is unverified rather than green.
`pack-node` and `ui-shots` both require the engine's `pack-ui/node_modules`
(`npm --prefix <engine>/pack-ui ci`). The Node checks use its SDK tooling.
After the native shots, Node checks the initial package trees with the matching
styles and font declarations.

Every run keeps its own log folder, written by the engine's
`tools/gate/run-log.sh` exactly as the engine gate writes its own (the
engine's `docs/gates.md`): `run.log` with the checked head, its tree, the
working tree the run saw and whether it was dirty, every status line and
the verdict, plus one `<lane>.log` per lane (none under `VERBOSE=1`, which
streams instead). The folder lives under `GATE_LOG_ROOT` (default
`${XDG_CACHE_HOME:-~/.cache}/lunatic-gate/logs`), named for the
checkout and head, and survives `rm -rf target` and the next run; the run
prints its path. Only when that root cannot be created do logs fall back
to `target/gate/log/`, which the next run replaces.

| Lane | What it proves |
| --- | --- |
| `luau` | Every trusted source passes strict checking. |
| `luau-idioms` | No trusted source carries a `--!` comment or caches a library function in a local (`docs/LUAU-DIALECT.md`, "Idioms and cost"). |
| `middle-pin` | Only the fire extinguisher, spray bottle and C-20r SMG declare the dedicated ranged-tool `middle` gesture. |
| `lint-units`, `tree-shape`, `terms` | One spelling per unit here; every directory within the ceilings of this file's tree-debt table; the canonical vocabulary in the `pack:` rows of the engine's `docs/architecture/vocabulary.md` (`terms` scans this pack only; the engine gate scans the engine). |
| `doc-budget` | Every `AGENTS.md` and `docs/**/*.md` is at most 200 lines. |
| `engine-revision` | `assets/lunatic-revision` holds a 40-hex commit reachable in `$LUNATIC_ENGINE`. |
| `build` | The engine binaries the later lanes run. |
| `bake` | `assets/*.ron`, `assets/fonts/` and the pinned tg revision bake, into `target/web` — never the engine checkout's own served root. |
| `content` | Every content file loads: the lint a spec run skips. |
| `maps` | Every file in both `maps/` (shipped) and `tests/maps/` (focused fixtures) parses, preflights, writes and reads back unchanged; the lane reports separate counts, including zero. Every `tests/maps/` file is named by a spec or as a `host_map` in `ui/fixture-cases.json` (`tools/map-fixture-coverage.mjs`); `specs` and `ui-fixture-drift` prove those boots. This lane does not boot or step a world. |
| `lint-assets` | Every sprite name content says is in the bake. |
| `roster` | The editor roster builds in `target/gate/roster.json`. A separate public [handbook](docs/WIKI.md) builds in `target/gate/wiki.json` and passes `tools/check-wiki.mjs`. |
| `placeable` | Everything declared is offered in the map editor, and its art is in this pack's bake (`LUNATIC_WEB_ROOT`). |
| `pack-ui-build` | `ui/` compiles against that engine's SDK, and every font `ui/fonts.json` declares is published in this pack's bake (`--web`). |
| `pack-node` | `tools/test.mjs`: the theme and message lints and every `tools/test-*.mjs`. |
| `ui-fixture-drift` | Every fixture in `ui/fixture-cases/generated/` matches fresh `ui-fixture --manifest --check` bytes and renders through GPUI, judged against its recorded geometry in `generated/baselines/` where one exists; `canister-filled-open` and `thermomachine/fullupgrade` must have both views (panel and `.editor` sheet) recorded. |
| `ui-shots` | Every ordinary and staff fixture renders through GPUI and matches its recorded boxes and text lines; missing or incomplete geometry pairs, orphaned recordings and differences fail. |
| `specs` | `tests/**/*_test.luau` through the engine's spec runner, including the actual boot/step assertions for focused map fixtures; its `--json` report proves each fixture was booted: every named spec ran once, passed, and lists the fixture in an untruncated `maps_loaded` (`tools/map-fixture-coverage.mjs`). |
| `world-pointer`, `push-motion` | The fixtures in `tests/fixtures/`, driven in the real client against this pack's bake. |
| `lobby-live`, `staff-round-live`, `storage-live` | Live browser checks in `tools/live/` on the real GPUI wasm client: lobby preparation and chat focus, staff session entry/exit and round operator pause/resume/start-now, and storage tray click and pointer drag. |
| `perspectives-live` | Two browser sessions compare primary and remote pixels at two zoom levels on scratch maps. The lane checks interactions, hands, speech, throw spin, audio, four simultaneous camera windows without a body, `visible_to` restrictions and monochrome rendering. |

The `maps` command checks both roots independently and prints their separate
counts (`maps: N checked; tests/maps: M checked`); zero shipped maps is legal.
It proves parsing, preflight and lossless writer round-trips only. Specs prove
that a focused fixture can actually boot and step through the player-facing
world seam.

Two variables carry what the earlier lanes produced to the node checks that
read it, so no `tools/test-*.mjs` recomputes a path: `LUNATIC_PACK_WEB` is the
absolute web root holding the bake, and `LUNATIC_ROSTER` the roster document
the `roster` lane wrote — its stdout only, since that subcommand's stderr
carries an unbaked-atlas note. Each is exported only where THIS run produced
what it names, so a check handed one is handed a promise: a filtered run that
skipped `roster` leaves `LUNATIC_ROSTER` unset and the check that wants a
roster fetches its own, rather than reading the last run's. An earlier run's
`roster.json` is deleted at the start of every run for the same reason.

A filtered run may reuse the last `bake` — the fast path while iterating on
one lane — and says so in place, with its date: `note bake (reusing the bake
of …)`. With no bake at all, every lane that reads one is `BLOCKED` by name.
A run in which nothing executed prints `NOTHING RAN` and exits 1 rather than
a green banner, so a mistyped lane name and a wholly blocked selection are
both visible.

A lane green before on these exact inputs (this pack's tree, the engine's
checkout and the client and shell it built, the toolchain, the environment)
prints `kept`, repeats the skips it declared, and does not run, so a rerun
after a red or interrupted full run runs only the rest. `build`, `bake`, `roster` and
`pack-ui-build` always run, since later lanes read what they produce; the
eight pre-build lints (`CARRY_INDEPENDENT`) seal on held inputs even when
producers were omitted, while producer-dependent lanes seal only when all
four producers ran. `GATE_FRESH=1` keeps nothing. The contract is the
engine's `docs/gates.md` (Kept gates).

`placeable` needs an engine whose palette test can be pointed at a served
root (`LUNATIC_WEB_ROOT`). That is probed rather than assumed, because an
older engine ignores it silently and would then judge this pack's art against
whichever pack that checkout last baked; against one, `placeable` keeps its
shape rules and skips its art half by name. `pack-ui-build` always passes
`build-ui` this pack's bake (`--web`) and needs no node.

The gate's scratch — the bake, its state directory and the browser lanes'
recordings — is `target/`, which is gitignored. Cargo builds in the engine's
own target directory. This gate and the engine's take one machine-wide lock
(the engine's `tools/gate/machine-lock.sh`), so a second gate anywhere on the
box waits its turn — at most `GATE_WAIT` seconds, 240 by default — and then
runs at full width.

`.github/workflows/ci.yml` runs this same gate on a runner and installs every
prerequisite a lane names, so a skip there is a broken workflow rather than a
tolerated absence. The engine it checks this pack against is the one commit
sha `assets/lunatic-revision` holds, read the way `assets/tg-revision` is read
for the reference art. The `engine-revision` lane (`tools/lint-engine-revision.sh`)
fails when that commit is not reachable in `$LUNATIC_ENGINE`.

## Authoring

Deck composition, covers, and infrastructure policy are in [TURFS.md](docs/TURFS.md).

Guest authoring: [reference files and preset disks](docs/scripting/reference-files.md),
[device controllers](docs/scripting/controllers.md), and
[programmable airlocks](docs/scripting/airlocks.md).

The portable computer's controls and desktop are documented in
[`docs/LAPTOP.md`](docs/LAPTOP.md).
The station interface and acceptance loop are documented in
[`docs/UI.md`](docs/UI.md).
BWOINK live moderation, cases and private staff contact are documented in
[`docs/STAFF.md`](docs/STAFF.md).
Interaction cards and their presentation tokens are documented in
[`docs/ACTIONS.md`](docs/ACTIONS.md).

Gameplay presentation and controls belong to `ui/`, including preparation,
jobs, lobby, respawn, OOC/chat, HUD, build and device/file panels. The trusted
host interprets the package through the restricted UI SDK; it supplies no
browser globals or per-frame script anchor. Native providers supply readouts and
validate intents. Preparation reads `state.round` and `state.preparation`, and
emits the typed `character_draft`, `ready` and `ooc` actions described in
`docs/UI.md`.
The engine's `docs/PACK-UI.md` documents this contract, and `@lunatic/ui`
supplies the component kit and default theme these screens are built from
(the engine's `docs/pack-ui/components.md`).

| File | Owns |
| ---- | ---- |
| `main.tsx` | the root sheet: what is pinned to which edge, and event dispatch |
| `theme.ts` | the stylesheet, named by `manifest.json` and evaluated at build time |
| `strings.ts` | the catalog key behind every word this package writes; no word of its own |
| `labels.ts` | package structural-ID mapping and SDK-backed `UiLabel` resolution (`renderLabel`, `structuralLabelId`, `readoutText`) |
| `view.ts` | node helpers and the id-to-command table every press is registered in |
| `document-action.ts` | the one builder every panel's act goes out through |
| `lobby.ts`, `chat.ts`, `inspect.ts` | the crew board and condition card, comms, examine and the tile menu |
| `inventory.ts`, `inventory-storage.ts`, `doll.ts` | the tray, an opened container with the shared inventory gesture precedence and snapshot-bound item claims, and the body-target figure |
| `documents.ts` | one pane per document; the discriminator picks the body, `presentation` the shape |
| `documents-desktop.ts`, `documents-embedded.ts` | the shared 16:9 computer screen, laptop wallpaper, physical controls, `.app` launchers, and shared embedded Clients/History chrome |
| `documents-modules.ts`, `documents-controls.ts`, `documents-device.ts` | readouts, switches, label rows and setpoints, grouped by section, plus linked-device workspaces and lock-refusal dialogs |
| `documents-choices.ts`, `documents-copier.ts`, `documents-fax.ts`, `documents-paper.ts`, `documents-scrubber.ts`, `documents-turbine.ts` | choice grids, writing/printing surfaces, scrubber/sump panels, and gas/steam turbine consoles |
| `documents/` | modular script panels: `analyzer.ts`, `build.ts`, `dials.ts`, `dock.ts`, `electrolyzer.ts`, `extras.ts`, `pipe-panel.ts`, `power.ts`, `range-dial.ts`, `shelf.ts`, `status-display.ts`, `strip.ts`, `vessel.ts` |
| `medical/` | `operating-computer.ts` and `surgery.ts` surgical consoles and procedure choosers |
| `files.ts`, `files-drive.ts`, `files-editor.ts`, `files-buffer.ts`, `files-create.ts`, `files-programs.ts`, `files-reader.ts` | the shared computer frameset, drives, editing controller, create/program dialogs, and bounded readers (`.md`, `.atmo`, `.pem`, `.app`, `.HC`) |
| `overlay/`, `world-overlays.ts` | hover interaction cards, anchored speech, and progress over the station |
| `staff/` | the separate BWOINK package: live tools, cases and account profiles |
| `contact/` | the ordinary player's private staff conversations |
| `model.ts`, `document-model.ts` | the provider fields these surfaces consume |

`matter-block.ts` renders one body of matter.

The two model files point at the engine serializers; they are compile-time
projections, not runtime validators.

`ui/` has no build step of its own. To typecheck it, point `tsc` from the
engine's `pack-ui/node_modules` at a config whose `paths` map `@lunatic/ui` to
`<engine>/pack-ui/sdk/index.ts` and `@lunatic/pack-ui/jsx-runtime` to
`<engine>/pack-ui/sdk/jsx-runtime.ts`, with `strict`, `noUncheckedIndexedAccess`,
`moduleResolution: "bundler"`, `jsx: "react-jsx"`, `jsxImportSource:
"@lunatic/pack-ui"` and `lib: ["ES2022"]` — the same settings
`pack-ui/tsconfig.json` checks the engine's own component kit with.

Editor declarations in `content/editor.luau` configure the native document
engine; [station previews](docs/EDITOR.md) owns the shipped appearance rules,
and the engine's `docs/mapping/editor-declarations.md` owns the schema. Neither UI guests nor
server gameplay scripts access
editor drafts. The trusted client connects through an independently operated
gateway; running a game server alone does not host its executable bootstrap.

- The engine's `docs/SCRIPTING.md` is the v1 content design: anchors,
  handler kinds, transactions, events, tasks, and scoped state.
- The engine's `docs/LUAU-API.md` documents the as-built v1 `sim` surface
  and named occurrence records; `idl/v1.json` freezes its names.
- The engine's `docs/BIOLOGY.md` is what a body IS: `content/bodies/*.luau`
  plans, the `part` and `organ` blocks on items, and the capacity formulas
  that decide what a crewman can do. `docs/BIOLOGY.md` here is what THIS
  pack sets those to.
- `content/tuning.luau` overrides engine feel constants; the engine's
  compiled defaults are the values its tests pin.
- `content/capabilities.luau` opts into optional client grammars. TfS
  explicitly enables `interactions.body`; body-plan definitions alone do not
  expose hands, jobs, vitals or respawn to a player. It also declares the
  pack-selected simulation rate, `simulation.tick_hz = 20` — tg's own tick
  (TICKLAG 0.5 ds, fps 20), so every source-tuned second converts exactly.
  Author durations in seconds (`printing.copy_seconds`, extinguisher
  `cooldown_seconds`). Pass seconds directly to seconds-valued native APIs;
  use `sim.ticks` only when an API takes ticks.
  `entities.classes` declares this pack's five presentation/prediction classes;
  every item, structure, machine and body names one with `entity_class`. The
  engine's `docs/content-schema/entity-classes.md` owns that schema.
  Validate clock-adjacent edits narrowly first: the engine's
  `node tools/luau.mjs check "$LUNATIC_PACK"` (§Specs) plus the named specs
  covering the touched content, before the full gate.
- `content/blends/*.luau` are the Matter Blends a mapper paints rooms and
  fills holders with
  (`{ id, name, rows = { {key, moles} }, temperature_k, amount }`,
  the engine's `docs/content-schema/blends.md`). Required content like every
  other roster;
  they are DEFAULTS the map editor copies into a map, never state — the sim
  seeds every tile and every holder from the map's own blends.
- `docs/GAMEMODES.md` defines the Space Station/Free Build split this pack
  ships; the engine's `docs/GAMEMODES.md` owns the
  `content/gamemodes/*.luau` policy schema those files satisfy.
- Both modes use [the shift clock](docs/gamemodes/shift.md).
  `content/settings.luau` declares the operator's shift length.
  `content/lib/shift.luau` combines it with `rules.shift` for warnings,
  passenger flights and the `sim.round.finish` request.
- `content/lib/*.luau` is the pack's shared code. Import returned tables
  explicitly: `local vessel = require("@lib/vessel")`. Libraries import
  their own dependencies too, so types and navigation follow the source.
  Modules are available in prototype sandboxes and handlers, with separate
  caches and capabilities. Library initialization cannot call `sim.define`;
  rosters declare things. The engine's `docs/luau-api/loading.md` owns
  resolution and load order. `lib/vessel.luau` is the pour, swig, spill and
  gas-charge gestures every vessel wears; `lib/cards.luau` is the deck a
  card and a deck of cards both read; `lib/radio.luau` owns every radio
  number and who finally hears a `;` line, and `lib/radio_relay.luau`
  owns what a tower, a wall box and a router each do to one crossing
  them (the engine's `docs/luau-api/radio-relay.md`); `lib/shift.luau` owns
  when a
  shift warns the crew and when it asks to end; `lib/thermal.luau` owns
  how hard a run of pipe pulls on the room over it, which a spec reads
  back through `t.conduit_law` rather than spelling twice;
  `lib/netmsg.luau` owns every word one device says to another over the
  station's own network — the two payload kinds a station sends, and
  how a warning of each cause looks on a light.

### Luau formatting

Use [StyLua](https://github.com/JohnnyMorganz/StyLua) 2.5.2 with the pack's
`stylua.toml` (Luau syntax, 100 columns, four spaces). From the pack root:

```sh
stylua content tests
stylua --check content tests
```

Strict checking stays with the engine's `node tools/luau.mjs check "$LUNATIC_PACK"`;
do not add Selene or a second linter configuration.

Engine handoff (L2, pending in the engine repo): add a `luau-fmt` gate to the
scripts lane in `tools/check.sh`, running
`stylua --check "$LUNATIC_PACK/content" "$LUNATIC_PACK/tests"`, and a post-write
hook formatting changed pack content/spec Luau files with this pack's config.

### Palette categories

`category = "..."` on an item or structure table is the group a palette —
the map editor's, today — files that entry under. It is free text and
nothing checks it against a list, because a pack that groups its own things
differently is not wrong.

Leave it out and the server derives one from what the file already declares:
an item with a `slot` is `wearables`, with `storage` it is `containers`,
with `tool` it is `tools`, with `component` or `board` it is `machine
components`, and anything else is `misc`; a structure with `fitting` is
`fittings`, one with `atmos` or
`meter` is `atmospherics`, and the rest are `structures`. Machines are
always `machines`. The derivation reads FIELDS and never ids — the engine
must not learn to recognize one — so a file whose grouping the rule gets
wrong says so itself. The loose pipe pieces do exactly that
(`items/*_fitting.luau`), because "a thing you carry to the plumbing" is not
something any field they set can say.

## Specs

Run these commands from the engine checkout with the absolute `LUNATIC_PACK`
set as in §Running. First produce the pack's `target/web` with
`LUNATIC_ENGINE=$PWD sh "$LUNATIC_PACK/tools/check.sh" bake` (§The gate).

```sh
export LUNATIC_CUSTODY_INVARIANT=1                              # match the specs gate
cargo build -q -p lunatic-server -p xtask # specs run UI gestures in this xtask
cargo run -q -p lunatic-server -- test "$LUNATIC_PACK" --web "$LUNATIC_PACK/target/web" # every tests/**/*_test.luau
cargo run -q -p lunatic-server -- test "$LUNATIC_PACK" vendor --web "$LUNATIC_PACK/target/web" # name contains "vendor"
cargo run -q -p lunatic-server -- test "$LUNATIC_PACK" --json out.json --web "$LUNATIC_PACK/target/web" # CI result document
cargo run -q -p lunatic-server -- test "$LUNATIC_PACK" --load-only # content lint, no Sim
```

The filter is a case-insensitive substring of the spec's FILE NAME, so
`vendor`, `vend`, and `vendor_test.luau` all select the same file; the
tail line reports how many specs were filtered out. A failure prints the
assertion's own message with Luau's `file:line` stamp.

Inventory regressions use `t.interact_item(p, target)` to apply the active
held item and `t.use_item_site(p, site, gesture)` for a declared slot gesture.
The target is an observed entity id or a named-seat site table, such as
these body-held and nested-storage sites:

```luau
{ Seat = {
    owner = { root = "Body", path = {} },
    seat = "left_grasper", at = { Index = 0 },
} }
{ Seat = {
    owner = { root = "Body", path = {
        { seat = "back", at = { Index = 0 } },
    } },
    seat = "storage", at = { Index = 0 },
} }
```

Each path step names a seat and exact position. `Index` values are zero-based,
and `t.hands(p).active` is one-based. Grid and stowage seats use a `Cell`
position. World-ground items keep their `Ground` site and `Feet` remains
unchanged.
These commands use the player's disclosed inventory receipt. The UI event
regression runs from the engine checkout with
`node --import "$LUNATIC_PACK/tools/node/sdk-preamble.mjs" "$LUNATIC_PACK/tools/test-inventory-events.mjs" "$PWD"`.

UI specs select actual nodes from `t.ui_tree(p)` and use `t.ui_press` or
`t.ui_edit`; the rendered callback supplies the action and payload. Edits
change a draft; a `"change"` or `"submit"` gesture commits it. Disabled or
missing controls cannot be pressed. Import returned helper tables with
`local ui_controls = require("@helpers/ui_controls")`; `ui_controls` selects
module switches, setpoints, inputs and stocked products from the rendered
pack interface, by the row's `field` (the map key: `on`, `target_kpa`).
`ui_controls.set` takes stored units (a ratio as a fraction, `0.79`) and
types what the panel shows (`79` %). `ui_controls.build(p, item, recipe, x, y)` opens that
material's pack build document (`t.use_self`), arms a disclosed recipe through
its button, clicks `(x, y)` to dispatch `sim.construction.place`, then disarms
and closes the window if still open. `laptop` boots and takes a
laptop, connects it to a device, and works the contact workspace's lock
screen and rows under the `programming` channel. Negative UI specs assert
absent or disabled controls.

Each spec runs in a fresh trusted VM against a fresh headless Sim and
drives it through `t`, which is the same `SimCommand` seam the Rust
harness uses — a spec asserts what a player could cause, never what a
mod could sneak. There is no raw entity handle, no component access, and
no direct spawn in `t`, and none should ever be added.

`SpecSession` may be bodyless, so preparation and OOC specs do not fabricate an
entity just to exercise a session. The production `t.world` lifecycle stays
the same: `t.join([job])` submits a synthetic valid draft with one chosen job,
readies the first preparation cohort, and advances bounded host pulses until
the round is playing; later calls to `t.join` exercise latejoin. Cohort specs
use the explicit `t.connect`, `t.prepare`, `t.ready` and
`t.preparation_steps` helpers and inspect round status directly.

| Group | Functions |
| ----- | --------- |
| Item gestures | `t.use_item(p, observed_target, gesture)` (any of the eighteen declarable pointer ids — `"secondary"`, `"middle"`, `"alt_primary"`, `"shift_ctrl_primary"` and the rest of the grid, spelled and ranked in the engine's `docs/luau-api/click.md`; the observed world picture must declare that gesture; carried items use `t.use_item_site`) |
| World | `t.world(ron [, seed [, mode]])`, `t.world_file(name [, seed [, mode]])` (mode = a `content/gamemodes/` id; omitted = the pack default), `t.bootstrap_world({ seed?, mode?, host_map?, max_seconds? })` (boots as a server without `--playtest` does: the pack's `round.bootstrap` instantiates `host_map` and begins the round, or the call raises), `t.join([job]) -> player` (in a preparation mode this submits one chosen job and readies the first cohort before bounded setup pulses; a mode that seats bodies on connection still takes no job), `t.respawn(p [, job])` (take the mode's offer to leave this body: where the mode lobbies the session lands back at the board on a fresh Mind and `job` picks the next role, and where bodies are connection-scoped there is no board, so naming a job is an error) |
| Round preparation | `t.connect`, `t.prepare`, `t.ready`, `t.preparation_steps` and round-status inspection (explicit session/cohort controls; bodyless sessions are legal) |
| Clock | `t.now()`, `t.tick()`, `t.run_ticks(n)`, `t.run_seconds(s)` |
| Verbs | `t.click(p, x, y, target)` (target = an opaque player-scoped token from `t.target_at(p, x, y [, selector])`; required — nil raises), `t.click_tile(p, x, y [, ox, oy])` (a real tile-center pick; the only click that places an armed build), `t.destroy(entity) -> reason?` (removes it the way the sim does; nil when removed), `t.throw(p, x, y [, target])` (the same click while throw mode is armed: the active hand's item flies at that tile), `t.move(p, dir)`, `t.say(p, text)`, `t.drop(p)`, `t.equip(p)`, `t.unequip(p, slot)` (a worn slot off into a free hand), `t.swap_hands(p)`, `t.use_self(p)`, `t.use_on_other(p)` (the active hand's item used on the item in the other hand), `t.pull(p, x, y, target)` (ctrl+click: take hold of a loose thing and drag it), `t.stop_pull(p)`, `t.ui_press(p, node_id [, gesture])`, `t.ui_edit(p, node_id, value)`, `t.ui_close(p [, channel])` |
| Looking | `t.examine(p, x, y [, target])` (shift+click; omitted target = the picture under the tile center), `t.examine_held(p [, hand])`, `t.examine_worn(p, slot)`, `t.examine_stored(p, slot, index)` (1-based, as `t.take_from` counts), `t.examine_held_stored(p, index [, hand])` (hands and rows 1-based, as every spec verb counts) — each answers `{ title, sprite, lines, spans }`, or **nil** for every refusal there is (out of view, a forged claim, an empty slot, a spent throttle). `lines` are flat finished sentences; `spans[i]` is the same line uncollapsed into `{ text, color = "#RRGGBB" \| nil }` runs, so a spec can assert which words wear a substance's color |
| Body | `t.pos(p) -> x, y`, `t.body(p) -> {plan, controllable, animate, label, thresholds, conscious, posture, health, <owner pool id> = n, properties = {<property id> = n}, blood, leak_rates = {<reservoir> = mol/s}}` (`controllable` and `animate` are the two facts `content/bodies/human.luau` sets answering a threshold, `label` is its word for them, and `thresholds` lists the declared line ids this body is past; the pool and property keys are this pack's own, from `content/part_tree.luau`), `t.body_id(p)` (numeric identity for read-only assertions), `t.body_target(viewer, subject)` (opaque player-scoped body target), `t.bodies_at(x, y) -> {{...}}` (every body on a tile as `t.body` reads one, plus `id` (read-only identity), `name`, `worn` (the `t.worn` map), `parts` (the `t.parts` map) and `player` (whether a session is at the wheel) — the only way to see a body nobody is, such as one a drawer's stock stood up; ghosts are excluded), `t.parts(p) -> {[zone] = {zone, label, <attachment pool id> = n, max, efficiency, present, leak_stacks = {<reservoir> = stacks}, tags, states, organs, socket_tags}}` (a seated organ is an opaque handle a spec may test for truth but not dereference — ask `t.organ_damage(p, socket)` for its state; an empty socket answers `false`), `t.capacity(p, id)` (nil for a capacity the plan lacks), `t.organ_damage(p, socket)` (nil for an empty socket), `t.set_organ_damage(p, socket, n)` (the organ PRECONDITION setter, as `t.set_health` is for pools: `n` at or above the organ's max is failure — it exists because the only thing that damages an organ over time is decay, and a brain takes half an hour to decay to failure), `t.doll(p) -> {{id, label, rect, sprite, slot}}` (the target doll this session's browser was sent, in plan order — `slot` is the numbered target key, which is how a spec presses one), `t.set_zone(p, zone)` and `t.rest(p [, on])` (the surgeon's targeted zone and a body lying down — B2 stand-ins until B3 lands `SetTargetZone` and `Rest`), `t.health(p) -> {<pool id> = n, health, controllable, animate, label}` (one key per pool the pack declares — an attachment pool sums the parts and the body; `health` is the number the plan's `thresholds` are compared against, and the last three are what the pack made of them), `t.set_health(p, fields)` (a PRECONDITION setter, never a verb: it routes through the damage seam, lands zone-less channels on the plan's `default_zone`, and always re-evaluates), `t.blood_moles(p)`, `t.blood(p) -> {<key> = moles}` (what is in a bloodstream, phase-collapsed — `t.contents` for a body), `t.sprite(p)`, `t.hands(p) -> {[1], [2], active, held}`, `t.worn(p) -> {<equipment id> = item id}` (one key per FILLED slot of the pack's declared equipment roster), `t.stored(p, slot)` (what a worn container holds, in storage order) |
| Tile | `t.composition(x, y)` (retained substrate and installed component identities, plus `resolved_substrate`: the floor the tile stands on, the generated ground's for a tile that names none), `t.conduit_exposed(x, y, conduit)` (whether the composition permits tool access to the declared conduit layer), `t.is_breached(x, y)`, `t.items_at(x, y)`, `t.item_at(x, y, id)`, `t.structure_at(x, y) -> {id, state, sprite, overlays, vars}` (nil for a tile with nothing standing on it; `overlays` is the rest of the stack, bottom first — authored per state or computed by the sim, one list either way, because that is what a crewman sees; `vars` contains only fully-qualified, sight-replicated entity fields, never raw or server-only state), `t.target_at(x, y, id)`, `t.count_items(id)`, `t.door_at(x, y) -> {open, powered, moving, latches = {<latch id> = on}}` (nil with no door there) |
| Atmos | `t.conduit_channels(x, y, conduit)` (authored channel ids), `t.conduit_instance(x, y, conduit, channel)` (stable identity), `t.conduit_law(conduit, kind)` (declared conduction law), `t.conduit_pressure(x, y, instance)`, `t.conduit_temperature(x, y, instance)`, `t.conduit_energy(x, y, instance)`, `t.conduit_gas(x, y, instance)` (raw conduit instance readouts), `t.device_port_pressure(entity, port)`, `t.device_port_temperature(entity, port)`, `t.device_port_energy(entity, port)`, `t.device_port_gas(entity, port)` (explicit device-port readouts), `t.room_pressure(x, y)`, `t.room_temperature(x, y)`, `t.room_energy(x, y)`, `t.room_gas(x, y) -> {<key> = moles}`, `t.room_liquid(x, y) -> {<key> = liters}` (what is LYING on a tile, `t.room_gas`' condensed mirror -- liters, because a puddle is worth reading against the film it levels to; nil off the map), `t.deck(x, y) -> {capacity, temperature, energy}` (the solid mass a room stands on — J/K, K, J; every deck is finite, plating included), `t.wind(x, y) -> east, north` (what the air over a tile is doing, m/s on the map's axes; a wall answers 0, 0). Three PRECONDITION setters stand beside them, never assertions: `t.heat_conduit(x, y, instance, joules)`, `t.foul_room(x, y, gas, moles)` and `t.charge(target, substance, amount, options?)` (gas by kPa into the sealed canister or reservoir on a tile `{x, y}` or named by entity — the only way to reach the ratings a vessel fails at, since no pump on the station gets near them; `options.phase = "liquid"` or `"solid"` puts moles into any vessel) |
| Vessels | `t.vessel(handle)` and `t.vessel_at(x, y [, selector]) -> {pressure_kpa, temp_k, volume_l, headspace_l, sealed, moles, contents = {<key> = {solid, liquid, gas}}}` — the whole reading of anything with an inside (beaker, bloodstream, tank, canister, reservoir), nil for anything else, and the same answer content's `sim.vessel` gets; a phase nothing is standing in is absent rather than zero. The single numbers beside it: `t.contents(handle) -> {<key> = moles}` (phase-collapsed), `t.holder_k(handle)`, `t.holder_kpa(handle)` |
| Sky | `t.environment() -> {id, name, kind, sink_k, insolation, profile}` (where the station was parked this shift, rolled off the mode's roster; `profile` is the rolled environment's declaration, `profile.atmosphere.blend` its outside air; absent when no declared environment was rolled), `t.set_environment{sink_k =, insolation =}` (a PRECONDITION setter — no player moves a station between orbits; the roll it overwrites is renamed `"custom"`), `t.space_radiated()` (NET joules the hull has put into the sky, negative under a star) |
| Power | `t.store_at(x, y) -> {target, id, level, charge_j, capacity_j, charging, fed, on_reserve, unlimited, source, master, gates, delivering}` (the tile's local store, a bridge before a fitting: `charging` is `"idle"`, `"charging"` or `"full"`; `source` only on a fitting's own cell; `master`, `gates` and `delivering` — each class keyed by its id — only on a gated bridge), `t.network_segment(x, y, network, channel) -> {segment, carrying, classes}` (`classes` keyed by load class id), `t.network_feed(x, y, network, class)` (the authored channel feeding that load class), `t.outlet_at(x, y)` (network, channel-keyed LEDs, and feed identity), `t.ports_at(x, y, network) -> {id, energized, channels}` (port readouts keyed by authored channel id, each with its `reserve` flag), `t.lit(x, y)`. One PRECONDITION setter stands beside them: `t.set_store_charge(x, y, level)` (a store's fraction, 0..1 — the only way to put a panel at the rungs of its ladder without waiting out a blackout) |
| Observed | `t.messages(p)`, `t.sounds(p)`, `t.last_ui(p) -> state, pushes`, `t.ui(p)` (parsed), `t.vitals(p) -> {<readout id> = n}` (the last private readout push this client got, keyed by the pack's declared readout ids) |
| Pictures | `t.layers(p, id)` and `t.seen(p)` (what actually reached a viewer, stack and all), `t.overlays(handle) -> {sprite, ...}` (what one thing is wearing above its base picture, bottom first — `t.structure_at`'s `overlays` for anything a handle names, and how a vessel's fill layer is asserted), `t.hud(p) -> {[1], [2]}` and `t.hud_fill(p) -> {[1], [2]}` (the picture and the fill layer each hand's panel row was last TOLD to draw — a held vessel has no tile and no entity delta, so the inventory push is the only place its level exists) |
| Books | `t.matter_totals() -> {moles, energy_j, substances = {<key> = moles}}` — every body of matter there is, added up: every cell, the vented register, the reservoirs and the hull's radiation account, plus every beaker, bottle, canister, reservoir and bloodstream. The one reading here that is not a gauge a crewman could hold, and it exists because an identity spec's claim is that a mole which left one surface ARRIVED at another rather than being made on the way. Read-only, taken on demand, no counter. NEITHER TOTAL IS INVARIANT ACROSS EVERYTHING: a reaction whose product count differs from its reactant count moves `moles`; a reaction with an enthalpy, a thermostat pass and a sunlit hull each move `energy_j`; a dispenser press and a metabolizing liver leave no accumulator behind. A spec asserts one of them over a window where the arithmetic holds, and says which and why (`tests/identity_*_test.luau`). `t.nullified_moles()` is the companion reading: moles the settling sweep has taken off tiles that were left holding less gas than the engine still has an opinion about (the engine's `docs/MATTER-WORLD.md` §3 step 8). It is inside `t.matter_totals` already, and it is exposed on its own because a spec proving a room reached zero has to tell gas that left through a grille from gas that fell under that floor. `t.nullified() -> {<key> = moles}` is the same register by substance, `t.room_gas`'s shape, which is what a per-substance conservation sum needs. |
| Hazard | `t.hazard({<key> = moles}) -> {health, fire, instability, specials}` — the placard a blend earns, the three 0..4 scales and the special words its substances declare (`hazard` in a substance file, the engine's `docs/matter/hazard.md`). Rows fold by substance, so two phases of one are a single contributor. The spec-side spelling of `sim.hazard_summary` |
| Ledger | `t.ledger_rows([event])`, `t.ledger_has(...needles)` |

`t.ledger_rows` hands back rows in the round JSONL's own shape — `tick`,
`event` (snake_case), the event's own fields alongside it, `actor`
(`{kind = "player" | "system" | "script", ...}`), and `pos` where the
sim knew it. The optional argument filters by event name in either
spelling (`"TurfChanged"` or `"turf_changed"`). `t.ledger_has` is the
blunt grep against a Debug flatten, kept for one-line "did this happen
at all" assertions.

Reading is what `t` does; changing the world is what a player does. The
power and plumbing surfaces are queries only — a spec that wants a
severed run cuts it with wirecutters, in somebody's hands.
