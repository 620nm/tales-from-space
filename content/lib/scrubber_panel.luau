-- The scrubber's window, for the air scrubber and the sump pump: a script
-- document drawn by ui/documents-scrubber.ts over the machine's declared
-- properties, which the engine streams beside the view (`live`) and
-- writes through `sim.property.set`, judged against the live machine.
-- The controls are the native panel's: the switch, the reach (tg's
-- `widenet`, billed per tile), the roster with its whole-phase switch, the
-- rate and, taking gas, the floor the bulk draw stops at.
--
-- A machine an air alarm has taken over is driven there, not here, as
-- the native panel rules (engine `sim/ui/settings.rs`
-- `may_configure_atmos`): this window refuses every press while
-- `controller` names an address. The rule is this pack's; the engine
-- writes a controlled machine if asked (lunatic docs/pack-ui/live-properties.md).
local scrubber_panel = {}

local LIVE = {
    "on",
    "whole_air",
    "filter",
    "service",
    "rate_lps",
    "floor_kpa",
    "line_kpa",
    "line_limit_kpa",
    "tile_kpa",
    "powered",
    "blocked",
    "controller",
}
-- No input on a switch; a substance key, a reach factor or a number as
-- text on the rest.
local ACTIONS: { [string]: number } = {
    on = 0,
    whole_air = 0,
    filter = 32,
    service = 4,
    rate_lps = 16,
    floor_kpa = 16,
}
local CONTROLLED = "lunatic/tfs:ui.scrubber.controlled_elsewhere"

type Row = { value: any, min: number?, max: number?, options: { string }? }

-- The prototypes' `sounds.toggle` and `sounds.adjust`, played only for a
-- press that changes something the machine allows.
local CLICK = "click"

-- The tool both machines' own transitions name (`transitions` in
-- structures/atmos/air_scrubber.luau and sump_pump.luau).
local FITTING_TOOL = "wrench"

-- A primary click opens the window, whatever is in hand but the tool
-- that lifts the machine, which goes to its own transitions.
local function open(ev: any, liquid: boolean): any
    local held = ev.implement :: Handle?
    if ev.gesture ~= "primary" or (held ~= nil and held.prototype == FITTING_TOOL) then
        return { replaced = false }
    end
    ui.open({
        viewer = ev.actor,
        owner = ev.subject,
        view = { kind = "scrubber", liquid = liquid },
        actions = ACTIONS,
        live = { keys = LIVE },
    })
    return true
end

-- The key set `now` with `key` flipped in it.
local function flipped(now: { string }, key: string): { string }
    local out: { string } = {}
    local had = false
    for _, held in now do
        if held == key then
            had = true
        else
            out[#out + 1] = held
        end
    end
    if not had then
        out[#out + 1] = key
    end
    return out
end

local MAX_FILTER_SUBSTANCES = 16

local function finite_number(text: string): number?
    local number = tonumber(text)
    if number == nil or number ~= number or number == math.huge or number == -math.huge then
        return nil
    end
    return number
end

local function act(ev: any): any
    local action = ev.action :: string
    if ACTIONS[action] == nil then
        return true
    end
    local now = sim.property.read(ev.subject, { "controller", action })
    if now == nil then
        return true
    end
    local controller = now.controller :: Row?
    if controller ~= nil and controller.value ~= nil then
        return { refused = CONTROLLED }
    end
    local values: { [string]: any } = {}
    local row = now[action] :: Row?
    if row == nil then
        return true
    end
    local text = if type(ev.value) == "string" then ev.value else ""
    local changes = true
    if action == "on" or action == "whole_air" then
        values[action] = not row.value
    elseif action == "filter" then
        if row.options == nil or table.find(row.options, text) == nil then
            return true
        end
        local next_filter = flipped(row.value, text)
        if #next_filter > MAX_FILTER_SUBSTANCES then
            return true
        end
        values.filter = next_filter
    elseif action == "service" then
        if text == row.value or row.options == nil or table.find(row.options, text) == nil then
            return true
        end
        values.service = text
    else
        local number = finite_number(text)
        if number == nil then
            return true
        end
        values[action] = number
        changes = number ~= row.value and number >= (row.min or number) and number <= (row.max or number)
    end
    if sim.property.set({ subject = ev.subject, values = values }) == nil and changes then
        sim.sound.play({ sound = CLICK, at = ev.at })
    end
    return true
end

-- Answer the window's click and presses on `behavior`.
function scrubber_panel.handle(behavior: any, liquid: boolean)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev)
        return open(ev, liquid)
    end)
    behavior:handle("interaction.act", { kind = "replace", route = "act" }, act)
end

return scrubber_panel
