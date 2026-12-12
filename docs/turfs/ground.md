# Ground

The generated ground a map's tiles stand on, and what lies on it; decks and
covers are `docs/TURFS.md`.

A tile's ground material is a blend it names on its own substrate
(`substrate: Named("ground"), material: Named("sand_ground")`) or the block
under it; a blank tile names none, its column's ground hint does (the
engine's docs/mapping/format.md §Ground). A ground environment's `ground`
(`content/environments/`) generates blocks under the map, `surface` atop each
column over `deep` `basalt_ground`: `sheet_ice` for `cold_outdoors`,
`soil_ground` for `warm_outdoors`, `basalt_ground` for the rest.

Roles: a hint names a role, never a world's rock. The engine's `surface` and
`deep` and the pack's `rock` (`content/rosters/ground_roles.luau`, bedrock
for a ridge or outcrop column) are filled by every ground environment:
`rock` is `silica_ground` in `warm_outdoors`, `basalt_ground` elsewhere. A
map naming a role an environment leaves unfilled is refused there. The
editor draws a `rock` column with `terrain_silicate_rough_flat_1`
(`content/editor.luau` `ground_roles`). A blank tile over a block stands
on its blend's terrain `floor` and shows its face; with no ground (space) a
blank tile is open onto the beyond. Blends `silica_ground`, `basalt_ground`,
`sand_ground` and `soil_ground` are each one solid at its real bulk density.
`content/terrain.luau` gives them one profile, `bare_ground`, whose
`ground_shell` look (`content/matter_appearances.luau`) draws on the
`ground_face` layer: over the substrate, under cover, decals, residue and
matter. A plated tile draws none. `sheet_ice` has its own profile: it
stands on the `ice_floor` floor and its face is the `ice_shell` look, the
smooth ice sheet, whose translucent skirt shows that floor 0.7 darker at a
shell's edge. A profile without `face_tint` takes its material's color, so
ice, basalt and soil read apart; only a sea's bed is tinted sand.
`warm_outdoors` and `mars_surface` have `sink_k` equal to
`surface_temperature_k`, so dry ground sleeps; no mode rolls `mars_surface`
yet. Specs: `tests/matter_look/ground_face_test.luau`,
`tests/matter_look/environment_ground_test.luau`,
`tests/terrain/ice_sheet_test.luau`.

Blending: `content/terrain.luau` `blending` orders the grounds (the engine's
docs/content-schema/terrain.md §Blending). Where two meet, the higher keeps
its edge and draws it over the lower's face, which runs flat to the seam:
`sand_ground`, `dug_sand`, `soil_ground`, `sheet_ice`, `silica_ground`,
`basalt_ground`, `ice_bedrock`, highest first. The seas are unlisted, so a
seabed lies under every land ground and a shore draws the land's edge over
it. Covers blend by `looks`: grass draws over moss. A wall or deck hides the
ground under it, and the ground beside it runs flat to it. A step or a
raised block keeps a hard edge. Spec: `tests/matter_look/ground_face_test.luau`
(`tests/maps/ground_blend.ron`).

Height: a column's ground `height` hint moves its surface between levels.
Height 1 raises a full block onto level 0, a ridge no body walks into; -1
opens level -1 down to the generated level, a room cut into rock. Spec:
`tests/terrain/ground_height_test.luau`. The shipped sampler
(`maps/terrain_sampler.ron`, written by `tools/maps/terrain-sampler.mjs`)
shows both, its ridge hinted `rock`, over a level -1 of generated rock.

Steps: `content/terrain.luau` `steps` declares `half`, a block half a tile
high that a map lays with a solid override (`Step("half")`). It is a floor,
not a wall: air, sight and shots pass it. A body walks along it and down off
it freely, as on tg's `climb_walkable` table tops, but a walk up onto it is
vetoed (`content/bodies/human.luau` `move.cross`) and becomes a 2 s climb
(`content/lib/climbing.luau`, tg `climbable.dm:13`). Only a crossing on one
level is judged: a stair or a level move lands on a step freely, and a body
standing on a crate or rack steps across onto a ledge. A pull, a shove or
the wind carries a body up (an external move runs no `move.cross`). A body on it draws 12 px up, tg's table elevation
(`tables_racks.dm:110`).

A swimmer in at least 1.2 m of standing liquid can climb out by moving
toward an adjacent solid ledge. With clearance and an open landing, a ledge
at most 1 m above the liquid surface takes the same 2 s climb. Moving away
interrupts the wait. A ceiling, an excessive rise, or an obstruction gets
its own refusal hint. The engine rechecks the original contact and current
conditions when the climb completes (its `docs/sim/support-movement.md`).

A cliff (tg `/turf/open/cliff`) is a band of `half` steps on blank tiles,
`StepOf("half", Blend("silica_ground"))` or of any rock blend: its face is
the step's `cliff_shell` look, the stepped escarpment, tinted by the rock
and joined to cliff of the same tint. tg's is dense (`cliff.dm:5`) and has
no climb; here it is climbed, and a throw flies over it as tg's does
(`cliff.dm:79`). A cliff higher than a step is a raised column (`height`)
fronted by steps. Mining it is not implemented. Specs:
`tests/terrain/cliff_test.luau`, `tests/terrain/sampler_map_test.luau`.

A boulder, `outcrop` (tg `/obj/structure/flora/rock`, `flora.dm:1027-1041`), is
a dense, bolted structure that sight passes; `outcrop.cluster` is its
fieldstone-cluster art. The art is grayscale under a `color` that defaults to
basalt's and a map may override. Both sit in the `natural` section (`Natural`,
category `natural`). Mining one is not implemented. Spec: `tests/terrain/cliff_test.luau`.

Plants are covers: cell matter over the ground, never ground and never air.
A map's ground hint names a cover (`cover: Some("grass")`) per column, and
install lays it on the column's surface tile beside the environment's air:
`content/terrain.luau` `covers` holds `grass` (0.3 kg/m²) and `moss`
(0.2 kg/m²), a liter-thin coat of `content/substances/plants/` drawn by the
`grass` and `moss` looks. A flame latches a plant tile like any fuel
(`content/lib/ignition.luau`); `grass_fire` and `moss_fire` burn the coat to
CO2, steam and ash, and the fire spreads tile to tile until the ground is
bare. Spec: `tests/terrain/meadow_fire_test.luau`.
