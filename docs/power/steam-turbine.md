# The steam turbine

*This pack's three-section Rankine steam turbine, its console, and its
downloadable laptop control app. The rest of the pack's power choices are
[the station's power](../POWER.md).*

## Construction

The turbine stands in three sections along one line: `steam_inlet` behind
`steam_core`, `steam_exhaust` ahead (1,000 L each). Each is built on a machine
frame from its board and one stock part (`lib/power/turbine.luau`); YouTool
(`tool_vendor`) sells the boards and tier-one parts. The assembly, panel and
console rules are tg's gas turbine's (`code/modules/power/turbine/`), which
this pack does not ship.

A screwdriver opens or shuts a stopped section's panel; open, a wrench turns it a quarter clockwise
(`lib/power/turbine_wrench.luau`, `_machinery.dm:1069-1077`) and a crowbar
takes it apart. A whole line links silently; a bare hand on the shut rotor
checks it in tg's order (`turbine.dm:497-559`). An open panel unlinks the line.

## Remote control, embedded app, and audit

`steam_core` and `turbine_computer` are device-network endpoints.
Each core advertises `turbine.control` (`lib/power/turbine_service.luau`),
which drives consoles, remote laptop apps, and controller guests alike
([controllers](../scripting/controllers.md)). An empty hand on
`turbine_computer` opens the console window listing that hub's working turbines
to select and drive (`lib/power/turbine_console.luau`).

Clicking a held, open, powered laptop onto `turbine_computer` or
`steam_core` authenticates `station.engineering` (from the actor's carried
access, the laptop's card slot, or silicon status), writes
`turbine_control.app` to the laptop's A: store (`lib/embedded_system.luau`,
`lib/laptop_apps.luau`), and clears any prior revocation for that laptop's MAC.
Consoles, same-hub laptops, and network-wide silicon laptops support
many-to-many remote control; the rotor stores up to 16 connected clients, 32
revoked MACs, and 32 audit entries (`lib/connected_clients.luau`), distinguishing
`root` console access from authenticated `user` and `silicon` actors.

A seated [station AI](../STATION-AI.md) can use the same service from
its own uplink across one connected device tree. The rotor checks the
live sender and consumes one matching order for the switch or regulator.
A successful change records the silicon operator and uplink address.
Replies to the AI omit the client roster and audit history. Only the
configured console and laptop clients can administer connections.

Both `turbine_computer` and `app.turbine_control` pin three tabs in the
window toolbar (`ui/documents-turbine.ts`, `ui/documents-embedded.ts`):

- **Control**: rotor telemetry, power switch, intake valve slider, and hub
  rotor candidates.
- **Networking**: endpoint network link state, Auto-discover toggle, nearby
  hubs (`lib/device_networking.luau`), and — for privileged viewers (same-hub
  embedded consoles, authorized same-hub laptops, and silicon) — Connected
  Clients with laptop disconnect/revoke.
- **Logs**: newest-first audit history merging rotor events and local device
  network logs, recording both turbine control actions (`start`, `stop`,
  `set_intake`) and client/network lifecycle events (`connect_client`,
  `disconnect_client`, `network_join`, `network_disconnect`).

## Lamps, gauge and rotor

The art is `assets/sprites/63-steam-turbine.ron`. Each section looks at its line once a second (`lib/power/turbine_look.luau`) and
wears the layers its reading calls for (`lib/power/turbine_layers.luau`).
A stack already worn writes no ledger row.

The core's screen and lamps are all blank while the line is not linked, a
panel is open, or the core has no power: no cable or a dead one, and no
output of its own. Lamps run from the player's left:

| Lamp | Shows |
|---|---|
| 1 | blue while the core is online on a device network |
| 2 | green while the run switch is on |
| 3 | blinking red for a blocked inlet or outlet tile, red for more pressure at the outlet, yellow for too little at the inlet |
| 4 | yellow from 90% of the rated temperature, red while heat does damage, blinking red then past 80% damage, green while damage heals |
| 5 | green while something takes the output, blinking green while some is left over, yellow while loads want more than is made |

The screen is red while heat does damage, green while the line feeds power
with lamp 3 dark, else yellow. The gauge works on any linked line, power or
not: far left for a blocked inlet or under 1 rpm, then evenly from 1 rpm to
5% of the rated speed. It shows what the inlet's pressure alone could make:
the parts count, the gas's kind and heat, the valve and the outlet do not.
The rotor turns slow under 5% of the rated speed, medium under half, fast
above, and reddens with its damage.

Lamp 5 compares everything the network's generators make with what its loads
want (`sim.flow.bus`, the engine's `docs/power/pass.md`), with a 2% margin.
A battery is not a load and not a generator. One that is charging uses up a
surplus, so the lamp is steady green until batteries are full. One that is
discharging does not hide a shortage, so the lamp is yellow though the lights
stay on. An overloaded network reads short and idle by turns, so a shortage
stays on the lamp for four seconds.

## Running and thermodynamics

The switch (`lib/power/turbine_run.luau`) starts a linked, unwrecked rotor
and refuses a stop above 1000 rpm (`turbine_computer.dm:94`); a rotor mapped
`running` starts its first run once its line links at boot. Running sections
step a tick apart in flow order on a 2 s pass (`turbine.dm:625-685`).
Completion beats hold each downstream stage behind upstream heat chunks and
hold the next check behind the previous exhaust. Removing any running section
halts the line, dresses survivors shut, and ends the rotor's output lease
(leased for three passes and renewed on progress; stalled runs read stopped
after two passes without progress). Heat wears the rotor (`:634-662`) to an
engineering-channel alarm (30-tile alert) and a shaft-speed-scaled blast
(`:646-659`). A shut rotor feeds 0 W.

The pass (`lib/power/steam_turbine_turns.luau`) meters gas
downhill by pressure, forwards gas and condensate through the three 1,000 L
stages, and converts only superheated or saturated `water:gas` (> 373.15 K)
expanding into a cooler, lower-pressure open condenser. Non-condensable gases
yield zero work and raise condenser back-pressure; a wall or liquid-full
exhaust tile blocks work; extracted electrical work is subtracted directly
from exhaust matter energy (First Law) and `output_w` scales by actual
elapsed pass duration (`tests/power/steam_turbine_test.luau`).
