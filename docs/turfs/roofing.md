# Roofing

What a ceiling is made of, seen from above. Which levels and roof caps seal a
room is `docs/turfs/levels.md`.

`roof_membrane` is a deck of its own beside `station_base`. It bears a walker,
receives the station field, seals the room below and sheds snow, which would
hide it. Conduits run on it. Nothing else is fastened to it: a fixture's build
rule asks for `station_base` by name, and a loose one is not bolted down
(`content/lib/anchorable.luau`), so a station base is laid over the roofing
first (one floor tile, 1.5 s). The roofing stays underneath, and taking the base
up again opens no hole. The presets follow the same rule. A floor or a wall goes
on top of roofing. A hole, a grating, a pane and natural ground replace it. The
map editor does not refuse a fixture placed straight on roofing.

It draws as dark strips two tiles wide and six long, each strip a shade of its
own, picked by position (the engine's `docs/looks/patterns.md`). A
patched tile falls back into the pattern.

`roof_parapet` is a low wall on one edge of a tile (`shape = "face"`). Its
occupancy, `low_rail`, stops a walker; air, sight, shots, throws, sprays and
blasts pass over. Neighboring edges join into one wall with corners, and a run
ends in an orange cap at an opening (the engine's `docs/construction/faces.md`
§Joined edges). Two decals finish a roof and go on roofing alone:
`roof_flashing` along an open edge, aimed at it, and `roof_patch`. A station
base laid over a roof covers both.

Roofing and the parapet come from the map or the editor. Building either in play
is not implemented.

The art is first-party. `tools/art/roof/import.lua` builds the files in
`assets/originals/art/turf/` from its drawn sources, and
`assets/sprites/95-originals.ron` names them. `tests/maps/rooftop.ron` lays out
every piece; the spec is `tests/construction/roofing_test.luau`.
