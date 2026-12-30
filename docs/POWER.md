# The station's power

What this pack chose about electricity: which load class each consumer
draws on, what the panels, banks and fittings store, the ladder a panel
runs as its cell drains, the alarm it raises, and what a fitting looks
like on its own cell.

The MECHANISM — cable layers and ports, the cadenced balance (default 2 s),
outlets and cords, stores, gates and load classes — is the engine's, and is not
restated here: read the engine checkout's `docs/POWER.md` and its
children (`docs/power/stores.md`, `docs/power/load-classes.md`,
`docs/power/topology.md`, `docs/power/cords-and-doors.md`). An older
citation of "docs/POWER.md, Outlets and cords" or "Layers and ports"
names that engine doc. This file owns only what THIS pack chose.

Sources: `content/compositions.luau`, `content/lib/load_classes.luau`,
`content/structures/power/{apc,apc_no_cell,apn,area_box,smes,grav_smes,grav_smes_wreck,grounding_rod,light,life_support_power_unit}.luau`,
`content/fixtures/{apc,light,life_support_power_unit}.luau`,
`content/fixtures/power/{apc_no_cell,apn,area_box,grav_smes,grounding_rod}.luau`,
`content/lib/{electrocution,tesla_arc,netmsg}.luau`,
`content/lib/power/{area_box,area_power,area_power_panel,area_power_program,grav_battery_tuning,grav_smes_run,grav_quench}.luau`,
`content/items/electronics/{battery,power_cell}.luau`, `content/items/tools/multitool.luau`, `tests/power/`.

## Load classes

The power network declares tg's three area channels
(`code/__DEFINES/machines.dm:3-5`) as its load classes, in this order
(`lib/load_classes.luau`, read by every caller that walks them), and
`equipment` is the default of any consumer that names none — tg's
machine default (`_machinery.dm:118`).

