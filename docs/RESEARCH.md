# Research and Development

Contract for the station's Research and Development systems: science roles,
the station unlock tree, ten-bay compute racks, departmental point awards,
`.rd` floppy backups, the department request queue, the protolathe, the
Station AI Mind tree, and the department color registry.

Sources: `content/lib/research/*.luau`, `content/lib/colors/palette.luau`,
`content/machines/{research_core,research_console,protolathe}.luau`,
`content/structures/process/research_server_rack.luau`,
`content/items/electronics/research_server.luau`, `tests/research/`.

## Science roles and access

`content/lib/crew/roles.luau` defines two science roles under `content/kits/`:

| Role | Cap | Access grants | Console authority |
| --- | --- | --- | --- |
| `research_director` | 1 | `station.science`, `station.research_director` | Unlock, manage queue, `.rd` save/load, AI inspector |
| `scientist` | — | `station.science` | Read tree, file science/general requests |

Any crewman whose card carries `station.science`, `station.research_director`,
`station.engineering`, `station.medical`, `station.security`, or
`station.supply` may open `research_console` and file requests for their own
department. Direct unlocks, queue management, `.rd` disk save/load, and the
RD AI inspector require a living, non-silicon actor holding
`station.research_director`.

## Research core, console, and station tree

`research_core` (`lib/research/core.luau`) attaches the entity-carried tree
`lunatic/tfs:research.station` (version 1) and six currencies
(`lunatic/tfs:research.pts.{general,engineering,medical,security,supply,science}`,
cap `1,000,000` each). While powered and online it advertises addressed
service `research.core` (reply `research.status`). Destroying or disassembling
the core erases every stored unlock and point reserve; cores on separate
device-network trees remain strictly isolated.

`research_console` (`lib/research/console.luau`) binds to the lowest-MAC
online powered core on its `sim.query.link_tree` and streams
`UnlockTreeSnapshot` updates via `unlock_feed`. Tier costs follow tg
`code/__DEFINES/research.dm:25-29` (`40 / 80 / 120 / 160 / 200`). Specialized
cost clauses drain matching department currency first, then fall back to
`general`.

| Node | Cost | Prereq | Grants / group |
| --- | --- | --- | --- |
| `root` | 40 sci/gen | — | `research_baseline` |
| `stock_parts_t2` | 80 eng/gen | `root` | `stock_tier2` |
| `stock_parts_t3` | 80 eng/gen + 40 sup/gen | `stock_parts_t2` | `stock_tier3` |
| `stock_parts_t4` | 120 sci/gen + 80 eng/gen | `stock_parts_t3` | `stock_tier4` |
| `server_overclock` | 80 sec/gen | `root` | `server_overclock` |
| `server_cooling` | 80 med/gen | `root` | `server_cooling` |
| `branch_throughput` | 160 sci/gen | `server_overclock` | `server_throughput` (`compute_architecture` 1-of-2) |
| `branch_efficiency` | 160 sup/gen | `server_cooling` | `server_efficiency` (`compute_architecture` 1-of-2) |

## Ten-bay research server rack

`research_server_rack` (`lib/research/server_rack.luau`, `server_state.luau`,
`server_rack_look.luau`) seats up to ten independent `research_server` blades
(`bay_1..bay_10`, gaps preserved, drag-and-drop move/swap with arrow
fallback). Physical panel acts require an in-reach living, grasping body.

* **Elastic power:** each running blade requests `2000 W * (capped_clock / 100)`
  across `50..150%` clock (`1000..3000 W`). Soft power satisfaction scales
  effective clock linearly without tripping the bus.
* **Cooling and thermal trip:** a 1 s thermal pass models `4000 J/K` blade
  heat capacity and rejects heat into the cooler valid sink — E/W L3 `pipe`
  ports (`120 W/K`, ties prefer pipe) or `room` air (`60 W/K`), never vacuum
  (`none`, `<= 1e-9` mol). Thermal capping ramps linearly from `100%` at
  `90 °C` to `50%` at `120 °C`; `>= 110 °C` shows solid red; `>= 120 °C`
  trips safety (`0 W`, `0 pts`, blinking red LED until manual reset).
* **Point generation and anti-blade-hop:** at `100%` effective clock a
  `generic` blade earns `0.25 pts/s` (`1.0x`) and a specialized blade
  (`engineering`, `medical`, `security`, `cargo`->`supply`, `science`) earns
  `0.375 pts/s` (`1.5x`). Fractional carry persists on the blade entity
  (`lunatic/tfs:srv_fraction`, `srv_ai_fraction`) across moves and ejections
  and flushes every 2 s as one batched deposit per currency.
* **AI share and changer audit:** per-blade `ai_share` (`0..100%`) routes
  `lunatic/tfs:research.pts.ai` to a hosted Station AI on the same device
  network; with no online AI on that network, `100%` routes to station points.
  Every share change records `last_changer` (`<= 64` B: Mind name or AI hub
  MAC) visible in the rack window.

## Departmental point awards

