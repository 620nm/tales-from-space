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
minutes out. `shift.on_second` counts `clock.second`, announces at each mark,
and calls `sim.round.finish({ grace_seconds })` on exactly the second
`shift_minutes` is up — exactly one second, because the clock keeps publishing
through the finalization grace and every later second would otherwise ask
again. `shift.on_end` says the closing line on `round.end`.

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

`mod.toml` selects `lifecycle.clock` and `lifecycle.round_end` in
`native_edges` for these handlers. `space_station` also refreshes its `crew`
participant screen on `round.start` (`content/lib/crew/join_board.luau`), while
`free_build` installs no join board.
