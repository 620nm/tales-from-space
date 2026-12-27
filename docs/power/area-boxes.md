# The area boxes

The wall boxes an area control board makes: what each closes into, what it
keeps through its cover, the program that sheds its room, and its alarm.

Related: [The station's power](../POWER.md), `docs/LAPTOP.md` (how a laptop
reaches a program). Code: `content/lib/power/{area_box,area_power,area_power_panel,area_power_program}.luau`,
`reference/scripts/area_power.luau`, `tests/construction/area_box_test.luau`,
`tests/power/{shed_ladder,area_power_program}_test.luau`.

## What a box closes into

An area control board makes an open `area_box` of a wall frame, and closing
its cover with a crowbar decides which box it is by what is fitted then
(`lib/power/area_box.luau`, tg's cover and cell steps):

| network card | battery | box |
|---|---|---|
| yes | no | `access_point` |
| no | yes | `apc`, area power control |
| yes | yes | `apn`, area power and network |
| no | no | `apc_no_cell`, area power control without backup |

The map editor offers **Power storage** and **Network interface** under
**Parts** on every closed box. Selecting or clearing a part changes the
box according to the same table. Removing the card disconnects the box.
Undo restores its connections. A mains-only APC passes power while fed
and has no reserve when the feed stops.

A crowbar opens an unlocked box again with its parts still in it, and it
remembers its name, lock key, cable lines, files and `power` program. Closed on a
card alone it keeps that program idle until a battery is back; a `controller`
program does not outlast a power box, though its file does. A
screwdriver on the open box takes the board out, and its files and programs are
gone: a box built from that board starts on stock.

The cell is a real one: any `power_cell` or `battery` fits, and a box holds
exactly the charge its cell does.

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
so a full or empty cell is heard once. It shows the box's program, in slot
`power`, the cell's whole percent and the box's flags, and throws each class gate that
disagrees with the answer, in class order, with `sim.property.set` (`gates.<class>`).
The program is asked only when one of those moved; a sweep, every two seconds or
as long as it takes, finds an edited program and a run the tick could not afford. Its inputs and
answer are the head comment of `reference/scripts/area_power.luau`.

The stock program is tg's autoset (`apc_main.dm:637-664`, thresholds `:11`,
`:13`), one rung per class of `lib/load_classes.luau`. An empty slot, a fault and an
incomplete answer fall back to the same ladder in
`lib/power/area_power_program.luau`, which refuses to load when a class has no
rung or a rung names no class. A fitted but drained cell shuts every gate and it or a
tripped breaker raises the alarm, whatever a program says:

| cell | `equipment` | `lighting` | `environment` |
|---|---|---|---|
| 30% and over | on | on | on |
| under 30% | off | on | on |
| under 15% | off | off | on |
| empty | off | off | off |

So doors, vents, scrubbers, pumps and the air alarm keep running until
the cell is empty, which is tg's intent (`apc_main.dm:645-650`), while
machines drop at 30% and lights at 15%. Each write is a `DeliveryGateSet`
row under the script. The player operates the master breaker at the panel,
where the class rows are read-only. The [station AI](../STATION-AI.md)
can also open or close the main breaker of an online `apn` on its tree.
A tripped breaker refuses both remote commands. The network card gives
no remote control over cable routing, reserve settings or individual load
classes. An `apc` has no network interface.

An `apn` whose program says `say` sends `netmsg.power_report` when a flag turns,
when the cell fills or empties and otherwise per ten percent. The sweep sends it,
two boxes a tick, so a change across 150 boxes is out in 4 to 8 seconds at 20
ticks a second and takes at most a quarter of any tick's deliveries. A box holds
only its latest report, sends again one that reached nobody, and keeps the same
report as the message its network hears if it loses power.

Not yet ported: tg's charge-mode toggle (`apc_main.dm:61`, `:499-503`),
its manual per-channel override (`apc_power_proc.dm:118-123`), and its
emergency-lighting toggle, which keeps a room's fittings off their
cells (`apc_main.dm:537-543`, `light.dm:517`). With no override, a
quarantined area power fixture (the engine's
`docs/luau-api/runtime.md`) leaves every panel's class gates where they
stand for the rest of the shift.

## The power alarm

The same handler keeps `lunatic/tfs:power_alarm` on the panel, replicated
to `sight`. Stock raises it when the network is tripped or the cell is under
30%, and clears it only when the breaker is back and the cell is over 75%
(`apc_main.dm:15`, `:672-673`). Every raise and clear is an `EntityFieldSet` row
in the round record, and a spec reads it through `t.structure_at`'s
`vars`. The panel's window does not show it yet.
