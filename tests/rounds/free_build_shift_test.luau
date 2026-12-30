-- Both modes keep the operator's shift length and their own warning marks.
-- A mark at or before start must never turn into an invalid timer.
type Countdown = { total_seconds: number, warnings: { number } }
local schedule = t.content_module("shift").schedule :: (number, { number }) -> Countdown
local marks = { 600, 300, 60 }
local shortest = schedule(1, marks)
assert(shortest.total_seconds == 60 and #shortest.warnings == 0)
local five = schedule(5, marks)
assert(#five.warnings == 1 and five.warnings[1] == 60, "only the final minute fits")
local ten = schedule(10, marks)
assert(#ten.warnings == 2 and ten.warnings[1] == 300 and ten.warnings[2] == 60)
local longest = schedule(1440, marks)
assert(longest.total_seconds == 86400 and #longest.warnings == 3, "all marks survive a short round")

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

-- Free Build starts the default hour on round start and keeps its own grace.
t.world(MAP, 0, "free_build")
local builder_clock = t.join()
t.run_seconds(3601)
assert(count(t.messages(builder_clock), "The shift is over.") == 1, "Free Build ends once")
local requests = t.ledger_rows("RoundEndRequested")
assert(#requests == 1 and requests[1].applied == true and requests[1].grace_seconds == 30)
assert(#t.ledger_rows("ScriptError") == 0, "and gets there without throwing")
assert(#t.ledger_rows("ScriptEffectRefused") == 0, "or refusing script effects past the end of the round")
assert(#t.ledger_rows("lunatic/tfs:shift_timer_refused") == 0, "every shift timer was armed")
