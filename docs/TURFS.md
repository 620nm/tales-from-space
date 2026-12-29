# Decks and infrastructure

`content/compositions.luau` declares the visual tree, substrate and installed
components, cover controls, conduit channels, and composition presets.
Maps retain an optional authored substrate and an ordered installed component
list. An omitted substrate stands on the generated ground under it, if any
(`docs/turfs/ground.md`), and is otherwise open. Installing or
removing deck components preserves that choice and the independently authored
outdoor flag.

Tiled flooring consists of station base and opaque removable floor tiles.
Grid flooring uses the same base with a transparent protective cover. Each
cover independently controls power and pipe disclosure and tool access. A
closed grid permits seeing and examining the runs beneath it, but prevents
tooling or installing them. Removing either cover leaves the base and opens
access. Reinforcement has the same physical properties in its closed and open
cover states. The four glass floors (`glass_floor_controls`) keep power cables
and pipes both visible and accessible for installation and tooling without
prying the pane, while grilles and glazing panes (`grille`, `window_pane`
variants) live as `cover` and `glazing` components (`glazing_controls` keeps
subfloor/grille visible while blocking direct access through the pane). Bare
space, ground, rock floor, ice sheet, and station base have no cover controls.

The shuttle floors (`titanium_blue`, and `titanium_white` for roofs) use the
standard opaque cover controls. `hull_plate` is `reinforcement` for a roof. The hull (`titanium_wall`) seals like a wall,
is cut like one and joins neighboring titanium walls. Regular `wall` and `reinforced_wall` smooth with each other and join `titanium_wall` one-way. All three sit on station base. See the
[BoxStation shuttle](../README.md#boxstation-cargo-shuttle) for placement.

The tiled and reinforced floor presets each ship an `, Exposed` variant that
is the same preset with the power and pipe controls opened; the palette folds
each under its base, and `dark_floor` (dark tiled floor) folds under `floor`
alongside ordinary tiled flooring. Exposed tiled floor, dark tiled floor, and
exposed reinforcement all keep their own sprites with the runs over them.
Either open conduit control moves the whole cover artwork below infrastructure;
each conduit retains its independent disclosure and access policy. Grid covers
keep their original draw layer in every control state.

Removing bare base with a welder exposes the retained substrate. The action
uses the existing four-second, two-fuel welding step and returns no material.
An unsupported final conduit placement rejects the operation. Installing a
new supported component never exposes an intermediate unsupported state.

Lattice and catwalk supply support without sealing the substrate; overhead
enclosure comes from a level above or the map's top-plane `roof` cap
(`docs/turfs/levels.md`). Catwalk
support is integrated. A power cable requires supporting ground, station base,
catwalk, or glass floor; lattice alone does not permit it. Explicit catwalk
removal takes out power cables that lose support, including the whole
[vertical fitting](POWER.md#between-levels) when a cable belongs to one.
Ordinary pipes remain installed. Piping fixtures fasten
onto station base or catwalk, refuse bare lattice or open space, and remain
installed if the catwalk beneath them is removed. Lattice and catwalk smooth
with each other and flow into adjacent floor and base tiles, joining them by
component though those tiles smooth nothing back.

The power conduit declares three channels and the pipe conduit five. Their
channel identities, preferences, kind connectivity, paints (defaulting L1–L5
to `cyan`, `red`, `white`, `blue`, `dark`), and shape artwork are content data.
Radiator pipe fits channels two through four, joins its own kind, and scales
its heat-exchange coefficient from `0.1` in dry air to `0.7` at `0.10 m³`
(100 L) of tile liquid (`content/lib/thermal.luau`). Pipe paints preserve the
existing same-color and omni connectivity rules. Maps and exports store
authored conduit identities.

A Spine or Hatch has one click target for the housing, live conduits and
hardware. On exposed station base, click the fitting with a floor tile to
run the usual half-second plating step. The new floor hides every part,
including the overhang. Pry off the floor with a crowbar to expose the same
eight runs. Rods use the base's reinforcement step through the same target.

Thermal profiles retain the existing capacities, conductivities, and
emissivities. The last installed component declaring a profile supplies it;
otherwise the substrate does. Substrate vacuum boundaries are independent of
support, horizontal gas blocking, and outdoor forcing. Station base seals the
boundary; an exposed space substrate remains a boundary below a catwalk.

Levels (rock, rock floor, open sky, glass floors, stairs, seeing down) are
`docs/turfs/levels.md`; roofing, parapets and what may stand on them are
`docs/turfs/roofing.md`; generated ground, cliffs, boulders and plants are
`docs/turfs/ground.md`.

## Gravity and handholds

Station base and walls receive the station gravity field. Uncovered space,
lattice, and catwalk do not. Terrestrial environments have gravity everywhere,
including authored vacuum tiles; an explicit microgravity space environment
disables gravity throughout. The station field is assumed enabled until
generator control is implemented. A bare Open tile has no weight of its own: it
borrows the deck below it, so a body over a hole in a room with weight falls, and
a gravity battery's field runs up and down through such holes to the decks they
join (the engine's `docs/netcode/gravity.md`).

In zero gravity, a conscious body can brace against a wall, lattice, catwalk, or
anchored blocking object on its tile or any of its eight neighbors, on its own
level (`content/lib/brace.luau`, the mode's `move.brace`). It cannot push off an
anchored object it is stepping into. A bare floor supplies no handhold, and a
corpse, crit or sleeper grips nothing. Pushing off a movable blocking object
sends that object oppositely.
Structural support, handholds, gravity reception, and atmosphere sealing are
independent composition properties.

## Decals

`content/compositions.luau` declares twelve crew floor decals (plus the
script-only `blood` wound splatter and the map-only `hull_*` roof livery) on a `decal` visual layer between the deck
and everything lying on it. A trim decal names no shape: it names one sprite
per seam piece, and the seam is derived from which neighboring tiles hold the
same decal in the same color. A mark decal names one sprite per facing, or one
sprite and no facing at all. Decals paint onto station base, floor tiles,
dark floor (`dark_floor`), white titanium and reinforcement; gratings and
walls are not decks.

`content/lib/decal_paints.luau` owns the twelve paints and their order. Trim and
tiling are grayscale art tinted at runtime and drawn at opacity 110; hazard
stripes and painted marks carry their own colors and take no paint. The map and
the editor may name a raw `#RRGGBB`; an in-game tool may not.

A decal belongs to the deck component under it and goes with it: prying the
floor takes the paint. Decals are cosmetic and never cleanable — space cleaner
and the mop are for spills, and paint that is supposed to be there is not a
spill.

`content/items/tools/decal_painter.luau` is how a crewman lays one down: three
dials (decal, paint, facing), free and unlimited, palette only. Its counterpart
`decal_eraser.luau` takes one back off, newest first, and is the only thing that
removes a decal from a deck that still exists. Both are stocked by the tool
vendor (`tests/vendor/tool_vendor_test.luau`); `tests/decals/` covers their use.

## Residue

A blast leaves three things that are not decals: shards where pellets
landed and cloudy fallout over the blast area, both engine residue as
counts on tiles (the engine's `docs/physics/residue.md`), and ash, which
is ordinary solid matter a mop scrapes into its head
(`docs/janitorial/mop.md`). `content/residue_appearances.luau` dresses the
two kinds `content/lib/residue_kinds.luau` declares, drawn on the
`residue` layer between paint and spills as one composite — a part
per resting kind, messier as each cakes. Residue is never pickable and
never covered by the eraser; every mop stroke sweeps its tile's every
kind as the stroke's silent half, whether or not the head lifts anything.
