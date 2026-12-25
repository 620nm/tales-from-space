# Station interface

The station uses a cooler instrument-panel palette and the shipped sans,
mono and pixel faces. Flat borders, recognizable equipment artwork, clear
headings and operational status supply identity. Sprite art direction and
palettes are [ART.md](ART.md); art references live in
[art-reference](art-reference/README.md) and are evidence for composition.
Production images stay under `assets/` and ship through the asset manifests.

| Skin | Composition |
|---|---|
| Gameplay | translucent communication and control regions over the station; restrained document cards; existing TG inventory frames and 32px artwork |
| Computers | square phosphor screen; device identity above Controls, Programs and Files workspaces; physical controls stay separate from viewer close |
| Staff | BWOINK live canvas and case desk; shared account cards, target inspector and audit ledger |
| Trusted shell/editor | stock engine surfaces; engine documentation owns their styling and interaction |

The body size is 13px, controls 12px, secondary metadata 11px and headings
15px. Headline measurements may be larger. Standard controls have 28px
minimum targets. Pixel faces use native-size multiples. Selected states use
outlines or explicit words; disabled actions retain disclosed explanations.

## Composition contract

`ui/theme/tokens.ts` owns every pack color; `theme/roles.ts` retunes the
engine component kit. Computer roles are scoped under the computer skin.
`theme/kit.ts` owns common control geometry. Other sheets own surface-specific
layout. Pack rules cannot theme trusted recovery or editor controls.

`main.tsx` places communication and controls in separate bounded regions.
Chat history grows within the communication region, shrinking the inspection
stack. Inventory, worn equipment, target and actions share flow on the right.
The body controls expose separate Rest and Stand presses when the observed
body is controllable. Both request voluntary posture; a forced knockdown
still prevents standing. They introduce no additional keyboard binding.
Native item controls reserve the first action pins; long document action lists
expand inside a 240px scrolling region.
Storage and inspection history open as host windows. Their bodies scroll
without consuming the essential control region.

`cameras/watch.ts` gives each server watch its own movable, maximizable window,
including for participants without a body. The `surveillance` lens is silent
and monochrome. The `monitor` lens carries color and local sound. Human eyes
use `organic`, androids use `sensor`. Restrict a body plan or visual effect
to `visible_to = { "organic" }` for human-only visibility. Item actions stay
bound to the inventory shown, including on a controlled device.

`view.ts:screen` roots every window and document: fixed toolbar, one growing
body scroller, optional footer (such as an unavailable-device status bar; active
panels omit a 'Ready' footer), and optional modal overlay. Non-computer document
modals cascade on open, show the entity icon on their titlebar without duplicate
interior titles, and auto-size vertically via `fitContent` up to the default
height cap; vending shelf notices appear directly under the window title.
Independent scrollers are the bounded inspection stack and the host action list.
Nested computer panes retain their own height chain; `window-body` lays out its
screen children as a flex column. `overflow: hidden` clips; it is never a
substitute for a scrolling body.

Numeric setpoints use graded `RangeControl` sliders (`ui/documents/range-dial.ts`)
with unit-aware bookmarks (water freeze/boil, 1 atm), `<<`/`>>` min/max buttons,
and persistent manual numeric input. Specialized pack surfaces include the
handheld gas/matter analyzer `MatterBlock` modal (`ui/documents/analyzer.ts`,
which suppresses the inspect HUD toast while recording inspection history and
preserving pinned examines), substance color swatches on atmospheric filter gas
buttons, the compact single-row power line widget (`LINE N`, directional flow
arrow / `DEAD`, direction buttons, right-floated `RSV` toggle in
`ui/documents/power.ts`), `Compass` direction pickers on RPD and decal-painter
dials (`ui/documents/dials.ts`), and shared embedded Clients/History chrome
(`ui/documents-embedded.ts`).

Each document uses the supplied title/name and shows its unavailable status
footer when not accepting actions. Empty rosters show an empty explanation.
Material and stock shortages explain unavailable presses beside the disclosed
counts. A generic unavailable status does not invent a power, access or
proximity diagnosis that the provider did not disclose.

The computer and file workflow lives in [LAPTOP.md](LAPTOP.md). File workspace
modal ownership, readers and buffering use the engine's
`docs/pack-ui/components.md` and `docs/pack-ui/authoring.md` contracts.

Paper is one flowing sheet: writing continues after the existing ink with the
held tool's font and color. The Write press leaves those marks permanently;
unsubmitted text stays local through ordinary view refreshes. Earlier ink is
selectable but remains outside the editing host. Blank-sheet text is a placeholder.
Drafts render Markdown while typing, deleting and undoing, using the same inert
formatting as committed ink.

Devices declaring reachable control panels open on Controls. Details is the
first workspace tab, to the left of Controls. The device bar keeps the native
Lock/Unlock action and its lock-state icon visible across workspace pages.
Each disclosed endpoint has its own identity, measurements and compact native controls;
the body scrolls vertically. Programs and Files occupy that same body when
selected. A compact program summary remains above it. Details opens the
owner's connection management and fitted parts in the body. An empty or
locked reach never invents devices, counts or a diagnosis. Plain file
workspaces open on Files. Workspace selection belongs to the open document
generation; native providers retain authority over every device operation.

## Staff workspaces and contact

