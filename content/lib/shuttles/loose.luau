-- What people read when a launch or a landing pulls a plug or tears a cable or
-- a pipe. The engine cuts them and names the things they joined. Each end speaks
-- for itself a moment later, only to whoever has it in sight.
local timings = require("@lib/shuttles/timings")

local loose = {}
loose.TIMER = "lunatic/tfs:shuttle_loose"
loose.MESSAGES = "lunatic/tfs:lib.shuttle.loose_"
loose.LINES = table.freeze({ "plug", "cable", "pipe" })
local SEEN_TILES = 7
-- One person may read ten lines at once, and a landing's dead come first.
local MAX_PLACES = 6

-- The line names nothing: a socket or a device can be hidden from someone who
-- sees its tile. A broadcast would reach no farther than the console that asked
-- for the move, so each viewer gets a line of their own.
local function tell(at: TileAddress, line: string): ()
    local message = sim.msg(loose.MESSAGES .. line, {})
    local viewers = sim.query.things({
        center = at,
        shape = { circle = { radius = SEEN_TILES } },
        filter = { placement = "placed", kind = "body" },
    })
    if viewers.next_cursor or viewers.cut_short then
        return
    end
    for _, viewer in viewers.rows do
        sim.message.send({ recipient = viewer, message = message, seen_at = at })
    end
end

-- One line for each place, however much comes loose there. A length parted from
-- the next one, `pipe` or `riser`, is no thing that a timer could follow aboard:
-- the end that stays is heard, and at once. Two doors that no longer cycle
-- together tear nothing.
function loose.moved(ev: MapsMoveRegionDonePayload): ()
    local told: { TileAddress } = {}
    for _, cut in ev.cut do
        if cut.kind == "cycle_link" then
            continue
        end
        local thing = cut.entity
        if not thing then
            if #told >= MAX_PLACES then
                return
            elseif not table.find(told, cut.at) then
                told[#told + 1] = cut.at
                tell(cut.at, "pipe")
            end
            continue
        end
        local line = if cut.kind == "cord" then "plug" else "cable"
        for _, joined in { thing, cut.other or thing } do
            local at = joined.tile
            if not at or table.find(told, at) then
                continue
            elseif #told >= MAX_PLACES then
                return
            end
            told[#told + 1] = at
            sim.timer.schedule({
                scope = joined,
                id = loose.TIMER,
                key = line,
                delay_seconds = timings.CUE_SECONDS,
            })
        end
    end
end

function loose.fire(ev: TimerFirePayload): ()
    local thing = ev.scope_entity
    local at = if thing then thing.tile else nil
    if at and ev.key then
        tell(at, ev.key)
    end
end

return table.freeze(loose)
