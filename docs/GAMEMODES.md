# Game modes

*Which modes this pack declares, what each one changes, and the shift the two of
them share. The mechanism — what a mode file may declare, how the engine loads
it, the `neutral` fallback — is the engine's `docs/GAMEMODES.md`. This file is
the policy.*

Two modes, in `content/gamemodes/`. No id here is engine vocabulary: the engine
spells only `neutral`, and everything below is a name this pack invented.

| Policy | Space Station (default) | Free Build |
|---|---|---|
| `id` | `space_station` | `free_build` |
| Preparation | 120-second setup; Assistant fallback when opted in | Immediate start |
| Joining | Crew screen (`lib/crew/join_board.luau`) | Body spawns on connection |
| Spawn gear | Chosen role's kit (`content/kits/*.luau`) | `engineer` kit (`content/kits/engineer.luau`), without a role claim |
| Disconnecting | Body persists for reconnect | Body and carried inventory despawn, and reconnect spawns a new body |
| Incapacitation | Respawn offered on a dead body (`inanimate`) | Respawn offered in critical state or death (`uncontrollable`) |
| Respawning | Returns to the lobby on a fresh Mind | Seats a new body at once |
| Dead speech | The `Dead` channel reaches dead listeners | The same `Dead` channel reaches dead listeners |
| Vending | Roundstart quantities deplete | Every shelf remains stocked forever |
| Sky | Rolled (below) | Rolled (below) |
| Playtesting | — | Default mode for a posted map |
| Shift | One hour | One hour — the same hour |

Space Station is the home for imported station systems and the station shift
itself. Free Build is a development construction playground; its rules exist to
shorten the edit/test loop, not to become exceptions inside station gameplay,
which is why it runs the same hour and the same map refresh.

## Preparation

`space_station` declares `preparation = { countdown_seconds = 120 }`.

The countdown begins when the first ready setup is present. A player submits a
name and `choices` (`{ ranked, fallback }`), opting into the Assistant fallback
(`content/lib/crew/roles.luau`) when the ranked list cannot be assigned. The
engine validates only the draft's name and bounded JSON `choices` shape;
`content/lib/preparation.luau` reads role capacities from `roles.list`, shuffles
the cohort once, runs preference passes in rank order, assigns opted-in fallback
afterward, and returns `{ kit, tag }` rows on `round.allocate`. An unassignable
cohort waits for changed choices (`no_assignments`) instead of starting empty.
`round.spawn` stages each admitted player's `ev.tag` on `join_board` and
`round.start` commits `lunatic/tfs:role` before `player.join.done` runs. See the
engine's `docs/rounds/preparation.md` and `docs/rounds/allocation.md`.

`free_build` omits `preparation`, retaining immediate connection spawn.
Preparation does not spend the shift hour (`clock.second` starts at `playing`).
Reference: `code/controllers/subsystem/ticker.dm:44,134` and `job.dm:557`.

## Dead chat

Both modes share `content/lib/rounds/dead_chat.luau` and `rules.line_routing`.
The `Dead` channel has burst 5, a 1 s refill and a 256-listener cap. Dead chat
checks the seated Mind's prior body when present, otherwise its current body;
only a readable body with `animate = false` qualifies (a missing or unreadable
body fails closed; a living prior stays out of Dead chat while observing, and a
dead prior remains eligible). In Space Station, staff with Control stay seated
on an active observer across disconnect with return controls on reconnect, while
a stopped observer stays seated with its panel closed; respawn mints a fresh
Mind so the 2 s sweep removes the empty observer without despawning the prior
body. Bodiless participants are not dead; living speech keeps native routing,
and a corpse's plane hearing comes from its `departed` lens below
(`tests/rounds/departed_hearing_test.luau`).

```sh
cargo run -p lunatic-server -- "$LUNATIC_MAP"                       # Space Station
cargo run -p lunatic-server -- "$LUNATIC_MAP" --mode free_build
```

## View lenses

`mod.toml` declares three body lenses and requests the pack's `wide_view`
permission; `modlist.toml` approves that request. The engine's
`docs/sim/view-lens.md` owns lens resolution and disclosure rules.

| Lens | Body and view |
|---|---|
| `drift` | The active observer uses a 7-by-7 unoccluded box, sees concealed bodies, discloses no light, keeps no Mind memory and hears plane speech. |
| `departed` | A stopped human body uses ordinary sight, keeps Mind memory and hears plane speech. Revival clears the lens. |
| `retired` | A stopped observer uses ordinary sight, keeps no Mind memory and hears plane speech. |

The observer body is concealed, so ordinary player lenses receive no row for
it. Medical status displays are available to revealed bodies and viewers whose
lens sees concealed bodies (`content/part_tree.luau`). Staff event visibility
options are in [Staff tools](STAFF.md). Plane hearing is native speech policy;
the pack's `Dead` channel handles typed lines from dead speakers.

## Round start

