# Station editor declarations

`content/editor.luau` configures the one editor surface using the engine's
`docs/mapping/editor-declarations.md` declarative schema, with headings, row
labels, view names and sample descriptions localized in `locale/en.json`.

## Palette layout, views and programs

`palette_layout` declares ten rail sections in order (`lunatic/tfs:editor.section.*`),
each with an atlas `icon`, ordered `categories`, and optional relevance hints:

| Section | Icon | Relevance hints | Role |
|---|---|---|---|
| `build` | `wall-0` | bands `open_air`, `terrain` | floors, walls, windows, doors, frames, stairs |
| `natural` | `terrain_silicate_rough_flat_1` | bands `subterrain`, `terrain` | ground brushes, terrain presets, boulders (`outcrop`) |
| `piping` | `vent_off` | lenses `subfloor`, `blend` | pipes, blends, air controls, room/drainage/inline fixtures, vessels |
| `power` | `apc` | lenses `subfloor`, `device_links` | power cables/hubs, distribution, generation, network hubs |
| `machines` | `chem_dispenser` | — | medical fixtures, process plants, computers, vendors, comms |
| `furniture` | `locker` | — | tables, racks, seating, beds, lockers, crates, freezers |
| `equipment` | `toolbox` | — | ID cards, portable electronics, tools, wearables, fittings, power cells & machine components |
| `mobs` | `android` | — | assembled robotic shells and creatures (`robotics`, `mobs`) |
| `markers` | `marker_player_spawn` | — | spawn markers (`spawns`) |
| `decor` | `nfpa_704_placard` | — | decals, signs, posters, lighting |

`palette_layout.homes` files built-in sources that name no `section`:
`compositions` → `build`, `terrain` → `natural`, `matter_blends` → `piping`,
`conduits` → `power`, `decals` → `decor`, `structures` → `build`,
`machines` → `machines`, `items` → `equipment`, and `mobs` → `mobs`.
`conduit_sections` routes `power` → `power` and `pipe` → `piping`.
`composed_tools` is empty.

`views` declares four Strata presets (`lunatic/tfs:editor.view.*`):
- `piping`: `subfloor` lens, shows `pipe` conduits, dims `placed` and `decals`.
- `power`: `subfloor` lens, shows `power` conduits, dims `placed` and `decals`.
- `links`: `device_links` lens, dims `decals` and `item`.
- `atmosphere`: `blend` lens, dims `placed` and `decals`.

