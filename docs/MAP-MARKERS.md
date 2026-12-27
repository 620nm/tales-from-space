# Map markers

Map markers are ordinary map structures that carry pack policy. They are
invisible in play, remain in the authoritative world for trusted scripts
until a handler consumes one, and are copied, pasted and moved by the same editor
operations as every other structure. The marker and placement contracts live
in the engine's `docs/content-schema/placement.md`, `docs/luau-api/queries.md`
and `docs/luau-api/lifecycle.md`.

This pack ships two marker prototypes:

| Prototype | Use | Placement knobs |
|---|---|---|
| `player_spawn` | Candidate location for a crew body | `weight`, `jobs`, `roles`, `fallback`, `arrivals` |
| `threat_spawn` | Candidate location for a later encounter | `weight` |

Both are in the editor's `markers` section (`Markers`, category `spawns`) and use
rough debugging icons from `assets/originals/art/markers/`. The icons identify
marker intent while a map is being authored; the live marker entity is hidden
from player views.

## Player locations

Each mode binds one `round.spawn` transform. `content/lib/map_markers.luau`
filters the live `player_spawn` handles on the asked instance (`ev.map`'s
when the ask names one, as a playtest handoff does; else the round's join
instance), sums their usable weights, makes one seeded draw, and writes the
selected tile to `ev.at`. The selection order is
stable, so a fixed map and seed replay the same result.

`weight` defaults to `1`. A value of `0` disables that point; the editor and
placement schema cap it at `1,000,000`. An empty `jobs` or `roles` list means
any value. Lists are comma separated, trimmed, lowercase tokens. A malformed
list or an unknown job makes that marker ineligible, which keeps a typo from
silently widening the spawn pool. The editor suggests the known jobs and
roles as chips; a well-formed token it does not know renders with the row
error style. The value still saves, but an unknown job makes the marker
ineligible and an unknown role matches no spawn the modes supply — the
style is the typo warning.

The Space Station mode supplies the default role `crew`; Free Build supplies
`builder`. The current marker policy therefore supports both job filters and
pack-owned role filters without putting game vocabulary in the engine.

The [station AI](STATION-AI.md) uses a sole access point or APN with a
network card on the join map, including on late entry. With multiple boxes,
select one with a positive-weight `player_spawn` for job `ai` on its tile.
Conflicting marked hosts fail admission. Without a selected box the
usual marker rules apply. A core away from a box has an offline console.

For example, a medical bay can use `jobs = "medic"` and `weight = 99`, while
a bar seat can leave `jobs` empty and use `weight = 1`. The relative weights
describe selection pressure among the candidates that pass the job and role
filters; they do not promise a percentage while other candidates are present.

A marker with `fallback = true` never enters the unfiltered general tier and
answers any joiner only when no filtered or general tier fits; a fallback
marker with a malformed `jobs` or `roles` filter is rejected as unusable.
Within a tier, draws prefer tiles neither given out this round nor stood
on by a body, then unoccupied tiles, and stack only when every candidate
is taken; a marker whose tile is not walkable never answers. If no
candidate survives and no fallback is usable, admission fails closed and no
body is created.

A marker with `arrivals = true` answers only somebody who joins a round in play
from the crew screen, and only aboard the arrivals ship: at a berth, in the air
on the ship's own map, or wherever else it is (`lib/shuttles/arrivals.luau`). It
goes before every marker of the join map, its `jobs` and `roles` still count, and
nobody arrives on an occupied tile, over a hole, or in air that nobody can breathe
without a mask (`breathing.is_fit`). With no such ship in the round, or no such
place aboard, the markers of the join map answer as above. The cohort and a playtest
never get one, and it is never a fallback. The courier and the liner have
four each, on their first seats: a marker on a bare tile is in the way of whoever
closes a hole there; aboard the departures ship they answer nobody.

## Map validation

Both modes bind `map_markers.validate_map` to the engine's `map.validate`
anchor (the engine's `docs/mapping/pack-validation.md`); the rule itself is
the pure `content/lib/rounds/map_rules.luau`. A map must carry a `player_spawn` with
`fallback = true`, without `arrivals`, and a usable `weight` (the runtime rule: absent is 1).
Without one, the map is refused with `lib.map_markers.no_fallback_spawn`; when
every fallback marker is weighted `0`, each is named at its `weight` instead.
A [shuttle](SHUTTLE-ROUTES.md) `berth_console` that shares its state with another,
or has no gate door or tank beside it, gets a warning, and the map still loads.

The check runs on a server: Validate in an editor connected to one, a
playtest, and a server boot on the map (desktop Playtest shows the refusal in
its playtest-refused notice). The desktop editor's own Validate checks the map
natively only and does not run it, so a map it passes may still be refused at
Playtest. Saving never runs it.

## Threat locations

`map_markers.threat_location()` performs the same weighted selection over
`threat_spawn`. `map_markers.spawn_threat(definition)` chooses a location and
then calls the typed `sim.body.spawn({ plan, at })` command, the definition
naming the plan. The command validates the plan, tile and per-round spawn
limit and records the result. The helper returns `false` when no location is available.

Threat markers do not create encounters at map load. An actorless world
handler, such as a round or clock handler, calls `spawn_threat` and chooses the
mob definition. This keeps secluded points useful for dynamic threats without
adding an automatic encounter schedule to the map format.

## Initialization anchors

The marker structures name their own script behavior and receive the ordinary
`entity.initialize.done` completion anchor. The handler runs once after the map
placement's properties have seeded the marker entity fields. A custom marker may use
`sim.entity.spawn` at `ev.entity.tile` and
`sim.entity.despawn({ entity = ev.entity })` to replace itself with generated
contents. Initialization effects are buffered and bounded by the engine's
lifecycle authority. A failed handler discards its effects and removes the failed
entity.

This is the same seam used by other map-authored structures, so future locker
loadouts and marker-specific setup remain content behavior. Per-tick scans and
encounter simulation stay in the engine's generic mechanisms.
