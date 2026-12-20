-- Free Build runs the same 60-minute shift clock on `content/lib/shift.luau`
-- as `space_station` (`tests/rounds/round_test.luau`), split into its own spec
-- so the two one-hour shift runs execute concurrently.
local MAP = [==[(
    name: "shift cell",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#....#",
                "######",
            ],
            structures: [(1, 1, "player_spawn"), (4, 1, "player_spawn")],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==]

local function count(messages: { string }, needle: string): number
    local n = 0
    for _, line in messages do
        if line:find(needle, 1, true) ~= nil then
            n += 1
        end
    end
    return n
end

-- The sandbox runs the same hour on the same library. Its point is the
-- map coming back fresh, and a mode whose shift was an exception would
-- be a second answer to when a round ends.
t.world(MAP, 0, "free_build")
local builder_clock = t.join()
t.run_seconds(3601)
assert(
    count(t.messages(builder_clock), "The shift is over.") == 1,
    "Free Build ends on the clock every other mode keeps"
)
assert(#t.ledger_rows("ScriptError") == 0, "and gets there without throwing")
assert(#t.ledger_rows("ScriptEffectRefused") == 0, "or refusing script effects past the end of the round")
assert(#t.ledger_rows("lunatic/tfs:shift_timer_refused") == 0, "every shift timer was armed")
