-- One airlock cycle as a spec watches it: a press the guest accepted, then a
-- leaf at rest and bolted with the guest idle and the controller unfaulted.
local clock = require("@helpers/clock")
local atmos_cell = require("@helpers/atmos_cell")
local slot_rows = require("@helpers/slot_rows")
local cycle = {}
local FAULT = "The controller has stopped the airlock cycle."
-- The pump moves liters per second, so a chamber of 3 m3 cells takes three
-- times as long to pump down as a chamber of 1 m3 cells.
local TIMEOUT_SECS = 32 * atmos_cell.CELL_VOLUME_M3

-- A press mark: how many guest runs the ledger holds just before a press.
function cycle.mark(): number
    return #slot_rows.of("disl_run", "controller")
end

local function watch_rows(): { SpecLedgerRow }
    local rows: { SpecLedgerRow } = {}
    for _, row in ipairs(t.ledger_rows("machine_setpoint")) do
        if row.field == "pressure_watch_result" then
            table.insert(rows, row)
        end
    end
    return rows
end
-- The latest native pressure-watch completion, in kPa.
function cycle.pressure(): number?
    local rows = watch_rows()
    local row = rows[#rows]
    if row == nil then
        return nil
    end
    local value = row.value
    assert(type(value) == "number", "pressure watch reports a numeric result")
    return value
end
-- How many pressure watches have completed so far.
function cycle.watches(): number
    return #watch_rows()
end

-- Whether the guest handled a press after `since`; the door state checked by
-- the caller is the authoritative idle result. Transcript payloads are
-- bounded hashes and intentionally do not expose event map keys.
local function settled(since: number): boolean
    local runs = slot_rows.of("disl_run", "controller")
    return #runs > since
end

-- Step `step` ticks (4) at a time until the door at (x, y or 3) rests `open`
-- and bolted once the press marked `since` settled; `each` runs before
-- every step. The poll step is ticks; the give-up is TIMEOUT_SECS under
-- the booted round's rate. Fails as soon as `observer` hears the
-- controller stop the cycle; returns all `observer` heard.
function cycle.until_door(
    x: number,
    open: boolean,
    observer: number,
    since: number,
    each: (() -> ())?,
    step: number?,
    y: number?
): { string }
    step = step or 4
    y = y or 3
    local heard: { string } = {}
    for _ = 1, math.ceil(clock.deadline_ticks(TIMEOUT_SECS) / step) do
        if each then
            each()
        end
        for _, line in ipairs(t.messages(observer)) do
            table.insert(heard, line)
            assert(
                not line:find(FAULT, 1, true),
                "the controller stopped the cycle: " .. table.concat(heard, " | ")
            )
        end
        local d = assert(t.door_at(x, y), "the watched door exists")
        if d.open == open and d.latches.bolted and not d.moving and settled(since) then
            return heard
        end
        t.run_ticks(step)
    end
    local debug = {
        "sounds=" .. table.concat(t.sounds(observer), ","),
        "messages=" .. table.concat(heard, " | "),
    }
    for _, row in ipairs(t.ledger_rows("disl_fault")) do
        table.insert(debug, "fault=" .. tostring(row.fault) .. ":" .. tostring(row.message))
    end
    for _, row in ipairs(t.ledger_rows("script_error")) do
        table.insert(debug, "script=" .. tostring(row.file) .. ":" .. tostring(row.why))
    end
    for _, row in ipairs(t.ledger_rows("script_effect_refused")) do
        table.insert(debug, "effect=" .. tostring(row.effect) .. ":" .. tostring(row.why))
    end
    local runs = slot_rows.of("disl_run", "controller")
    table.insert(debug, "runs=" .. tostring(#runs) .. " since=" .. tostring(since))
    error(
        "door rest x="
            .. x
            .. " since="
            .. since
            .. " pressure="
            .. tostring(t.room_pressure(x, y))
            .. " "
            .. table.concat(debug, " | ")
    )
end

return cycle
