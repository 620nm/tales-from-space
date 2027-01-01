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
| Ordinary disconnect | Body persists for reconnect | Body and carried inventory despawn, and reconnect spawns a new body |
| Incapacitation | Respawn offered on a dead body (`round.respawn`, `"inanimate"` via `lib/rounds/respawn.luau`) | Respawn offered in critical state or death (`round.respawn`, `"uncontrollable"` via `lib/rounds/respawn.luau`) |
| Respawning | Returns to the lobby on a fresh Mind | Seats a new body at once |
| Body destroyed outright | A card says by what, and offers the crew screen or a look round (`lib/rounds/afterlife.luau`) | The same card offers a new body with the mode's kit, or a look round |
| Dead speech | The `Dead` channel reaches dead listeners | The same `Dead` channel reaches dead listeners |
| Vending | Roundstart quantities deplete | Every shelf remains stocked forever |
| Sky | Rolled (below) | Rolled (below) |
| Playtesting | — | Default mode for standalone editor playtest (`playtest = true`) |
| Shift starts | First crew spawn | Round start |

Select `mode` in the [server launch file](OPERATORS.md#first-launch).
Free Build shortens the construction and testing loop while keeping the
same shift length and map refresh as Space Station.

## Connection admission

Both modes install `content/lib/rounds/admission.luau`. The server checks
[join rules and capacity](OPERATORS.md#join-and-shift-settings) before
assigning a Mind, offering jobs or spawning a body. The welcome goes to
the joining Mind privately. [Staff removal](STAFF.md#participant-access)
preserves the Mind and body in either mode.

## Preparation

`space_station` declares `preparation = { countdown_seconds = 120 }`.

The countdown begins when the first ready setup is present. A player submits a
name and `choices` (`{ ranked, fallback }`), optionally accepting the
[fallback job](MAP-MARKERS.md#fallback-job) if no ranked job is available. The
engine validates only the draft's name and bounded JSON `choices` shape;
`content/lib/preparation.luau` reads role capacities from `roles.list`, shuffles
the cohort once, reserves arrivals harnesses or safe ground where needed,
runs preference passes in rank order, assigns opted-in fallback
afterward, and returns `{ kit, tag }` rows on `round.allocate`. An unassignable
cohort waits for changed choices (`no_assignments`) instead of starting empty.
`round.spawn` stages each admitted player's `ev.tag` on `join_board` and
`round.start` commits `lunatic/tfs:role` before `player.join.done` runs. See the
engine's `docs/rounds/preparation.md` and `docs/rounds/allocation.md`.

`free_build` omits `preparation`, retaining immediate connection spawn.
Preparation takes no shift time (`clock.second` starts at `playing`).
Reference: `code/controllers/subsystem/ticker.dm:44,134` and `job.dm:557`.

## Dead chat

Both modes share `content/lib/rounds/dead_chat.luau` and `rules.line_routing`.
The `Dead` channel has burst 5, a 1 s refill and a 256-listener cap. A leading
`;` keys the radio and `#` whispers. Dead chat
checks the seated Mind's prior body when present, otherwise its current body;
only a readable body with `animate = false` qualifies, or an observer whose own
body was destroyed (a missing or unreadable body fails closed; a living prior stays out of Dead chat while observing, and a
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

`mod.toml` declares four body lenses and requests the pack's `wide_view`
permission; `modlist.toml` approves that request. The engine's
`docs/sim/view-lens.md` owns lens resolution and disclosure rules.

| Lens | Body and view |
|---|---|
| `drift` | The active observer uses a 7-by-7 unoccluded box, sees concealed bodies, discloses no light, keeps no Mind memory and hears plane speech. |
| `departed` | A stopped human body uses ordinary sight, keeps Mind memory and hears plane speech. Revival clears the lens. |
| `retired` | A stopped observer uses ordinary sight, keeps no Mind memory and hears plane speech. |
| `room_observation` | A living `room_observer` uses ordinary sight and hearing without writing to Mind memory (`content/lib/observation/living.luau`). |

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

For an ordinary Free Build connection, `rules.kit = "engineer"` names
`content/kits/engineer.luau` and issues the Station Engineer kit — jumpsuit, ID,
stocked toolbelt, metal and tiles — to the builder, with no role
claim on the Mind. Both modes declare `rules.body = "human"`; without a plan on
the mode or kit there is nothing to seat.

## The shift

Both modes use [the shift clock](gamemodes/shift.md). Space Station schedules
[passenger flights](SHUTTLES.md) on maps with equipped berths. Changing
`lunatic/tfs:shift_minutes` leaves the current timetable intact.

## Skies

Both modes roll the environment from `rules.environment.rolls`, constrained by
the map's physical preferences: [Skies](gamemodes/skies.md).

## Playtesting

`free_build` sets `playtest = true`, making it the default for standalone
editor playtesting (`--local-playtest`, local-session map playtest, and
headless `validate-map`) when neither `--playtest-mode` nor `--mode` is
given. On a running `--playtest` server, `POST /maps/playtest` uses the
server's booted mode (`space_station` by default, or `--mode <id>`) unless
`--playtest-mode <id>` overrides it. At most one mode may claim `playtest`.

The editor offers the roles the map supports. Both modes check the selected
role against the [spawn markers](MAP-MARKERS.md) at validation and admission.
`round.playtest_assign` issues a generated name and the chosen kit and tag to
the poster. The AI uses its fitted host even on maps with passenger shuttles.

Posted rounds skip preparation. Without a selection, Free Build issues its
default kit and Space Station uses the configured fallback job if present.
Both modes track assigned roles through `player.join.done` and support
the Station AI console.

## Both files are evaluated twice

The mode loader reads `gamemodes/` in a bare VM without `sim` to extract `rules`;
the script host then loads the file as content (`if sim ~= nil`) and binds its
behavior with `prototype = content.id`.

## Spawn markers

Both modes route body admission through `round.spawn` (`ev.tag`). See the
[marker and fallback rules](MAP-MARKERS.md) for `crew` and `builder`.
