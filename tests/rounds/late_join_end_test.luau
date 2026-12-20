-- Late-join crew screen end-of-round lifecycle (`content/lib/crew/join_board.luau`):
-- `round.end` sets `round_over`, retiring participant documents for both seated
-- and bodiless sessions, hiding late-join buttons during grace, and stopping
-- `join_board.on_second` cleanly without `ScriptError` or `ScriptEffectRefused`
-- rows. Split from `tests/rounds/late_join_test.luau` so this 60-minute shift
-- run executes in parallel without carrying five active bodies through an hour
-- of idle ticks.
local MAP = [==[(
    name: "crew screen end bay",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#######",
            ],
            structures: [(1, 1, "player_spawn"), (2, 1, "player_spawn")],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==]

t.world(MAP, 11, "space_station")
local captain = t.connect()
local joiner = t.connect()

assert(t.prepare(captain, {
    name = "Alice Captain",
    choices = { ranked = { "captain" }, fallback = false },
}))
assert(t.ready(captain))
t.operator("start_now")
t.run_ticks(1)
assert(t.round_status().phase == "playing", "round enters playing phase")
assert(assert(t.body(captain)).animate, "cohort captain is seated")
assert(t.ui_document(captain, "crew") ~= nil, "seated player keeps crew document while playing")
assert(t.ui_document(joiner, "crew") ~= nil, "bodiless joiner holds crew document while playing")
assert(t.ui_tree(joiner) ~= nil, "bodiless joiner renders crew screen before shift end")

-- `round.end` sets `round_over`, retiring participant documents and stopping
-- `join_board.on_second` cleanly without `ScriptError` or `ScriptEffectRefused`
-- rows across shift end and grace.
local refused_before_end = #t.ledger_rows("ScriptEffectRefused")
for _ = 1, 12 do
    t.run_seconds(300)
    local _ = t.round_status()
end
t.run_seconds(5)
assert(t.round_status().phase == "ending", "shift reaches ending phase")
assert(t.ui_document(joiner, "crew") == nil, "round_over retires bodiless crew document during grace")
assert(t.ui_document(captain, "crew") == nil, "round_over retires seated crew document during grace")
assert(not pcall(function()
    t.ui_press(joiner, "job/assistant")
end), "grace UI exposes no late-join button")
assert(#t.script_errors() == 0, "zero script errors across shift and grace")
assert(
    #t.ledger_rows("ScriptEffectRefused") == refused_before_end,
    "zero refused script effects across round_over and grace"
)
