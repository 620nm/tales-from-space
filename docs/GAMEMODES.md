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
| Joining | Lobby and job selection | Body spawns on connection |
| Spawn gear | The chosen job's outfit | Station Engineer's outfit, without the job |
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

`space_station` declares:

```luau
preparation = {
    countdown_seconds = 120,
    fallback_job = "assistant",
}
```

The countdown begins when the first ready setup is present. A player chooses a
name and an ordered list of jobs, then explicitly opts into the Assistant
fallback when the ranked list cannot be assigned. The allocator shuffles the
cohort once, makes preference passes in rank order, and considers that fallback
afterward. An unassignable cohort waits for changed choices; it does not start
empty. The mode binds `round.allocate` as the `lifecycle` route to the
engine's `lifecycle.round_allocate` edge. The engine's phase, draft validation
and admission rules are in its
`docs/rounds/preparation.md` and `docs/rounds/allocation.md`.

`free_build` omits `preparation`, so it retains its immediate connection spawn.
Preparation does not consume the shift hour: `clock.second` policy starts at
`playing`.

## Dead chat

Both modes share `content/lib/rounds/dead_chat.luau` and its `rules.line_routing`
table. The declared `Dead` channel has burst 5, a one-second refill and a
256-listener cap. Dead chat checks the seated Mind's prior body when present,
otherwise its current body; only a readable body with `animate = false`
qualifies. A missing or unreadable body fails closed. A living prior stays out
of Dead chat while its Mind rides an observer, and a dead prior remains
eligible. In Space Station, a staff member with Control stays seated on an
active observer across disconnect and sees its return controls after reconnect.
A stopped observer stays seated with its panel closed. In Space Station,
respawn gives the player a fresh Mind, leaving the old observer empty for the
two-second sweep to remove without despawning the prior body. A participant
with no attached entity does not count as dead. Living speech keeps native
routing; a corpse's plane hearing comes from its `departed` lens below, not the
pack's `Dead` channel. `tests/rounds/departed_hearing_test.luau` pins both
native routes independently of dead chat.

The reference checkout's `code/controllers/subsystem/ticker.dm:44` declares
120 seconds; its ready tally and countdown are at `ticker.dm:134`, and jobless
overflow consent is at `code/controllers/subsystem/job.dm:557`. TfS adds
first-ready countdown activation, an empty-ready hold, and browser-local drafts.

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

Nobody picks a job in `free_build`, so `rules.outfit = "engineer"` issues the
Station Engineer's standard kit — jumpsuit, ID, stocked toolbelt, metal and
tiles — to every body that spawns. It is the gear, not the job: no slot is
taken and the crew manifest is unchanged. Both modes name `rules.body =
"human"`; without a plan on the mode or the job there is nothing to seat.

## The shift

Both modes declare the same `rules.shift` table and bind the same two handlers.
`rules.shift` is pack data the engine never reads — `content/lib/shift.luau` is
its sole interpreter, and the mode files are its only callers.

```luau
shift_minutes = 60,
grace_seconds = 30,
warnings = { 600, 300, 60 },   -- seconds of shift REMAINING
announcer = "Charter Command",
channel = "Common",
```

The hour is this pack's opinion under every mode, so it lives in one library.
Free Build ends on the same hour deliberately: a sandbox whose map never
refreshes is a sandbox nobody can reset, and an exception would be a second
answer to when a round ends.

**Each `warnings` entry is seconds of shift REMAINING**, so `600` announces ten
minutes out. `shift.on_second` counts `clock.second`, announces at each mark,
and calls `sim.round.finish({ grace_seconds })` on exactly the second
`shift_minutes` is up — exactly one second, because the clock keeps publishing
through the finalization grace and every later second would otherwise ask
again. `shift.on_end` says the closing line on `round.end`.

`shift.validate` runs at definition time under the script host, so a bad number
is a `--load-only` failure rather than a shift that quietly never ends. It
refuses a non-whole `shift_minutes` outside 1..1440, a `grace_seconds` outside
0..120, a sparse or repeating `warnings` list, a mark that is not a whole minute
of remaining time inside the shift, and an empty `announcer` or `channel`.

### Who hears it

`announcer` and `channel` must be the pair `mod.toml`'s `[notifications]` block
declares — `Charter Command` on `Common`. Delivery is `sim.message.notify` to
the `lunatic/tfs:round` audience (`content/audiences.luau`), which resolves to
`sim.query.minds()`: every continuity identity the round minted, so a player who
ghosted or is watching without a body still hears the shift end.

The three lines are catalog keys, whole sentences with their facts as
placeholders (`docs/WORDS.md`): `lunatic/tfs:shift_warning`,
`lunatic/tfs:shift_final_minute` and `lunatic/tfs:shift_over`. "In one minute"
is its own key rather than a plural with a one in it.

`mod.toml` selects `lifecycle.clock` and `lifecycle.round_end` in
`native_edges`, and not `lifecycle.round_start`: nothing here handles the start
edge.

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

Posted rounds bypass preparation and offer every role in the crew job board,
ignoring slot limits. The first successful choice creates the body and starts
the round; unknown or unspawnable roles leave it waiting. Later connections
keep this role board policy. Packs without body input or jobs start immediately.

## Both files are evaluated twice

The native mode loader reads a `gamemodes/` file in a bare VM with no `sim` and
no shared library, purely to extract `rules`. The script host then loads the
same file as content, where `sim` and the `lib/` globals exist. That is the
whole reason for the `if sim ~= nil` guard around `shift.validate` and the
`sim.define("behavior", ...)` binding — it is not defense, just the difference
between the two passes.

Each mode binds its behavior with `prototype = content.id`, so the mode hears
`clock.second` and `round.end` on its own id with no `global_handlers` grant.

## Spawn markers

Both modes route body admission through `round.spawn` and the pack's weighted
`player_spawn` markers. Space Station uses role `crew`; Free Build uses role
`builder`. Job and role filters, disabled points, and threat sites are owned
by [`MAP-MARKERS.md`](MAP-MARKERS.md); a mode only supplies its default role.
