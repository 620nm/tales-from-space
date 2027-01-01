# The shift

Both [game modes](../GAMEMODES.md) read the operator's
[`lunatic/tfs:shift_minutes`](../OPERATORS.md#join-and-shift-settings)
when the shift starts. The default is one hour. Live changes take effect
next round. In Space Station the first successful `player.join.done` starts the clock on the
same tick as the first cohort spawn. Preparation takes no shift time.
Free Build starts its clock on `round.start` and keeps 30 seconds of grace
after the closing message. Space Station requests zero grace.

`content/lib/shift.luau` arms separate round timers for closing, warnings
and the [departure service](#passenger-flights-in-space-station). Each deadline counts from
the same tick. A short operator timer limit splits a wait into segments.
`round.end` cancels remaining timers, including on an early end.

Warnings count down the last 10, 5 and 1 minutes. Only marks strictly
inside the shift fire. A five-minute shift gives just the one-minute
warning. The round ends on its own timer even if a ship cannot land.

`shift.validate` checks `rules.shift` at definition time. Grace must be
0–120 whole seconds and warning marks distinct positive whole minutes
expressed in seconds remaining.

## Passenger flights in Space Station

Each passenger service runs only on a map with its own [berths](../SHUTTLE-ROUTES.md).
The crew cannot redirect a scheduled flight by console or helm. A delayed
[landing warning](../SHUTTLES.md#under-a-landing-ship) postpones that touchdown.
The departure and shift deadlines still count from the first spawn.

B normally docks five minutes before closing and leaves two minutes
before closing. Its scheduled docking is at least 25 seconds from first
spawn and departure at least 15 seconds after scheduled docking. On a
one-minute shift that puts docking at 00:25 and departure at 00:40.
Each flight still needs time to stage, close the doors and warn the pad.

When B is scheduled, the ten-minute warning announces its arrival in
five minutes. If a short shift or late survey prevents this notice,
Charter Command announces B's approach as the inbound trip starts.

| Default shift time | Service |
| --- | --- |
| 00:00 | The lobby seats each assigned human in a separate harness aboard A. Station AI starts at its fitted host. |
| 00:10 | A lands. Click your seat to unbuckle and leave through the bow. The return sequence begins as soon as the last rider clears the ship. |
| 50:00 | Charter Command announces that B arrives in five minutes. |
| 55:00 | B lands for boarding. |
| 58:00 | B leaves, even with passengers still on the platform. |
| 60:00 | The round ends. |

Without A, humans use [direct placement](../MAP-MARKERS.md). If A fills up,
unassigned players can join from the crew screen. A late joiner can use a
free arrivals marker until A heads back, then joins on the station.

## Who hears it

`announcer` and `channel` must be the pair `mod.toml`'s `[notifications]` block
declares — `Charter Command` on `Common`. Delivery is `sim.message.notify` to
the `lunatic/tfs:round` audience (`content/audiences.luau`). Its
`sim.query.minds()` includes up to 256 Minds minted this round, including
observers and players watching without a body.

The lines are catalog keys, whole sentences with their facts as
placeholders ([Words](../WORDS.md)). The `lunatic/tfs:` keys are
`departure_notice`, `departure_approach`, `shift_warning`,
`shift_final_minute` and `shift_over`.

`mod.toml` selects `lifecycle.timer` and `lifecycle.round_end` in
`native_edges` for these handlers (`lifecycle.clock` remains selected for
`space_station`'s job board and IV lifecycle). `space_station` also refreshes
its `crew` participant screen on `round.start` (`content/lib/crew/join_board.luau`),
while `free_build` installs no join board.