`ui/staff/` is a separately declared staff package; its slot depends on
`state.staff`. Ordinary HUD updates do not rerun it. The ordinary package owns
`ui/contact/` and receives only that player's contact projection. [STAFF.md](STAFF.md)
owns the workflows and acceptance checks; the engine's `docs/STAFF.md` owns
authority and durable records. The themes live in `ui/theme/staff.ts` and
`ui/theme/contact.ts`.

## Round preparation and OOC

The gameplay package reads the engine projections `state.round` and
`state.preparation`. During `preparing`, it presents the character name, ranked
roles (`draft.choices.ranked`), explicit fallback choice
(`draft.choices.fallback`), ready control, countdown, cohort counts and server
issue. It keeps gameplay controls closed until admission. A body is not
required to edit the draft, ready or use OOC. The trusted operator controls are
owned by the engine shell and described in the engine's `docs/ui/rounds.md`.

The package emits typed semantic actions:

```text
{ kind: "character_draft", round, revision, draft }
{ kind: "ready", round, revision, ready }
{ kind: "ooc", text }
```

Each draft or ready action echoes the currently disclosed round and revision;
the engine validates both again. OOC is available in every phase and appears
in the log with `kind = "ooc"`, an opaque display name and the sanitized player
text. Role labels and fallback id come from the pack's `crew` participant
document (`content/lib/crew/join_board.luau`), which also drives late join once
`playing` begins (`{ kind: "document", act: "join", payload: { value: role } }`,
re-pressing once if a live count refresh advances the document generation); a
bodiless playing session with no `crew` document sees a keyed waiting card,
unless it has a lost body's last `vitals`: then it looks on undisturbed.
The package keeps the accepted draft (`version: 2`, migrating v1 `{ ranked_jobs,
fallback }` records on restore) in its own device record and offers it back only
while the server draft is untouched (revision 0), once per round with bounded
retries; the server draft always wins. A record fault shows a notice and blocks
nothing. The engine's `docs/pack-ui/package-record.md` owns that storage boundary.

The character name field keeps its local text while the server publishes
ordinary round updates. It emits one complete `character_draft` on the native
input change (when the field loses focus) or when the player presses Enter;
typing pauses never submit a partial name. The accepted action then waits for
the authoritative pending/revision snapshot before setup becomes editable
again. While the trusted client discloses `preparationCanQueue`, role controls
and Ready remain available for one follow-up click behind the name save.

## Authoring boundaries

Every player-visible sentence names a catalog key; [WORDS.md](WORDS.md) owns
the grammar. Inline style is placement only: position, edges, dimensions,
grid tracks/cells and a named motion reference. Data colors use an explicit `theme-lint:
allow` annotation. Every other look is a class in its theme sheet.

The engine kit class vocabulary is reserved. Pack classes are grouped by
surface: `hud-*`, inventory/body classes and matter `m*` in `theme/hud.ts`;
`inspect-*`, chat and reader classes in `theme/surfaces.ts`; `doc-*`, `mod-*`,
`action-*` and `window-*` in `theme/documents.ts`; `workspace-*`, `computer-*`
and `desktop-*` in `theme/workspace.ts` and `theme/device-workspace.ts`; `hover-*`, `mouse-*` and `overlay`
in `theme/overlay.ts`. Common fields and text roles live in `theme/kit.ts`.

Interactive IDs survive restyling. Pack fixtures exercise the registered
commands for `doc/<id>/<gen>/…`, `hand/…`, `equipment/…`, `chat` and `lobby`.
Native providers validate actions. UI guests own only local presentation.

## Acceptance loop

[surface/state acceptance](ui/surfaces-acceptance.md) lists required states.
Fixtures under `ui/fixtures/` use disclosed provider data, bounded input steps
and result assertions. No fixture writes private guest state. Minimum
usable viewport is 1024×768; regular and wide checks use 1366×768 and 1600×1000.

From the engine checkout with `LUNATIC_PACK` set to this pack, built engine
tools and the pack's atlas baked under `target/web`:

```sh
cargo run -q -p xtask -- build-ui --pack "$LUNATIC_PACK" --web "$LUNATIC_PACK/target/web"
cargo run -p lunatic-gui --features shots --bin ui_shot -- \
  "$LUNATIC_PACK/ui/fixtures/<fixture>.json" --out <dir> --web "$LUNATIC_PACK/target/web"
```

`build-ui` compiles `ui/` in Rust (no node) and refuses a declared font the
bake has not published. UI edits rebuild only the package; sprite composites
use the baked atlas, so rebaking artwork does not require recompiling the
engine. `ui_shot` draws a fixture, or every fixture under a directory, in the
GPUI client with no browser and writes its image, geometry and tree to
`--out`; `--steps` also keeps one frame after each input step. Pack-art shots
require a baked delivered atlas; synthetic engine assets verify mechanism only.
The `ui-shots` gate draws every ordinary and staff fixture and compares its
boxes and text lines with the GPUI recordings under each fixture root's
`baselines/`; a missing or incomplete geometry pair, an orphaned recording or
a geometry difference fails. Record a reviewed render by copying its PNG,
`.rects.json` and `.lines.json` there. Pictures are review artifacts, never a
pixel comparison. The engine's `docs/pack-ui/lab.md` owns fixture syntax and
its `docs/pack-ui/windowless-shots.md` the `ui_shot` contract.

From this checkout, `node tools/test.mjs <engine>` checks theme rules,
localization, fixture metadata and pack logic. After each audience's native
shots, `ui-shots` checks the initial primary and awake addon trees against
their own packages' styles and fonts.