| class | tg | who draws on it |
|---|---|---|
| `equipment` | AREA_USAGE_EQUIP | every corded structure and machine naming none: `content/machines/*.luau`, `access_point`, `cadaver_chamber`, `freezer`, `chem_heater`, `evaporator`, `electrolyzer`, `pyrolyzer`, [`matter_conveyor`](MATTER-VAULT.md#upgrades), `conveyor_belt` (100 W a tile, billed at the one outlet its run is plugged into) and `suit_storage_unit` (2.5 kW more while it charges what it holds) |
| `lighting` | AREA_USAGE_LIGHT, `light.dm:12` | `light` |
| `environment` | AREA_USAGE_ENVIRON, `door.dm:16`, `atmosmachinery.dm:18`, `_air_alarm.dm:10` | `airlock`, `airlock_wide`, `blast_door`, `shutters`, `firelock`, `firelock_edge`, `windoor`, `windoor_secure`; `vent`, `bidirectional_vent`, `air_scrubber`, `air_injector`, `pump`, `volume_pump`, `liquid_pump`, `sump_pump`, `temperature_gate`, `temperature_pump`, `filter`, `mixer`, `thermomachine`; `air_alarm` |

### Powered atmospheric fixture draws

Each `atmos.watts` value is a **full-load ceiling** (scaled by `rate_lps / max_rate_lps × service` on rate-dialed fixtures, or `watts × service` on non-rate fixtures). Active-transfer fixtures bill their power-window average physical load (compression/flow work for gas, thermal rate for heat, moved-volume share for liquid) down to a `25 W` standby floor (`tuning.power.pipe_device_w`, capped at the fixture's ceiling). `evaporator`, `electrolyzer` and `pyrolyzer` bill up to `atmos.watts` for their controls while on, and their element or cell as `light.watts`, only while it works. Unpowered fixtures (`manual_valve`, `passive_gate`, `pressure_valve`, `passive_vent`, `heat_exchanger`, `floor_drain`, `scupper`) draw 0 W and stay immune to power loss and silicon manipulation; `digital_valve` is likewise unpowered (`0 W`) while remaining remote-controllable.

| fixture | ceiling `watts` (stock ceiling) |
|---|---|
| `electrolyzer` | 100 W, and 20 kW while it splits water |
| `pyrolyzer` | 3000 W while its fire is lit, billed by its `light.watts`, beside 100 W for its controls and outlet valve |
| `volume_pump` / `air_injector` / `thermomachine` | 4500 W (4500 W) / 4000 W (1000 W @ 50 L/s) / 3500 W |
| `sump_pump` / `pump` | 2000 W (400 W @ 10 L/s) / 1500 W |
| `liquid_pump` / `filter` / `mixer`, `temperature_pump` | 800 W (160 W @ 10 L/s) / 600 W / 500 W |
| `air_scrubber` / `vent`, `bidirectional_vent` / `temperature_gate` | 400 W (10 W @ 5 L/s) / 150 W / 100 W |
| `evaporator` | 100 W controls, element up to 10 kW with stock parts, billed as the heat it puts in |

The reaction chamber (`chem_heater`) is no pipe device: a corded structure drawing the appliance's 100 W, and through its `light.watts` the work of its element, up to 1.5 kW with a stock laser. Cooling moves the vessel's heat into the room's air, free above room temperature and at a tenth of the Carnot limit below it, so a very cold dial cools very slowly.

`utility_outlet_port` and `life_support_power_unit` draw on no load class: they pass whatever their cable carries. tg's high-volume vent is EQUIP (`vent_pump.dm:362-364`) and is not shipped. `air_sensor` declares no network and draws nothing.

## Between levels

Place a **Deck Spine** on the lower deck and a **Deck Hatch**
at the same coordinates one deck above. One pair carries all three power
lines and all five pipe layers. Each channel joins only its counterpart.
A reversed pair, two Spines or two Hatches leave the decks separate.
Ordinary cables and pipes never join vertically, even through an opening.
The fitting continues the paint of each visible pipe at its mouth. Cable
jackets keep their layer colors of red, yellow and blue. The Spine shows
the bare copper at the end of each connected cable.

The pipe dispenser sells both fittings. Install one by hand on an open deck
with the incoming line on your side, or choose its mouth on the RPD compass.
Auto faces the builder, defaulting south without a shared cardinal edge.
The two mouths can face different directions. The fitting takes no paint or
layer setting. Any occupied channel blocks installation. The cable coil
cycles through yellow, blue and red.

Use a wrench on any part to lift the whole fitting and recover one item.
A floor tile used directly on the fitting covers it. See [deck covers](TURFS.md)
and the power and gas checks in `tests/levels/vertical_links_test.luau`.

## Floor outlet covers and LSPU

Utility outlet ports are flush floor plates with a hinged lid (starting closed; empty-hand click toggles it, tools keep priority). Closing hides the six lamps, a power and a network one per cable layer, without changing delivery. Hovering an open port draws lines to visible devices: a green arrow (powered), an amber line with a flat end (plugged in, no power), a blue double line (networked through this port), green between blue lines (both), or faint dashed gray (in range only), plus a faint dashed perimeter around its cord reach (`cord_perimeter`). The drawings are `content/connection_looks.luau`; the port's `hover_connections` rules pick one (the engine's `docs/looks/connections.md`).

`life_support_power_unit` (LSPU) is an inline manifold bolted onto `station_base` across all five pipe layers without mixing them (`fuse = "per_layer"`). It taps deck cabling on layers 1–3 and holds one `power_cell` behind a screwdriver panel (concealed while closed; cell + charge LED overlaid when open; editor `cell` picker). It delivers fallback power over attached pipenets in priority order (`direct wire -> UOP -> LSPU direct wire -> LSPU battery`), recharges from non-emergency surplus, and drives status LEDs plus dim color-coordinated ambient lights across all states (`powered_*` green, `battery_*` amber, `unpowered*` red/orange, blinking at 0.4 s when active/demanded), including while its panel is open (`tests/power/lspu_test.luau`).

## What each prototype stores

| prototype | declares | tg |
|---|---|---|
| `apc` / `apn` | `store.socket` on the fitted cell, `report`; `bridge.gates`. A mapped box holds a `battery` | `apc_main.dm:41-43` |
| `apc_no_cell` | Gated pass-through on grid power only, no storage | [Area boxes](power/area-boxes.md) |
| `battery` | 1 MJ, charging at 10 kW | STANDARD_BATTERY_CHARGE (`power.dm:32`, `battery.dm:17`); 1%/s (`apc_main.dm:9`, `:708`) |
| `smes` | `store` 5 MJ, 200 kW in/out; `bridge.throttles` | five plain batteries (`machine_circuitboards.dm:374`, `battery.dm:17`); `smes.dm:26`, `:37` |
| `grav_smes` | `store` 1–50 MJ dynamic (1 MJ dry/initial), 200 kW in/out, 3 kW `self_draw_w` (30-tile gravity field), four 3-layer ports, 1,000 L unified canister (`port_cells = {1,5,7,3}` N/E/S/W, `vent_cell = 1`) | pack-original cryogenic bank (`lib/power/grav_battery_tuning.luau`) |
| `light` | `load_class = "lighting"`; `store` 1.2 kJ, charged and drained at 2 W | cell/emergency_light (`cell.dm:237`); LIGHT_EMERGENCY_POWER_USE (`lights.dm:2`, `power.dm:27`) |
| `power_cell` (tiers 1–5) | `power_cell` 10 kJ/500 W; `tier_2` 100 kJ/7.5 kW; `tier_3` 200 kJ/10 kW; `tier_4` 300 kJ/15 kW; `tier_5` 400 kJ/20 kW | STANDARD_CELL_CHARGE/RATE (`power.dm`), `cell.dm` base..bluespace |

Four choices differ from tg on purpose: a mapped area power box fits the plain 1 MJ battery full (tg: 2.5 MJ at 90%, `apc_main.dm:41-43`), SMES holds five plain 1 MJ cells full with 200 kW initial throttles (tg: five 10 MJ cells empty at 50 kW, `smes.dm:24,35`). Area power boxes overlay their cover lock (`apcox-1` locked, `apcox-0` open), charge screen, and class lamps (`apc_appearance.dm:49-61`); SMES wears input/output lamps and a five-segment bar (`smes.dm:144-150`, `:344-346`). Area power, SMES, and gravity battery panels share the compact single-row power line widget (`LINE N`, flow arrow / `DEAD`, direction buttons, `RSV` toggle).

## The area boxes

What an area control board makes of a wall frame, how a box keeps its parts and
its program through its cover, the ladder it sheds its room by and the alarm it
raises: [The area boxes](power/area-boxes.md).

## Running on reserve and lighting modes

`flow.store.done` drives both the box's dim state-colored ambient light
(disabled/black empty, `#E05A5A` idle with charge, `#5A96FA` charging,
`#5AC878` full — matching its emissive charge screen) and the room's
"circuit is low" word, which `light_flags.set_low` gives each light it feeds,
whenever the panel is untripped and on reserve, discharging, or
supplied/charging from discharging finite storage (`store.fed_from_storage`).

What a ceiling light burns is its program's, in slot `look`: stock is
`reference/scripts/light.luau`, whose header lists the inputs and the answer. It
runs when an input or the program changes, or on a beat it asked for, and
lights with the same program and inputs share one run a tick
(`lib/light_program.luau`). Stock answers, first match first:

| condition | visual |
|---|---|
| Air hazard `toxic` or `temperature` | red (`#FF2828`), pulsing softly (1.8 s, 0.25 floor), brightness 1 |
| Air hazard `pressure` or `oxygen` | steady blue (`#3060FF`), brightness 0.9 |
| On its own cell | dull amber (`#C87A28`), as bright as the cell drives |
| Its box runs on stored power | its set color, 0.45 of its set brightness |
| Otherwise | its set color and brightness |

An air warning below hazard reaches the program, and stock ignores it. The
light, never the program, says the price: 40 W times the brightness from the
grid, so 36 W for blue and 18 W dimmed. Its own cell gives a fixed 2 W, so there
anything it burns reaches a quarter as far and is held to
`max(0.5, 0.75 × level)`, the level in tenths. A slot that is empty, faults or
answers wrongly gets the stock look. A pulse is never quicker than a third of a
second, a beat never quicker than half a second, and one program may not ask
for both. Whatever asks, a light's look changes at most once in a third of a
second and settles on the last look wanted.

A handler relights only what its fuel reaches. A box going low marks its lights,
and one drain relights them from the next tick on, some 190 alike or 19 all
different in a tick.

A light heeds warnings only from the box above it and that box's own members.
It holds one row per alarm and cause, and drops a row 12 s after it was last
said (`lib/light_flags.luau`). Off-grid a tube runs ten minutes off its 1.2 kJ
cell and recharges at 2 W on `lighting` once fed (42 W total at full
brightness). A laptop held to a light sets its color and brightness.
The grayscale `light_layer` tints in linear light and pulses in phase
with the cast field when `pulse_period_s` is set.

## Conveyor belts

`conveyor_belt` tiles laid end to end join, bend by themselves and make one
powered, networked device: one plug, one address, one setting. The run has
power while any of its tiles reaches an outlet and starts as soon as it does.
What a control asked for outlasts a cut, and without gravity a belt moves
nothing. Someone buckled in does not ride (`lib/seats.luau`).

A `belt_button` (on and off) or `belt_lever` (forward, stop, reverse) joins one
belt within seven tiles, by a map link or by hand: the first press takes the
nearest powered belt and a multitool moves on to the next. Up to 16 may work a
belt and all show one position. A multitool's right click on the lever steps
the pace from 0.2 to 20 s a tile, and a screwdriver makes that lever one-way. A
controller program can switch a belt too
([controllers](scripting/controllers.md)). Numbers and handlers are
`lib/process/{belt,belt_controls}.luau`; `tests/process/belt_*_test.luau`.

## The multitool

Held to an open deck, the multitool reads `sim.segment_live` and says
which classes the cable carries, one authored sentence per set of
classes in class order (`items.multitool.carrying_*` in
`locale/en.json`), or that it is dead.

## Gravity battery cryostat, quench and arcing

`grav_smes` pairs a 50 MJ superconducting bank with an unpowered 1,000 L unified canister plumbed across all four cardinal emitter edges (`port_cells = {1, 5, 7, 3}` on L3, no pipe facing; `vent_cell = 1`; unbolting pipes vents all contents to 1 MJ). Any piped material enters, passes through, heats, leaks, relieves, and ruptures, while superconductivity scales with cold helium (`< 9.2 K`, `max(1 MJ, 50 MJ × (1 − (T/9.2)²) / (1 − (2.7/9.2)²))`: 50 MJ at 2.7 K, ~43 MJ at 4.22 K, ~13.3 MJ at 8 K, 1 MJ dry/non-helium or `T ≥ 9.2 K`; spawns at 1 MJ; explosive decompression still requires liquid helium `≥ 0.5 L`). Every 2 s — even in standby or blackout — the slow loop adds `100 W + 60 W/MJ` coil heat (billed to `store.charge_j`) plus `1,500 W/(L/s)` breach ambient heat inleak while the vessel sits below `293.15 K`, relieves gas above 1,200 kPa (or helium vapor boil-off ≥ 4.22 K), vents leaks, resyncs watches, and calls `Wrench` (`lib/power/grav_battery_tuning.luau`).

Crossing `store.charge_j > store.capacity_j` (`flow.store_excess.done` alone) forks on boilable liquid helium (`MIN_QUENCH_BOIL_L = 0.5 L`). Below 0.5 L (dry or gas-only), `grav_quench.luau` enters `"arcing"` and pulses excess charge every 1.5 s (up to 2.5 MJ, range 7, cutoff 100 kJ) through `tesla_arc.luau` and `electrocution.luau` (priority: anchored `grounding_rod` > shockable mob > station metal/turf; unanchored rods skipped; silicon bounces 7 tiles) until drained to 1 MJ, with zero blast and no wreck (escalating to warning if liquid arrives). At ≥ 0.5 L, it runs a cancelable 8 s warning (`standby_quench`/`active_quench`, `grav_quench_alarm`, `Wrench` radio, `grav_quench.warning`; cooling cancels; boiling dry drops into arcing), drops gravity (`grav_quench.begin`), drains charge, flash-boils liquid helium, ruptures vessel contents, tugs inward, turns into `grav_smes_wreck` (preserving facing), fires an unclamped decompression-only `18/37/39` blast (`39 × sqrt(boiled_L/1000)`, attributing `last_touched_by`, World Hold ≥500 tiles) that leaks nearby units into chain quenches, and emits `grav_quench.done`. `grounding_rod` (unanchored/anchored via wrench) attracts and safely grounds nearby arcs, reporting cumulative `grounded_j` on examine (`tests/power/tesla_arc_test.luau`).

## Generators

The `generator` feeds 100 kW and the `solar` panel 8 kW. The
three-section steam turbine (`steam_inlet`, `steam_core`, `steam_exhaust`)
converts expanding water vapor into grid watts while cooling the exhaust
condenser; it has its own doc: [The steam turbine](power/steam-turbine.md).
