# Atmospherics

What the pack's atmospherics content IS: where the gas is stored, what
each placement says out loud, and the focused specs that assert the loop
still works.

The MECHANISM — what a vent, a scrubber, an injector, a canister and a
pipenet do — is the engine's, and is not restated here: read the engine
checkout's `docs/ATMOS.md` and its children (`docs/atmos/station-loop.md`
for the loop shape, `docs/atmos/room-devices.md` for the four room
machines, `docs/atmos/vessels-and-meter.md` for bottles and ports). This
file owns only what THIS pack chose.

Sources: `content/blends/canister_air.luau`,
`content/blends/breathable_air.luau`, `content/blends/refrigerated_air.luau`,
`content/environments/cold_outdoors.luau`,
`content/structures/atmos/air_scrubber.luau`, `content/tuning.luau`,
`tests/atmos/environment/flooded_alcove_test.luau`,
`tests/atmos/environment/tile_air_test.luau`.

## The airs

Every cell is 3 m³ (`simulation.tile`, `content/capabilities.luau`: 1 m × 1 m
floor under a 3 m level). Blends are densities: `amount = "per_m3"` is moles
per cubic meter of the holder, and a cell gets that times its volume.

Three blends are what tiles breathe. `breathable_air` is 21/79 at 20 C and
one atmosphere — tg's `OPENTURF_DEFAULT_ATMOS`
(`code/__DEFINES/atmospherics/atmos_mapping_helpers.dm:7`), and
`default = true`: what an unpainted indoor tile opens with, and what a
mapper paints back onto a room they emptied. `refrigerated_air` is the
same mixture at `COLD_ROOM_TEMP` (259.15 K,
`code/__DEFINES/atmospherics/atmos_core.dm:33`), topped up to one
atmosphere by tg's kitchen rule (`KITCHEN_COLDROOM_ATMOS`,
`atmos_mapping_helpers.dm:21`): painted, a walk-in; named by the
`cold_outdoors` profile, the cold sky. `vacuum` is nothing at 2.7 K: a
pumped-down room, which its neighbors flow into — space is a boundary
they drain through instead, and a wall holds no cell at all (the
engine's `docs/atmos/blends.md`).

An unpainted exposed tile opens on the map's fixed
`environment.atmosphere_blend` or the selected profile's ambient, and
exchanges continuously with that unlimited ambient boundary afterward (the
engine's `docs/mapping/environment.md` and
`docs/matter-world/environment.md`). Painted air stays an explicit
per-cell choice, and a tile naming a blend the map never declared
refuses the world at parse — content fails closed before a single tick
(the engine's `docs/map-properties/blends.md`).

## Component contracts

The pack chooses the vocabulary and defaults; the engine owns the per-tick
flow. A map or focused fixture composes these parts into a loop without
changing their identity:

| component | authored contract |
|---|---|
| `vent` | A powered `l4` supply endpoint (`vent.layer3` on `l3`, `150 W` ceiling) with a `101.325`–`109.431 kPa` dead band, releasing below `101.325 kPa` and siphoning above `109.431 kPa`. |
| `air_scrubber` | A powered `l2` waste endpoint (`air_scrubber.layer3` on `l3`); filters `co2` at 5 L/s and returns whole air down to 100 kPa. Its `siphoning` position is the zero-floor whole-air override. |
| `air_injector` | A powered `l3` endpoint that injects at 50 L/s by default (`4,000 W` ceiling / `1,000 W` stock), with no pressure setpoint or ceiling. |
| `liquid_pump` | A powered brass `l3` volumetric liquid pump (`10 L/s` stock, `50 L/s` max, `800 W` ceiling / `160 W` stock, `9,000 kPa` stop ceiling, `fault` on block); multitool `overclocked` bypass spills 10% onto the deck. |
| `manual_valve` | An unpowered `l3` topology switch. Open joins the two runs; shut separates them. |
| `layer_adapter` | The deliberate bridge between pipe layers. It has no pump, direction or power draw; joining it joins the connected layers. |
| `reflection_chamber` | A 1,000 L, 4,500 kPa rated (`5,000 kPa` rupture limit) thermal-siphon reservoir on `l3` that stands facing east unless a ship turns it, with its ports west and east, that convects denser gas one-way from its inlet port (`convect`, capped by `stop_kpa`, default 4,500 kPa) and relieves pressurized gas strictly downhill to its outlet port (`relief`, gated by `target_kpa`, default 0 kPa), reversible (`West -> East` / `East -> West`) via its panel or a multitool (`inverted`). Its panel displays live inlet line, internal chamber, and outlet line readings alongside both pressure dials. Once engaged (panel or `engaged = true`), it steps at 5 Hz (`0.2 s`), heating held `uf6` nonlinearly (`100·n² + 600·n` W) and advancing through `standby` / `subcritical` / `critical` / `overheated` / `supercritical` while its panel is shut. Shut, its peephole and room light show the heating power, its pips the thermal band and its needle the chamber's pressure; open, broken or destroyed it shows none of them (`content/lib/process/reflection_chamber_look.luau` holds the levels). |
| `evaporator` | A powered 5 L jar on an East/West `l3` pair, inlet west and gas outlet east (a ship can turn it), swapped by its panel or the map's `inverted`. Its stock element puts in up to 10 kW, is billed what it puts in, and gains power with a better laser. While switched on it takes a docked vessel's contents and the inlet's liquid and gas, heats them to its setpoint (450 K stock) and relieves gas alone to the outlet; nothing returns by either port. With no outlet pipe its gas goes back into a sealed docked vessel until that is full, or else into the room. The element cuts out at 500 kPa, and the jar bursts past 1,000 kPa. |
| `electrolyzer` | Splits liquid water, `2 H2O -> 2 H2 + O2`, on an East/West `l3` pair a ship can turn: water in on the west, both gases out together on the east, swapped by its panel or a multitool (`inverted`). It takes water from the docked beaker first, then the inlet pipe, and leaves anything else where it is. Ice counts as water; its melting comes out of the same power, so it splits about 3 % slower. The price of a mole follows the water's temperature (`content/lib/matter/water_energy.luau`): at 298 K, 287.1 kJ against the real 285.83, so 20 kW splits 0.070 mol (1.25 mL) a second into 0.104 mol of gas. The gas is made in a 5 L cell of its own, and one `relief` row lets it out up to 4,500 kPa and nothing back; switched off or unpowered, the cell keeps its gas. An open bay, an open panel or no power stops it; a full outlet or an input that is not water is a fault. With no outlet pipe its gas goes back into a sealed docked vessel until that is full, or else into the room, where a spark lights it (`docs/PETROCHEMISTRY.md`, The fuel gases). A cell heated past 6,000 kPa bursts. The numbers live in `content/lib/process/electrolyzer.luau`. |
| `stationary_tank` | A 2,500 L, 46,000 kPa reservoir on `l3` with four open mouths. The placement supplies its contents and starting pressure instead of a gas-specific prototype. |
| `canister` | A portable 2,000 L vessel. It arrives empty and shut; a placement may charge it with a blend and open it, and an unfastened open vessel releases into its room. |
| `dewar` | A portable 1,000 L liquid vessel rated to 2,500 kPa with a 1,200 kPa boil-off relief valve. Fastened to a connector port it equalizes liquid with the pipe run; loose and open it drains liquid at 0–50 L/s onto its tile, and open vessels can draw from or pour into it. |

The nine binary inline pipe devices (`digital_valve`, `liquid_pump`,
`manual_valve`, `passive_gate`, `pressure_valve`, `pump`, `temperature_gate`,
`temperature_pump`, `volume_pump`) declare `one_per_tile = false` so they stack
across pipe layers (`tests/atmos/pipenet/fitting_layers_test.luau`). All 26
piping fixtures fasten onto `station_base` or `catwalk` (and stay installed if
a catwalk is removed; `docs/TURFS.md`). Submerged `radiator_pipe` coils raise
heat exchange from `0.1` to `0.7` at `0.10 m³` (100 L) of tile liquid
(`content/lib/thermal.luau`). The handheld `analyzer` opens a `MatterBlock`
modal and records structured inspection history receipts with substance swatches
instead of chat text (`tests/atmos/environment/analyzer_test.luau`).

Every property bag is an override. Omitted fields keep the prototype's
default, so a fixture can test one changed setting without silently inventing
the rest of a machine's state.

### `canister_air`

`content/blends/canister_air.luau` declares the pack's premixed canister
charge once, rather than creating a gas-specific canister roster. Tg's
90-atmosphere maximum and `filled = 0.5` give a 45-atmosphere 21/79 mixture
at 293.15 K. `n = P/(R·T)` gives 1870.8 mol per cubic meter, split into
392.87 mol `o2` and 1477.94 mol `n2` per m³. The blend is authored as a density
with `amount = "per_m3"`, so the 2 m³ vessel holds 3741.6 mol and reads the
same 4559.6 kPa.

Other blends such as `co2_23000kpa` and `n2_5000kpa` are independent authored
recipes. Their pressure and phase behavior belongs to the substance and matter
systems, not to a canister or tank prototype.

## Tuning

`content/tuning.luau` overrides the engine's feel constants (out-of-range values fall back to engine defaults with a warning):

| key | value | what reads it |
|---|---|---|
| `hazard` | bands table | what a powered vent or scrubber reports about its own tile |
| `power.pipe_device_w` / `cord_range` | `25` W / `10` tiles | standby floor for active pipe devices (`docs/POWER.md`) and power cord reach |
| `pipe.length_volume_m3` | `0.070` m³ | per-length share of a pipe run's volume |
| `wind_slide_pa` / `wind_drag_pa` | `0.3` / `0.15` Pa | dynamic pressure thresholds for sliding items and dragging bodies |
| `stir_mob_mps` / `stir_throw_scale` | `0.02` / `0.01` | air stirred by walking bodies and thrown items |
| `vessel_tile_coeff` / `vessel_tile_deadband_k` | `0.02` / `0.5` K | loose vessel heat exchange with its tile |

## Focused coverage

These specs exercise the contracts through the player-facing world seam; they
are not a claim that one map assembles a station-scale department:

- `tests/atmos/environment/room_devices_test.luau` checks room↔pipe transfer,
  scrubber filtering and injector delivery in small inline worlds.
- `tests/atmos/environment/scrubber_floor_test.luau` checks the pack-specific
  whole-air floor and the distinction between return and siphon positions.
- `tests/atmos/environment/canister_test.luau` checks canister→pipe→vent→room
  supply and recovery after a breach; `canister_water_test.luau` checks a
  liquid charge, headspace and vapor behavior.
- `tests/atmos/liquid/dewar_test.luau` checks `dewar` connector-port liquid
  equalization, gas headspace isolation, handheld vessel drawing and pouring,
  volumetric drain and fill-band sprites, and boil-off relief versus rupture;
  `tests/atmos/liquid/liquid_pump_test.luau` checks liquid-only pumping, 9,000 kPa
  block/fault, overclock spill, scaled power billing, and wrench round-trip.
- `tests/atmos/pipenet/stationary_tank_test.luau`, `tank_fill_test.luau`,
  `tank_flow_test.luau`, `tank_mouths_test.luau`, `heat_exchange_test.luau`
  (submerged `radiator_pipe`), and `tests/construction/catwalk_conduit_test.luau`
  (catwalk piping fixtures) check tanks, radiation, and deck mounts. `tests/maps/tank_row.ron`
  and `tank_row_test.luau` check seven independent substances without cross-talk.
- `tests/maps/cold_outpost.ron`, `tests/maps/flooded_alcove.ron`, and
  `tests/atmos/environment/implied_roof_and_cooling_loop_test.luau` assert
  authored ambient air, derived roofs, cooling loops, and liquid containment.
- `tests/maps/plant_loop.ron` and `tests/atmos/pipenet/plant_loop_test.luau`
  compose two legs of an air plant on one ward: stores→mixer→supply main→vent
  lifts a thin ward to breathable and holds it; scrubber→waste main→layer
  adapter→CO2 filter puts fouled CO2 in its own tank and nowhere else; a
  breached ward is held off by the vent and refills once resealed.
- `tests/atmos/process/reflection_chamber_test.luau` checks `reflection_chamber`
  East/West `l3` coupling vs North/South and `l2` isolation, one-way thermal
  siphon convection/relief, intake limit (`stop_kpa`) and release trigger
  (`target_kpa`) dials, live inlet/chamber/outlet port readouts, flow reversal
  (multitool, panel, placement), closed-loop natural circulation without
  external pumps, nonlinear `uf6` self-heating and thermal states, frame
  construction/panel gating, and overpressure rupture when its outlet backs up.
  `reflection_chamber_look_test.luau` beside it checks its glow, pips, needle and light.
- `tests/atmos/pipenet/evaporator_test.luau` checks `evaporator` feeding from a
  beaker, a piped inlet and a pump joined straight to it, its gas-only outlet, no backflow, swapped ports, faults
  and the picture of each condition.
- `tests/atmos/process/electrolyzer_test.luau` checks `electrolyzer` building,
  its picture in every state, 2:1 gas from the beaker, the inlet pipe and a pump joined straight to it, a dry
  one-way outlet, its faults, the swap, power loss and a burst cell.
- `tests/atmos/pipenet/phase_flush_test.luau` checks the four plumbing phase
  tools (`solid_scrubber`, `bilge_siphon`, `gas_bleeder`, `phase_lance`)
  flushing exposed pipenets and opted-in reservoirs (`canister`, `dewar`,
  `stationary_tank`, `reflection_chamber`) in repeating cycles onto the actor's
  tile via `lib/matter/phase_flush.luau`, while excluding non-opted-in vessels.

Not covered by any spec: a station-scale, multi-room plant staying stable; a
filter→injector→sealed-chamber path (filters and injectors are each checked
alone); and a valve isolating one leg of a RUNNING plant. For that last one,
`tests/atmos/environment/atmos_devices_test.luau` shows a shut manual valve
isolates a still main and `tests/atmos/pipenet/valve_variants_test.luau` its
layer and the digital valve's topology, both without a plant running.

The maps lane only parses, preflights and round-trips these documents. Actual
boot and tick/step behavior is asserted by the named specs, and the gate
proves each `tests/maps/` fixture was booted: `tools/map-fixture-coverage.mjs`
reads the spec run's `--json` report and fails unless every named spec ran
once, passed, and lists the fixture in its `maps_loaded` (a truncated list
fails; the engine's `docs/scripting/determinism-and-testing.md`). Every
fixture pinning standard gravity is also required in
`space_environment_test.luau`'s row. Before any spec runs, a source check
fails fast on a fixture no named spec's code names in `t.world_file`.