Without `--playtest` the engine installs no map. `lib/map_boot.luau`, bound by
each mode, answers `round.bootstrap` by instantiating the server's map
(`host_map`) and, once `maps.instantiate.done` is `completed`, calling
`sim.round.begin`. The pack ships no default round map, so a map-less server records
`lunatic/tfs:map_boot_failed` (stage `no_host_map`) and begins no round; a
refused install records it with the reason. `mod.toml` selects
`lifecycle.round_bootstrap` and `maps.lifecycle` and requests `map_lifecycle`,
which `modlist.toml` approves (the engine's `docs/rounds/lifecycle.md`).

## Free Build's gear

Nobody claims a crew role in `free_build`, so `rules.outfit = "engineer"` names
`content/kits/engineer.luau` and issues the Station Engineer kit — jumpsuit, ID,
stocked toolbelt, metal and tiles — to every body that spawns, with no role
claim on the Mind. Both modes declare `rules.body = "human"`; without a plan on
the mode or kit there is nothing to seat.

## The shift

Both modes declare `rules.shift`, interpreted solely by `content/lib/shift.luau`:

```luau
shift_minutes = 60, grace_seconds = 30, warnings = { 600, 300, 60 },
announcer = "Charter Command", channel = "Common",
```

Free Build ends on the same hour so sandboxes reset cleanly. Each `warnings`
entry is seconds of shift REMAINING (`600` announces ten minutes out).
`shift.on_second` counts `clock.second`, announces at each mark, and calls
`sim.round.finish({ grace_seconds })` once when `shift_minutes` elapses;
`shift.on_end` announces the closing line on `round.end`.

`shift.validate` runs at definition time (`--load-only` fails closed on bad
numbers): whole `shift_minutes` in 1..1440, `grace_seconds` in 0..120, dense
non-repeating whole-minute `warnings` inside the shift, and non-empty
`announcer`/`channel` matching `mod.toml` `[notifications]` (`Charter Command`
on `Common`). Delivery uses `sim.message.notify` to `lunatic/tfs:round`
(`content/audiences.luau`, `sim.query.minds()`), using catalog keys
`lunatic/tfs:shift_warning`, `lunatic/tfs:shift_final_minute` and
`lunatic/tfs:shift_over` (`docs/WORDS.md`). `space_station` refreshes its `crew`
participant screen on `round.start` (`content/lib/crew/join_board.luau`), while
`free_build` installs no join board.

## Skies

`rules.environment.rolls` names profiles from `content/environments/`. Selection
happens before geometry, on the round's seeded RNG; the map's physical
preferences and `needs` decide which entries are eligible.

| Mode | Ground fallback | Otherwise |
|---|---|---|
| `space_station` | `cold_outdoors` 1, `warm_outdoors` 1 | `dead_space` 4, `orbit` 3, `sunward` 1, `microgravity` 1 |
| `free_build` | `cold_outdoors` 1, `warm_outdoors` 1, `cryo_hydrocarbon` 1 | `dead_space` 1, `microgravity` 1 |

The space profiles use the `space_backdrop` atlas background. `orbit` and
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
`Exact(259.15)` or `Exact(94.0)` picks warm, cold or, in `free_build`, the
cryo-hydrocarbon world. If no candidate survives, the map is
rejected before the round starts.

`maps/` holds `closet_cut_test.ron` and `terrain_sampler.ron`; focused fixtures under `tests/maps/` author their own physical preferences. A new map omits `environment` by
default, leaving them unconstrained so the mode may choose microgravity.

An optional `atmosphere_blend: Some("map_air")` instead fixes the ambient recipe.
The map's own blend definition takes precedence over a pack blend with the same
ID. The game chooses an atmospheric profile for the remaining conditions and
keeps the authored composition and air temperature. Without a fixed blend,
`atmosphere: Exact(true)` requires air and lets the game choose its mix; the
current terrestrial profile supplies `refrigerated_air`. Outdoor initial air
and atmospheric recovery use the chosen or authored recipe. Painted initial
air remains a tile-specific choice.

## Playtesting

`free_build` sets `playtest = true`, making it the default for
`POST /maps/playtest` when the server runs no mode of its own; otherwise the
posted map uses the mode the server runs. At most one mode may claim the
flag. The server's `--playtest` flag exposes this route; launcher startup
still uses its ordinary mode.

Posted rounds bypass preparation and begin `playing` at once. Both modes answer
`round.playtest_assign` via `content/lib/rounds/playtest_entry.luau`: `free_build`
assigns a generated crew name and relies on `rules.outfit = "engineer"`, while
`space_station` assigns `{ name, kit = "assistant", tag = "assistant" }` so
mode-routed `player.join.done` records `lunatic/tfs:joined_job` (`admission_record.luau`).

## Both files are evaluated twice

The mode loader reads `gamemodes/` in a bare VM without `sim` to extract `rules`;
the script host then loads the file as content (`if sim ~= nil`) and binds its
behavior with `prototype = content.id`.

## Spawn markers

Both modes route body admission through `round.spawn` (`ev.tag`) and `player_spawn`
markers (`crew` in Space Station, `builder` in Free Build; see [`MAP-MARKERS.md`](MAP-MARKERS.md)).
