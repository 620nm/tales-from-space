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
`content/structures/power/{apc,apn,area_box,smes,grav_smes,light,life_support_power_unit}.luau`,
`content/fixtures/{apc,light,life_support_power_unit}.luau`,
`content/fixtures/power/{apn,area_box}.luau`,
`content/lib/power/{area_box,area_power,area_power_panel}.luau`,
`content/items/electronics/{battery,power_cell}.luau`, `content/lib/netmsg.luau`,
`content/items/tools/multitool.luau`, `tests/power/`.

## Load classes

The power network declares tg's three area channels
(`code/__DEFINES/machines.dm:3-5`) as its load classes, in this order
(`lib/load_classes.luau`, read by every caller that walks them), and
`equipment` is the default of any consumer that names none — tg's
machine default (`_machinery.dm:118`).

| class | tg | who draws on it |
|---|---|---|
| `equipment` | AREA_USAGE_EQUIP | every corded structure and machine naming none: `content/machines/*.luau`, `access_point`, `cadaver_chamber`, `freezer`, and the Bay-line `evaporator` and `steam_generator` and the `electrolyzer` (not tg atmospherics) |
| `lighting` | AREA_USAGE_LIGHT, `light.dm:12` | `light` |
| `environment` | AREA_USAGE_ENVIRON, `door.dm:16`, `atmosmachinery.dm:18`, `_air_alarm.dm:10` | `airlock`, `airlock_wide`, `windoor`, `windoor_secure`; `vent`, `bidirectional_vent`, `air_scrubber`, `air_injector`, `pump`, `volume_pump`, `liquid_pump`, `sump_pump`, `temperature_gate`, `temperature_pump`, `filter`, `mixer`, `thermomachine`; `air_alarm` |

### Powered atmospheric fixture draws

