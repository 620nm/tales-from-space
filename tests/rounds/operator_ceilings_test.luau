-- The game under low ceilings an operator may set
-- (`t.use_script_limits`, keys as `--script-limits`): the shift's long
-- timers re-arm in segments (lib/shift.luau `shift.arm`) and a closet
-- breakout waits in segments (lib/closets/breakout.luau), so both still
-- finish on time. Each world here boots under those limits.
local bench = require("@helpers/container_bench")

t.use_script_limits({ timer_delay_ceiling_secs = 300, do_after_ceiling_secs = 60 })

-- ---- a shift ends on time with every timer under five minutes ----
do
    local MAP = [==[(
        name: "low ceiling shift",
        legend: {
            '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
            '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        },
        levels: [
            (
                rows: [
                    "######",
                    "#....#",
                    "######",
                ],
                structures: [(1, 1, "player_spawn")],
            ),
        ],
        roof: [
            "......",
            "......",
            "......",
        ],
    )]==]
    t.world(MAP, 0)
    t.join("engineer")
    t.run_seconds(3601)
    local requests = t.ledger_rows("RoundEndRequested")
    assert(#requests == 1 and requests[1].applied == true, "the shift ended once, at its hour")
    assert(#t.ledger_rows("lunatic/tfs:shift_timer_refused") == 0, "every shift timer was armed")
    assert(#t.ledger_rows("ScriptError") == 0, "the shift handler never threw")
    local ends = 0
    for _, row in t.ledger_rows("TimerScheduled") do
        assert((row.delay_ms :: number) <= 300000, `every timer waits within the ceiling: {row.timer} {row.delay_ms} ms`)
        if row.timer == "lunatic/tfs:shift_end" then
            ends += 1
        end
    end
    assert(ends >= 12, `the hour was armed as a chain of segments: {ends}`)
end

-- ---- a welded locker still gives way after its 120 s in 60 s waits ----
do
    local occupant, engineer = bench.open("low ceiling breakout", "locker")
    bench.seal_occupant_in(occupant, engineer, "locker", false)
    bench.light_welder(engineer)
    bench.toggle_weld(engineer, "locker")
    local started = bench.push_and_start(occupant)
    bench.run_until(started + bench.breakout_ticks() + bench.LATCH_ORDER_TICKS)
    assert(bench.state_of(bench.HOLDER_X, bench.HOLDER_Y) == "open", "the locker broke open")
    assert(bench.tile_has_body(bench.HOLDER_X, bench.HOLDER_Y, occupant), "the occupant got out")
    assert(#t.ledger_rows(bench.BROKEN_OUT) == 1, "one break-out is recorded")
    assert(#t.ledger_rows(bench.LAPSED) == 0, "no wait lapsed under the ceiling")
end
