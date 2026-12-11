# The gas turbine

*tg's gas turbine as this pack builds and runs it. The rest of the pack's
power choices are [the station's power](../POWER.md).*

tg's gas turbine (`code/modules/power/turbine/`) stands in three sections
along one line: the inlet compressor behind the core rotor, the outlet
ahead, each built on a machine frame from its board and its one part
(`lib/power/gas_turbine.luau`); the vendor sells the boards and tier-one
parts. A screwdriver opens or shuts a stopped section's panel; open, a
wrench turns it a quarter clockwise (`lib/power/gas_turbine_wrench.luau`,
`_machinery.dm:1069-1077`) and a crowbar takes it apart. A whole line links
silently; a bare hand on the shut rotor checks it in tg's order
(`turbine.dm:497-559`). An open panel unlinks the line.

The rotor and its computer are device-network endpoints: on the same hub the
rotor advertises `turbine.control`; an empty hand opens a console window
listing that hub's working turbines to link between and drive over the service
a controller guest automates, and only a sender on the rotor's hub is answered
([controllers](../scripting/controllers.md); `lib/power/gas_turbine_{console,service}.luau`).
Its switch (`lib/power/gas_turbine_run.luau`) starts a linked, unwrecked rotor
and refuses a stop above 1000 rpm (`turbine_computer.dm:94`); a rotor mapped
`running` starts its first run once its line links at boot. Each section is a
sealed vessel of tg's 1000/3000/6000 L and, running, runs a task on its own
tile, a tick apart in flow order, for tg's 2 s pass (`turbine.dm:625-685`,
`lib/power/gas_turbine_turns.luau`). Completion beats hold each downstream
stage until every upstream heat chunk has landed, and hold the next check
until the previous exhaust finishes. The compressor draws once per beat, and
any section loss after a yield halts the line before more gas or output moves:
the compressor draws the tile behind, the
outlet exhausts ahead and sets the rotor, a source (`output_w`) feeding the
cable under it, to `rpm × 4.5` W, leased for three passes, so turns canceled
outright stop feeding within them. Removing any running section halts the
line, dresses every survivor shut and ends the rotor's output lease. Condensed
matter reduces physical gas headspace; a holder with none pumps no gas and does
no expansion work. Heat wears it (`:634-662`) to an alarm on
the engineering channel with tg's alert at 30 tiles, then a blast as big as
the shaft is fast (`:646-659`). A shut rotor feeds 0 W. Heat chunks and stage
completions stamp progress and renew an active output lease; a run with no
progress for two passes reads stopped, the switch restarts it, and a start it
refuses, its line broken or the rotor wrecked, halts it.
