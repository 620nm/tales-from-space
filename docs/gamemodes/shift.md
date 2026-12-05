# The shift

*The hour both modes share: the `rules.shift` table and the `content/lib/shift.luau` handlers that interpret it. The mode split is [Game modes](../GAMEMODES.md).*

Both modes declare the same `rules.shift` table and bind the same two handlers.
`rules.shift` is pack data the engine never reads — `content/lib/shift.luau` is
its sole interpreter, and the mode files are its only callers.

```luau
shift_minutes = 60,
grace_seconds = 30,
warnings = { 600, 300, 60 },   -- seconds of shift REMAINING
announcer = "Charter Command",
channel = "Common",
```

The hour is this pack's opinion under every mode, so it lives in one library.
Free Build ends on the same hour deliberately: a sandbox whose map never
refreshes is a sandbox nobody can reset, and an exception would be a second
answer to when a round ends.

**Each `warnings` entry is seconds of shift REMAINING**, so `600` announces ten
minutes out. On `round.start`, `shift.on_start` schedules round-scoped long
timers (`lunatic/tfs:shift_warning_timer` keyed per warning mark and
`lunatic/tfs:shift_end` for the closing deadline). `content/main.luau` declares
those timers and routes `timer.fire` to `shift.on_timer_fire`, which announces
each warning mark once and calls `sim.round.finish({ grace_seconds })` at the
closing deadline. `shift.on_end` cancels any unspent shift timers on `round.end`
(so an early end announces no warning during grace) and says the closing line.

`shift.validate` runs at definition time under the script host, so a bad number
is a `--load-only` failure rather than a shift that quietly never ends. It
refuses a non-whole `shift_minutes` outside 1..1440, a `grace_seconds` outside
0..120, a sparse or repeating `warnings` list, a mark that is not a whole minute
of remaining time inside the shift, and an empty `announcer` or `channel`.

### Who hears it

`announcer` and `channel` must be the pair `mod.toml`'s `[notifications]` block
declares — `Charter Command` on `Common`. Delivery is `sim.message.notify` to
the `lunatic/tfs:round` audience (`content/audiences.luau`), which resolves to
`sim.query.minds()`: every continuity identity the round minted, so a player who
ghosted or is watching without a body still hears the shift end.

The three lines are catalog keys, whole sentences with their facts as
placeholders (`docs/WORDS.md`): `lunatic/tfs:shift_warning`,
`lunatic/tfs:shift_final_minute` and `lunatic/tfs:shift_over`. "In one minute"
is its own key rather than a plural with a one in it.

`mod.toml` selects `lifecycle.timer` and `lifecycle.round_end` in
`native_edges` for these handlers (`lifecycle.clock` remains selected for
`space_station`'s job board and IV lifecycle). `space_station` also refreshes
its `crew` participant screen on `round.start` (`content/lib/crew/join_board.luau`),
while `free_build` installs no join board.