`programs.slots` supplies guest trial environments and variable reference docs
(`lunatic/tfs:editor.program.*`) for four declared program slots.
- `alarm` offers `hazard`, `warning`, and `clear` samples with docs for `event`,
  `readings`, and `limits` (see [firelocks](scripting/reference-files.md#air-alarms-and-firelocks)).
- `controller` offers five trial samples (`boot`, `button`, `barriers`,
  `door_closed`, `service_reply`) and env docs for `event`, `devices`,
  `directory`, and `mem` (`docs/scripting/controllers.md`).
- `carry` offers three radio relay samples (`common`, `engineering`, `relay_hop`) and
  env docs for `content`, `channel`, `source`, `pass`, and `mem`
  (`content/lib/radio_relay.luau`).
- `firelock` offers `hazard`, `clear` and `unknown` trials. The two sides have
  independent reports and memory. The [guest contract](scripting/controllers.md#firelock-programs)
  describes the card and machine stores and the replaceable `firelock.disl`.

`tools/test-editor-sections.mjs` pins the ten sections, `homes` (including
`mobs`), `conduit_sections`, staple section assignments (including `mob:android_shell`),
four `views`, all four `programs.slots`, and zero `misc` prototypes.

## Prototype metadata and previews

Prototype entries in `content/editor.luau` declare `keywords` (lowercase search
terms served on the roster row), `summary` (compact inspector summary keys), and
`properties` rows whose `group` (`lunatic/tfs:editor.group.*`) groups inspector
rows under localized headings alongside `lunatic/tfs:editor.prop.*` labels.

Prototype `previews` are ordered rules: the first matching `when` selects a
bottom-to-top `layers` stack. Conditions read placement properties over the
roster's defaults, including variant defaults. Airlock previews cover public,
engineering and interior paint, glass, open position and bolts (open rules
precede bolted rules so open leaves draw no bolt lamp). Window door previews
(`windoor`, `windoor_secure`) cover left/right hand, open/closed leaf and all
four edge facings, and directional window previews (`window`,
`window_reinforced`, `window_lead`, `window_reinforced_lead`) cover all four
edge facings. Glass and heavy firelocks preview both positions, as do
`firelock_edge` and `shutters` in each facing. Live power and motion are
simulation state, owned by the runtime structures under `content/structures/access/`.

Palette `variant_of` folding groups `windoor_secure` under `windoor`, the
directional windows under `window`, `power_cell.tier_2..5` under `power_cell`,
glazed grilles under `grille`, `firelock.heavy` under `firelock`,
`reinforced_wall` under `wall`, and glass-floor variants under `glass_floor`.
`life_support_power_unit` exposes a `cell` choice row (empty or
`power_cell`..`tier_5`), while `vent.layer3` and `air_scrubber.layer3` offer
single-line Layer 3 variants beside the default Layer 4 / Layer 2 fixtures.

`android_shell` (`kind = "mob"`, `content/mobs/android_shell.luau`) files under
`mobs` / `robotics` with `summary = { "id" }`; mob entries admit `section`,
`category`, `keywords`, `variant_of`, `summary` (`id`), and unconditional
`previews`, refusing `mirror`, `state`, `properties`, `defaults`, and `presets`.

To add a preview for another structure, add its `kind` and `id` to `prototypes`
with specific combinations before broader fallbacks:

```json
{"when": {"paint": "engineering_glass", "open": true}, "layers": ["door_eng_glass_open"]}
```

Use `state` for named states and `direction` for facing. Keep sprite names
aligned with the runtime prototype and run `node tools/test-editor-previews.mjs`.
`lattice` and `catwalk` are composition presets (`content/compositions.luau`),
not manifest prototypes: the palette offers them as turf, the roster supplies
their art, and no `prototypes` entry admits them to placement checks.

## Levels and natural wall faces

A new level is blank: its tiles stand on the environment's generated ground
(`docs/turfs/ground.md`) or open onto the level below. `content/editor.luau`
declares no level fills; `tools/test-editor-previews.mjs` pins that.

`content/editor.luau` enables the five native lenses (`surface`, `subfloor`,
`ceiling`, `blend`, `device_links`), putting **Ceiling** in the deck `Tab`
cycle (**Surface → Subfloor → Ceiling**; the engine's
`docs/mapping/editor-levels.md`). Under **Ceiling**, the current level stays
visible as context, unsealed tiles dim so roof gaps stand out, and composition
strokes edit the plane directly above — level `z + 1` when one exists, or the
map's top-plane `roof` cap slab on the highest level (using the same plating,
floor, glass-floor, and rock compositions; `docs/turfs/levels.md`). `Add level`
promotes any non-empty `roof` cap into the new top level's `rows` and clears
`roof`; removing the top level demotes its composition grid back into `roof`.

The `rock` component in `content/compositions.luau` declares
`material_face = "wall"` so natural full-height walls take a material-driven
47-junction strip instead of one fixed mineral tile. Resolution layers three
pack declarations (`content/matter_appearances.luau` defines all three opaque
neutral-grayscale wall shells on visual layer `cover`; art contract in
`docs/art-reference/terrestrial-asset-guide.md`):
- Pack default: `wall_face = "rock_wall_shell"` in `content/terrain.luau`,
  tinted by the tile's ground material color.
- Terrain profile override: `sheet_ice`, `ice_ground`, and `hydrocarbon_sea` in
  `content/terrain.luau` set `wall_face = "ice_wall_shell"` and
  `wall_face_tint = "#D4EFF7"`. The slurry sea uses `face_tint = "#2B201F"`
  on the seabed alone.
- Blend override: `content/blends/sand_ground.luau` sets
  `terrain.wall_face = "sandstone_wall_shell"` and `wall_face_tint = "#D9C48F"`.

## Air in the editor

A turf brush auto-paints air as well as substrate: painting an indoor holds-air
composition (floor, plating) over a blank tile fill-if-blanks it with the
breathable pack default `breathable_air` (`content/blends/breathable_air.luau`,
`default = true`, 21/79 at 293.15 K), so fresh indoor turf opens breathable
with an explicit entry rather than by inheritance. Blank is the only thing a
turf stroke fills: painting floor over a painted tile keeps its entry, while a
`wall`, `reinforced_wall` or bare `space` stroke clears the entry outright
(`seat_default_air` in the engine's `doc/placed.rs`) — a wall holds no cell and
Space is boundary vacuum, so the claim cannot legally stay. The engine's
`docs/map-properties/blends.md` owns the lens and `docs/atmos/blends.md` owns
what an unpainted tile opens holding.

The Matter Blend lens (Q, `blend`) tints every tile that holds a cell, over a
dimmed station: painted floor its id-hashed hue with alpha by gas moles,
unpainted floor the default's faint blue, rowless blends and `Space` near-black
vacuum. Walls read as nothing — a gas-blocking tile opens with no cell, so the
lens leaves the dimmed station showing and a sealed room's atmosphere reads from
its floors alone.

In the `piping` section's `atmospheres` category, temperature variants fold
under their base: `refrigerated_air` — the same 21/79 mixture held at 259.15 K —
is offered under the breathable default's foldout rather than as a lone swatch,
so a walk-in is one gesture from the room it chills (roster `variant_of`).

An entry is an explicit override: `painted: [(x, y, id)]` replaces inheritance
for that tile, and the eraser (unpainted swatch, right button, Delete) removes
the entry to restore it. Explicit `breathable_air` breathes like unpainted but
is map data: it survives a default change and counts in `tiles_with`. A
placement `blend` likewise replaces prototype contents (precedence placement,
variant, base); a canister ships empty and its
`{ "blend": "canister_air", "open": true }` is per-map authorship
(`content/structures/atmos/canister.luau`).

Map atmosphere is the eraser: clearing an entry restores inherit, which
enclosed is the pack default, exposed to open sky is the map's fixed
`environment.atmosphere_blend` or the selected profile's ambient, and on Space
is boundary vacuum. The environment panel offers `Game chooses` or one fixed
recipe, and renaming a blend updates the saved reference (the engine's
`docs/mapping/environment.md`). There is no inherit swatch to paint — the
eraser is the inherit: clear the entry and the tile breathes whatever its
derived exposure inherits.

## Decals in the editor

The Decal brush (under `decor`) paints one of the roster's decals onto a tile;
seam pieces derive from neighbors, so rooms trim without choosing corners. The
palette drawer offers the thirteen paints of `content/lib/colors/paints.luau` in
`defaults` order, then the rest, plus a free color widget (`decal_colors.free.map`
is true). An in-game painter has no free widget (`free.play` is false) and raw
colors from scripts are refused. Right-click or erase removes the decal; decals
are pickable in the editor and not in play.

## Map markers

`player_spawn` and `threat_spawn` are structures in the `markers` section
(`Markers`, category `spawns`). They use `clone` and ordinary placement tools so
copy, paste, move and undo preserve their properties. Their marker icons live in
`assets/originals/art/markers/`; the runtime structures are invisible in play.

`player_spawn` exposes `weight`, `jobs`, `roles`, `fallback` and `arrivals`; `threat_spawn`
exposes `weight`. Number rows run from `0` through `1,000,000`; words rows are
comma-separated filters defaulting to empty. These defaults match
`content/structures/spawns/player_spawn.luau` and
`content/structures/spawns/threat_spawn.luau`. Runtime selection and validation
live in [`MAP-MARKERS.md`](MAP-MARKERS.md).
