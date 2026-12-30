# The shift

*The hour both modes share: the `rules.shift` table and the `content/lib/shift.luau` handlers that interpret it. The mode split is [Game modes](../GAMEMODES.md).*

Both modes declare `rules.shift`. The shift lasts 60 minutes. In Space
Station the first successful `player.join.done` starts the clock on the
same tick as the first cohort spawn. Preparation takes no shift time.
Free Build starts its clock on `round.start` and keeps 30 seconds of grace
after the closing message. Space Station requests zero grace.

`content/lib/shift.luau` arms separate round timers for closing, warnings
and the [departure service](#passenger-flights-in-space-station). Each deadline counts from
the same tick. A short operator timer limit splits a wait into segments.
`round.end` cancels remaining timers, including on an early end.

Warnings count down the last 10, 5 and 1 minutes. On maps with service B,
the first warning gives its arrival time instead. The service stages its
engines and doors ahead of each deadline. The round ends on its own timer
even if a ship cannot land.

`shift.validate` checks the mode at definition time. The duration must be
1–1440 whole minutes, grace 0–120 whole seconds, and warning marks distinct
whole minutes strictly inside the shift, expressed in seconds remaining.

## Passenger flights in Space Station

Each passenger service runs only on a map with its own [berths](../SHUTTLE-ROUTES.md).
The crew cannot redirect a scheduled flight by console or helm. A delayed
[landing warning](../SHUTTLES.md#under-a-landing-ship) postpones that touchdown.
The departure and shift deadlines still count from the first spawn.

| Shift time | Service |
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
the `lunatic/tfs:round` audience (`content/audiences.luau`), which resolves to
`sim.query.minds()`: every continuity identity the round minted, so a player who
ghosted or is watching without a body still hears the shift end.

The lines are catalog keys, whole sentences with their facts as
placeholders (`docs/WORDS.md`): `lunatic/tfs:departure_notice`, `lunatic/tfs:shift_warning`,
`lunatic/tfs:shift_final_minute` and `lunatic/tfs:shift_over`. "In one minute"
is its own key rather than a plural with a one in it.

`mod.toml` selects `lifecycle.timer` and `lifecycle.round_end` in
`native_edges` for these handlers (`lifecycle.clock` remains selected for
`space_station`'s job board and IV lifecycle). `space_station` also refreshes
its `crew` participant screen on `round.start` (`content/lib/crew/join_board.luau`),
while `free_build` installs no join board.