`lib/research/awards.luau` deposits points onto the first live powered core on
the event's map instance (`core.reachable_cores(site)`). With no reachable
core, the actor receives `lunatic/tfs:research.awards.no_core` at most once
per shift. Ten capped sources (two per department; `target/shift` caps, with
work thresholds for continuous loops):

| Dept | Sources (`amount`, `target/shift cap`, threshold) |
| --- | --- |
| Engineering | `eng_light_refit` (10, 10/120), `eng_phase_flush` (15, 15/150) |
| Medical | `med_surgery_step` (10, 10/160), `med_defib` (20, 20/120) |
| Security | `sec_camera_restore` (15, 15/120), `sec_blood_forensics` (15, 15/120) |
| Supply | `sup_tanker_unload` (15, 240/240, 250 L), `sup_ripley_crate_load` (10, 10/120) |
| Science | `sci_reflection_heat` (10, 160/200, 200 kJ), `sci_electrolyzer_split` (10, 100/160, 0.25 mol) |

## Floppy backups (`.rd`)

`lib/research/disk.luau` serializes `lunatic/tfs:research.station` unlocks in
`RD1` line format (`RD1\n<node_id>[:rank]\n`, `<= 8192` B, `research_backup.rd`
on `floppy_disk`). Points, queues, and AI trees are never written or imported.
Only the RD may save or load via `research_core`'s drive panel or a linked
`research_console`. `.rd` files can be copied between floppies at
`programming_terminal` (non-creatable, read-only preview, no Source/Edit tab).
Foreign headers refuse cleanly; unknown or corrupt lines are skipped and
reported without discarding valid nodes.

## Department request queue

`lib/research/queue.luau` stores the request queue wholesale on
`research_core` (`lunatic/tfs:research_queue`, caps `256` total / `64` active
/ `16` settled). Authorized crew file requests for their department; after
every payment round the core processes active requests in order:

* A blocked `general`-funded head holds `general` points so later requests
  cannot jump it, while pure-department-funded entries behind it still spend
  their own currency.
* Unmet prerequisites wait with missing-node readouts without holding
  `general`; excluded choice-group siblings auto-close.
* Only a living, non-silicon RD may reorder (`up`/`down`), approve (move to
  front), or refuse with a sanitized reason (`<= 128` B); silicon actors are
  always refused. Every queue mutation lands on the round ledger.

## Protolathe

`lib/research/designs.luau` and `lib/research/protolathe.luau` fabricate all
20 stock parts (`capacitor`, `matter_bin`, `micro_laser`, `scanning_module`,
`servo` across Tiers 1–4; `3 / 4 / 5 / 6 s`) for free (`<= 8` queued jobs,
`50 W` idle / `1000 W` active, `protolathe_n` working overlay). Tier 1 prints
standalone with no core; Tiers 2–4 unlock via addressed `research.core`
`query_unlocked` (`stock_tier2..4`). Power loss or an open panel halts cleanly
with no unpowered spawn; an active print finishes even if the operator walks
away or the core disconnects, while waiting locked entries prune cleanly.

The **Materials** page connects the protolathe to a [matter vault](MATTER-VAULT.md).
Department lathes draw on those stores for their own keyed designs.

## Station AI Mind tree and `research.rack`

`lib/research/ai_tree.luau` attaches `lunatic/tfs:research.ai` (`ai_core_link`,
`ai_diag_bus`, `ai_telemetry_bus`) and hidden `lunatic/tfs:research.ai_hidden`
(`hidden_probe`) to the AI's Mind, spending `lunatic/tfs:research.pts.ai` and
persisting across body changes. Over addressed `research.rack` (reply
`research.rack.status`), an online hosted AI adjusts occupied bay `ai_share`
on same-tree racks via single-use verified orders ([Station AI](STATION-AI.md)).
The RD's `ai_inspector` console mode (`rd_inspector` perspective) displays only
normal AI tree unlocks with zero balances, zero costs, zero affordable marks,
and zero frames emitted when hidden nodes unlock.

## Department palette

`content/lib/colors/palette.luau` is the sole color registry for racks,
consoles, queues, and AI views: `medical` `#52B4E9`, `science` `#B333CC`,
`engineering` `#F26C0D`, `cargo`/`supply` `#824B32`, `security` `#DE3A3A`,
`service` `#1FAD4E`, `ai` `#EEEEF2`, `generic`/`general` `#B6BEC2`, plus
Set-8 signal LEDs (`cyan` `#00CCFF`, `green` `#50FF31`, `yellow` `#FFD60E`,
`red` `#FF441B`).

## Demo lab and playtest

`tests/maps/research_demo.ron` (`tests/research/research_demo_map_test.luau`)
is a self-contained R&D lab with a core (docked backup floppy), console,
programming terminal, protolathe, AI hub alcove, and three racks (room-cooled,
E/W thermomachine pipe-cooled, and sealed vacuum chamber):

```sh
cargo dev --pack "$LUNATIC_PACK" --map "$LUNATIC_PACK/tests/maps/research_demo.ron" --mode space_station
```
