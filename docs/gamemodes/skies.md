# Skies

*How each mode rolls the round's environment profile, and how a map's physical preferences constrain it. The mode split is [Game modes](../GAMEMODES.md).*

`rules.environment.rolls` names profiles from `content/environments/`. Selection
happens before geometry, on the round's seeded RNG; the map's physical
preferences and `needs` decide which entries are eligible.

| Mode | Ground fallback | Otherwise |
|---|---|---|
| `space_station` | `cold_outdoors` 1, `warm_outdoors` 1, `cryo_hydrocarbon` 1e-9 | `dead_space` 4, `orbit` 3, `sunward` 1, `microgravity` 1 |
| `free_build` | `cold_outdoors` 1, `warm_outdoors` 1, `cryo_hydrocarbon` 1 | `dead_space` 1, `microgravity` 1 |

The space profiles use layered star backdrops delivered through `delivery.ron`
(no atlas cells): `dead_space`, `orbit`, and `microgravity` select
`space_backdrop` (`layer1` Over `0.6`, `layer2` Add `1.0`, `layer3` Add `1.4`),
while `sunward` selects `space_gas_backdrop` (adding orange `space_gas` Over
`2.0` between `layer2` and `layer3`). `menu_background` pins `space_backdrop`
at drift `(-0.5, 0.0)` tiles/s for the title screen, and the lobby and
preparation shells render the same backdrop. `orbit` and
`sunward` retain standard gravity (`9.80665` m/s²); `dead_space` and
`microgravity` have zero gravity and the same cold vacuum. Under `dead_space`
weight comes only from a running gravity battery
(`content/structures/power/grav_smes.luau`). `microgravity` has weight one in
both modes, so it is available whenever the map leaves gravity unconstrained.

A roll entry is eligible when its profile `meets` every need the map lists
(`content/rosters/needs.luau` declares them; the five ground profiles meet
`gravity`) and satisfies the map's saved physical preferences. The ground
profiles are `fallback = true` entries, considered only when no space entry is
eligible: a map with `kind: Exact(terrestrial)` or `needs: ["gravity"]` stands
on ground, and one pinning `surface_temperature_k: Exact(293.15)`,
`Exact(259.15)` or `Exact(200.0)` picks the warm, cold or cryo-hydrocarbon
world. The station's tiny weight for the last keeps it to maps that ask. If no candidate survives, the map is
rejected before the round starts.

`maps/` holds `belt_yard.ron`, `cargo_box.ron`, `closet_cut_test.ron`, `shuttle_yard.ron` and `terrain_sampler.ron`; focused fixtures under `tests/maps/` author their own physical preferences. A new map omits `environment` by
default, leaving them unconstrained so the mode may choose microgravity.

An optional `atmosphere_blend: Some("map_air")` instead fixes the ambient recipe.
The map's own blend definition takes precedence over a pack blend with the same
ID. The game chooses an atmospheric profile for the remaining conditions and
keeps the authored composition and air temperature. Without a fixed blend,
`atmosphere: Exact(true)` requires air and lets the game choose its mix:
`cold_outdoors` supplies `refrigerated_air`, `warm_outdoors` supplies
`breathable_air`, and `cryo_hydrocarbon` supplies `cryo_air` above level −1
and `cryo_low_air` at level −1 and below. Outdoor initial air and unlimited
ambient exchange use the chosen or authored recipe. Painted initial air remains
a tile-specific choice.

On the ground and aloft, `cryo_hydrocarbon` has standard gravity, a 200 K
surface and a 200 K heat sink. Both air blends start at 200 K and 150 kPa.
Methane contributes 7.5 kPa above the basins and 15 kPa in them. Both
contain 0.2 kPa of toxic HCN vapor, with nitrogen making up the balance.
Pale-blue `hcn_snow` falls from the upper air into the basins. At 200 K the
HCN sublimation pressure is 0.20844 kPa, so a little frost can sublime.
The sky contains no oxygen. A breach drives the higher-pressure outside
air into a standard cabin. Wear an EVA suit and breathe through a mask
with the oxygen tank open before cycling out.

## Aloft

A ship over a planet flies on a map of its own. Each ground profile names the
sky for it as its `aloft` variant, `<id>_aloft`, and its `climb` gives that sky
to every map laid over the ground, at any height (the engine's
`docs/gamemodes/environment.md` "Variants"). Ask for it at install with
`environment = { like = <the ground map>, variant = "aloft" }`.
A space profile is its own `aloft`, so the call is the same everywhere.

An aloft sky has the ground's gravity, air and temperatures, and lays no ground.
It is open below, so what goes overboard reaches the edge of its map
(`map.edge`, boundary `below`), and its sides are open on every level. It stays
`terrestrial`: a `space` profile would give weight only to what stands on a
deck, and what goes overboard would hang there. No mode rolls one.

The picture behind it is layered `space_backdrop`, stars on every world, until there is
one with clouds. The profile cannot move it: whoever flies the ship calls
`sim.maps.set_drift`. A ship's map needs more blank tiles round the hull than
the seven a crewman sees (`[view] radius` in `mod.toml`), or the crew see its
edge.
