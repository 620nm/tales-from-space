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
-- `may_configure_atmos`): every press is refused while `controller`
-- names an address.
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

type Row = { value: any }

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
            table.insert(out, held)
        end
    end
    if not had then
        table.insert(out, key)
    end
    return out
end

local function act(ev: any): any
    local now = sim.property.read(ev.subject)
    if now == nil or ACTIONS[ev.action] == nil then
        return true
    end
    local controller = now.controller :: Row?
    if controller ~= nil and controller.value ~= nil then
        return { refused = CONTROLLED }
    end
    local values: { [string]: any } = {}
    local action = ev.action :: string
    local text = if type(ev.value) == "string" then ev.value else ""
    if action == "on" or action == "whole_air" then
        values[action] = not (now[action] :: Row).value
    elseif action == "filter" then
        values.filter = flipped((now.filter :: Row).value, text)
    elseif action == "service" then
        values.service = text
    else
        local number = tonumber(text)
        if number == nil then
            return true
        end
        values[action] = number
    end
    sim.property.set({ subject = ev.subject, values = values })
    sim.sound.play({ sound = "click", at = ev.at })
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
