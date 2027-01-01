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

Each mode binds a `round.spawn` transform. `content/lib/map_markers.luau`
uses the round's join map unless the request names another instance in
`ev.map`, as a playtest handoff does. Its ordinary `player_spawn` markers
determine the jobs it supports, with one [configurable exception](#fallback-job).
Admission follows every page of the live marker index. The AI host check
looks at the fitted boxes on each marked tile, independent of the number
elsewhere on the map.

| Property | How to use it |
|---|---|
| `jobs` | Enter job IDs such as `medic` or categories such as `medical`. An empty list admits any human job. |
| `roles` | Use `crew` for Space Station, `builder` for Free Build, or leave empty for both. This filter applies even when the player chooses a specific job in Playtest. |
| `weight` | Defaults to `1`. A value of `0` disables the point. The maximum is `1,000,000`. |
| `fallback` | With no job filter, offers a last resort. All filters still apply. |
| `arrivals` | Reserves the point for late boarding on the arrivals ship. |

Lists take comma-separated lowercase tokens. Surrounding spaces are trimmed.
An empty entry, a duplicate, a malformed token or an unknown job invalidates
the marker. An unknown role matches neither mode. The editor highlights
unknown tokens and still allows saving.

For human spawns the order is exact job, category, general point, then
general fallback. For example, `jobs = "engineering"` with `fallback = true`
still admits only members of engineering. A high weight cannot override a
better match. Within each tier the draw prefers unused, unoccupied tiles,
then any unoccupied tiles, and stacks bodies only as a last resort. The
draw skips unwalkable tiles. It uses a seeded stream in absolute X then Y
order, newest marker first at matching coordinates.

Free Build offers respawn only when a walkable point admits a jobless
builder. The check neither reserves a tile nor advances the random stream.
Repairing a blocked point allows a retry.

### Fallback job

Set `roles.fallback` in `content/lib/crew/roles.luau` to a human job ID.
The default is `"assistant"`. An empty string disables both fallback consent
and automatic placement. The crew board and both modes' Playtest pickers
offer the configured job even on a map without markers. A player can rank
it directly or consent to it after their other preferences run out.

The job uses eligible authored points first. If none is walkable,
`rounds/fallback_spawn.luau` pages through vacant ground on that same
instance. It skips every marked tile, requires breathable air free of
standard air alarm hazards, and prefers a tile with a walkable exit.
If fuel runs low, the search saves the local tile offset for a retry.
The next attempt checks current vacancies from that offset. A private
repost can reuse it only for the same player, starting tile and map bounds.
With no safe tile the player waits.

On a direct lobby start the allocator skips blocked choices and reserves
distinct unmarked tiles before assigning this job. An extra player waits
on the crew screen.
Automatic placement cannot bypass a full shuttle or take an AI host.

### Station AI

Put a positive-weight `player_spawn` with `jobs = "ai"` on the same tile
and level as one `access_point` or `apn` fitted with a `network_card`.
Both boxes default to that card when `device_link_1` is omitted. Leave
`fallback` and `arrivals` off. The mode's `roles` filter still applies.
This explicit marker is required even on a map with just one network box.
The `silicon` category alone cannot select a host. Two marked host tiles or
two fitted boxes sharing the marked tile make the choice ambiguous and
exclude the AI. Every marked site must finish its scan before a single
host can qualify. These rules also apply to late entry and Playtest.
See [Station AI](STATION-AI.md) for the console and network.

### Arrivals

With an [arrivals shuttle](SHUTTLES.md), each human admitted from the
Space Station lobby starts harnessed in a separate free `shuttle_seat`.
The ship's usable seats limit the initial human cohort. The AI starts at
its host. Without that ship the lobby uses direct placement on the join
map. Playtest uses the posted map directly. Both harnesses and late
boarding points need a deck under them (`station_base`, `catwalk` or `lattice`).
The ground below a damaged hull cannot provide that support.

The `arrivals = true` markers serve human late joiners from the crew screen.
An eligible point aboard the arrivals ship takes priority over ordinary
markers even in flight. The tile must be unoccupied, walkable and breathable
without a mask (`breathing.is_fit`). When the ship or a suitable point is
unavailable, the join map's ordinary markers apply. An arrivals marker
cannot provide a general fallback or enable a job on its own.

## Map validation

Both modes bind `map_markers.validate_map` to `map.validate`. The rules in
`content/lib/rounds/map_rules.luau` and live admission share the filters in
`content/lib/rounds/spawn_rules.luau`. Validation checks authored placements.
At admission the live world must still support a body on the chosen tile.

Without a selected job, validation checks for a positive-weight
`player_spawn` with `fallback = true`, no `jobs` filter, a compatible
`roles` filter and `arrivals` off. A missing point produces
`lib.map_markers.no_fallback_spawn`. When every suitable point has weight
zero, each diagnostic points to its `weight`. Space Station reports a
warning while a fallback job is configured. Free Build's jobless builder
and a station without a fallback job require the point.

The editor's **Playtest** picker gets `playtest_roles` in crew roster order.
Each row has the job `id` and its catalog key in `label`. The list is available
even when the general fallback check fails. Selecting a job sends its ID as
`playtest_role`. The spawn check applies only that job's requirements.
A map with just a `jobs = "medic"` point offers Medic and the fallback
job. An unknown or unavailable choice produces
`lib.map_markers.no_role_spawn`.

A [shuttle](SHUTTLE-ROUTES.md) `berth_console` that shares its state with another,
or has no gate door or tank beside it, gets a warning, and the map still loads.

The editor's **Validate** and **Playtest** commands check the current document
with the pack. Server boot checks the map too. See the engine's
`docs/mapping/pack-validation.md` for the validation steps. Saving is
always available.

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

## Tagged areas and seams

Maps and ship regions declare named zones with `tagged_areas` (see the engine's
`docs/mapping/tagged-areas.md`). `content/area_tags.luau` registers the pack's
area tags (`room`, `exterior`, `ship`, `ship_courier`, `ship_liner`,
`ship_tanker`, `seam`, `seam_east`, `seam_west`, `seam_landing_east`,
`seam_landing_west`, `radiation_shelter`), typed area kinds (`room` with
`department`, `ship` with `hull`, `seam` with `target`/`landing`), and the
`radiation_shelter` rule that blocks 100% of external storm radiation.

Room display names use localized `lunatic/tfs:area.<slug>.name` catalog keys in
`locale/en.json`. Scripts query covering zones through `content/lib/areas.luau`
(`at`, `primary`, `name`, `has_tag`, `tags`, `first_tile`), which prefers
non-`seam` rooms so alarms, firelocks, crew records and ledger rows report the
room name cleanly.

Cross-instance map seams use `seam_east`/`seam_west` tagged areas. `main.luau`
calls `map_boot.register_seams()` to bind `area.enter.done` for walking bodies,
transferring them to the target map's landing tag (`seam_landing_west`/
`seam_landing_east` or the area's `target`/`landing` fields); falls onto a seam
skip mid-air transfer and cross on touchdown via `motion.land.done`
(`map_boot.on_land_done`).