Each `atmos.watts` value is a **full-load ceiling** (scaled by `rate_lps / max_rate_lps × service` on rate-dialed fixtures, or `watts × service` on non-rate fixtures). Active-transfer fixtures bill their power-window average physical load (compression/flow work for gas, thermal rate for heat, moved-volume share for liquid) down to a `25 W` standby floor (`tuning.power.pipe_device_w`, capped at the fixture's ceiling). The script-driven `steam_generator` bills flat `atmos.watts` while on. `evaporator`, `electrolyzer` and `pyrolyzer` bill up to `atmos.watts` for their controls while on, and their element or cell as `light.watts`, only while it works. Unpowered fixtures (`manual_valve`, `passive_gate`, `pressure_valve`, `passive_vent`, `heat_exchanger`, `floor_drain`, `scupper`) draw 0 W and stay immune to power loss and silicon manipulation; `digital_valve` is likewise unpowered (`0 W`) while remaining remote-controllable.

| fixture | ceiling `watts` (stock ceiling) |
|---|---|
| `electrolyzer` | 100 W, and 20 kW while it splits water |
| `pyrolyzer` | 3000 W while its fire is lit, billed by its `light.watts`, beside 100 W for its controls and outlet valve |
| `volume_pump` / `air_injector` / `thermomachine` | 4500 W (4500 W) / 4000 W (1000 W @ 50 L/s) / 3500 W |
| `sump_pump` / `pump` / `steam_generator` | 2000 W (400 W @ 10 L/s) / 1500 W / 1200 W |
| `liquid_pump` / `filter` / `mixer`, `temperature_pump` | 800 W (160 W @ 10 L/s) / 600 W / 500 W |
| `air_scrubber` / `vent`, `bidirectional_vent` / `temperature_gate` | 400 W (10 W @ 5 L/s) / 150 W / 100 W |
| `evaporator` | 100 W controls, 1200 W element |

`utility_outlet_port` and `life_support_power_unit` draw on no load class: they pass whatever their cable carries. tg's high-volume vent is EQUIP (`vent_pump.dm:362-364`) and is not shipped. `air_sensor` declares no network and draws nothing.

## Between levels

Cable never joins across levels on its own, whatever lies between (glass,
a hole). The `power` kind `hub` (tg's multi-z cable hub, `power/multiz.dm:1-12`)
joins only a hub on the same channel directly above or below it; the pipe kind
`adapter` (tg's "Multi-Deck Adapter", `pipes/multiz.dm:2-60`) does the same for
gas. One channel per hub, unlike tg's all-layer hub; the adapter joins every
lateral side, unlike tg's one-mouth adapter. The coil's dial lays a hub
after its three lines; the dispenser and RPD dispense the adapter
(`tests/levels/vertical_links_test.luau`).

## Floor outlet covers and LSPU

Utility outlet ports are flush floor plates with a hinged lid (starting closed; empty-hand click toggles it, tools keep priority). Closing hides the six lamps, a power and a network one per cable layer, without changing delivery. Hovering an open port draws lines to visible devices: a green arrow (powered), an amber line with a flat end (plugged in, no power), a blue double line (networked through this port), green between blue lines (both), or faint dashed gray (in range only). The drawings are `content/connection_looks.luau`; the port's `hover_connections` rules pick one (the engine's `docs/looks/connections.md`).

`life_support_power_unit` (LSPU) is an inline manifold bolted onto `station_base` across all five pipe layers without mixing them (`fuse = "per_layer"`). It taps deck cabling on layers 1–3 and holds one `power_cell` behind a screwdriver panel (concealed while closed; cell + charge LED overlaid when open; editor `cell` picker). It delivers fallback power over attached pipenets in priority order (`direct wire -> UOP -> LSPU direct wire -> LSPU battery`), recharges from non-emergency surplus, and drives status LEDs plus dim color-coordinated ambient lights across all states (`powered_*` green, `battery_*` amber, `unpowered*` red/orange, blinking at 0.4 s when active/demanded), including while its panel is open (`tests/power/lspu_test.luau`).

## What each prototype stores

| prototype | declares | tg |
|---|---|---|
| `apc` / `apn` | `store.socket` on the fitted cell, `report`; `bridge.gates`. A mapped box holds a `battery` | `apc_main.dm:41-43` |
| `battery` | 1 MJ, charging at 10 kW | STANDARD_BATTERY_CHARGE (`power.dm:32`, `battery.dm:17`); 1%/s (`apc_main.dm:9`, `:708`) |
| `smes` / `grav_smes` | `store` 5 MJ, 200 kW in/out; `bridge.throttles` (`grav_smes` adds 3 kW `self_draw_w` for its 30-tile gravity field and four 3-layer edge ports) | five plain batteries (`machine_circuitboards.dm:374`, `battery.dm:17`); `smes.dm:26`, `:37` |
| `light` | `load_class = "lighting"`; `store` 1.2 kJ, charged and drained at 2 W | cell/emergency_light (`cell.dm:237`); LIGHT_EMERGENCY_POWER_USE (`lights.dm:2`, `power.dm:27`) |
| `power_cell` (tiers 1–5) | `power_cell` 10 kJ/500 W; `tier_2` 100 kJ/7.5 kW; `tier_3` 200 kJ/10 kW; `tier_4` 300 kJ/15 kW; `tier_5` 400 kJ/20 kW | STANDARD_CELL_CHARGE/RATE (`power.dm`), `cell.dm` base..bluespace |

Four choices differ from tg on purpose: a mapped area power box fits the plain 1 MJ battery full (tg: 2.5 MJ at 90%, `apc_main.dm:41-43`), SMES holds five plain 1 MJ cells full with 200 kW initial throttles (tg: five 10 MJ cells empty at 50 kW, `smes.dm:24,35`). Area power boxes overlay their cover lock (`apcox-1` locked, `apcox-0` open), charge screen, and class lamps (`apc_appearance.dm:49-61`); SMES wears input/output lamps and a five-segment bar (`smes.dm:144-150`, `:344-346`). Area power, SMES, and gravity battery panels share the compact single-row power line widget (`LINE N`, flow arrow / `DEAD`, direction buttons, `RSV` toggle).

## The area boxes

An area control board makes an open `area_box` of a wall frame, and closing
its cover with a crowbar decides which box it is by what is fitted then
(`lib/power/area_box.luau`, tg's cover and cell steps):

| network card | battery | box |
|---|---|---|
| yes | no | `access_point` |
| no | yes | `apc`, area power control |
| yes | yes | `apn`, area power and network |
| no | no | does not close |

A crowbar opens an unlocked box again with its parts still in it, and it
remembers its name, lock key and cable lines. A screwdriver on the open box
takes the board out. The cell is a real one: any `power_cell` or `battery`
fits, and a box holds exactly the charge its cell does.

`apc` carries no network, so nothing in its room is joined to anything: an
air alarm there colors no lights and a laptop finds no hub. Lights dim under
either box, because the box tells the lights on its own circuit
(`sim.flow.fed`), and a light that comes to another box takes that box's word
in place of the old one (`lib/light_flags.luau`). A box whose lock is shut
opens for no crowbar and gives no part to the part exchanger.

A saved map keeps each box's parts and the cell's charge
(`charge.power_cell_1`), and an open box's own parts, name, key and lines
(its `kept_*` rows).

## The panel ladder

`lib/power/area_power_panel.luau` answers `flow.store.done`, which the engine raises
for a `report` store on a real pass whose report changed (charge, feed,
reserve or trip): at most every two seconds and never at equilibrium,
so a full or empty cell is heard once. The boot pass is quiet, so a
panel booting low sheds on the first. It runs tg's autoset (`apc_main.dm:637-664`, thresholds
`:11`, `:13`) and throws each class gate that disagrees, in class
order, with `sim.property.set` (`gates.<class>`). The ladder is one rung per class of
`lib/load_classes.luau`, and the file refuses to load when a class has
no rung or a rung names no class:

| cell | `equipment` | `lighting` | `environment` |
|---|---|---|---|
| 30% and over | on | on | on |
| under 30% | off | on | on |
| under 15% | off | off | on |
| empty | off | off | off |

So doors, vents, scrubbers, pumps and the air alarm keep running until
the cell is empty, which is tg's intent (`apc_main.dm:645-650`), while
machines drop at 30% and lights at 15%. Each write is a `DeliveryGateSet`
row under the script. The ladder never throws the master: that switch is
the player's, in the panel's window, where the class rows are read-only.

Not yet ported: tg's charge-mode toggle (`apc_main.dm:61`, `:499-503`),
its manual per-channel override (`apc_power_proc.dm:118-123`), and its
emergency-lighting toggle, which keeps a room's fittings off their
cells (`apc_main.dm:537-543`, `light.dm:517`). With no override, a
quarantined area power fixture (the engine's
`docs/luau-api/runtime.md`) leaves every panel's class gates where they
stand for the rest of the shift.

## The power alarm

The same handler keeps `lunatic/tfs:power_alarm` on the panel, replicated
to `sight`: raised when the network is tripped or the cell is under
30%, cleared only when the breaker is back and the cell is over 75%
(`apc_main.dm:15`, `:672-673`). Every raise and clear is an `EntityFieldSet` row
in the round record, and a spec reads it through `t.structure_at`'s
`vars`. The panel's window does not show it yet.

## Running on reserve and lighting modes

`flow.store.done` drives both the box's dim state-colored ambient light
(disabled/black empty, `#E05A5A` idle with charge, `#5A96FA` charging,
`#5AC878` full — matching its emissive charge screen) and the room's
`low_power` flag whenever the panel is untripped and on reserve,
discharging, or supplied/charging from discharging finite storage
(`store.fed_from_storage`). Ceiling-tube priority (`fixtures/light.luau`):

| priority | condition | visual | grid draw |
|---|---|---|---|
| 1a | Air alarm `deadly` | softly pulsing red (`#FF2828`, 1.8 s, 0.25 floor), full reach | 5 W (2 W cell) |
| 1b | Air alarm `unbreathable` | steady blue (`#3060FF`, power 0.9), full reach | 5 W (2 W cell) |
| 2 | APC powered, generation-backed full or charging | tube color, full reach, power 1.0 | 40 W |
| 3 | APC powered, discharging or upstream storage (`low_power`) | tube color, full reach, power 0.45 | 18 W |
| 4 | Internal backup cell only (`source == "store"`) | dull amber (`#C87A28`), 0.25× reach, `max(0.5, 0.75×level)` | 0 W (2 W cell) |

Traditional fluorescent wattages (40 W / 18 W / 5 W) are set explicitly
via `light.watts`, decoupled from rendered falloff. Off-grid without a
hazard flag, a tube runs ten minutes off its 1.2 kJ cell at 2 W and
recharges at 2 W on `lighting` once fed (42 W total at full brightness).
The grayscale `light_layer` tints in linear light and pulses in phase
with the cast field when `pulse_period_s` is set.

## The multitool

Held to an open deck, the multitool reads `sim.segment_live` and says
which classes the cable carries, one authored sentence per set of
classes in class order (`items.multitool.carrying_*` in
`locale/en.json`), or that it is dead.

## Generators

The `generator` feeds 100 kW and the `solar` panel 8 kW. The
three-section steam turbine (`steam_inlet`, `steam_core`, `steam_exhaust`)
converts expanding water vapor into grid watts while cooling the exhaust
condenser; it has its own doc: [The steam turbine](power/steam-turbine.md).
