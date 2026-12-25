-- What a laptop held to a ceiling light shows of it and may set.
--
-- The light's own document is opened by the laptop (docs/LAPTOP.md) on
-- `CHANNEL`, with `ACTIONS` and `view`'s table; the acts come back to the light.
-- Anyone the engine lets hold that document open may set the light.
local light_flags = require("@lib/light_flags")
local light_program = require("@lib/light_program")

local light_page = {}

export type LightView = {
    color: string, -- "#RRGGBB", as set
    brightness: number, -- percent, whole, as set
    source: string, -- "grid", "store" (its own cell) or "none"
    watts: number, -- drawn now, from the grid or its cell; 0 while dark
    socket: light_flags.LightSocketState,
    faulted: boolean, -- its program's last run was no use
}

light_page.CHANNEL = "programming"
-- The acts and the longest value each takes.
light_page.ACTIONS = table.freeze({ light_color = 7, light_brightness = 3 })
local SET_KIND = "lunatic/tfs:light_set"
local PAGE_FIELDS = table.freeze({ light_flags.MEMORY, light_flags.FAULTED })

-- What the page shows of `light`, nil for a thing that is not one. `watts` is
-- its grid draw where the caller was just told it.
function light_page.view(light: Handle, watts: number?): LightView?
    if light.prototype ~= light_flags.PROTOTYPE then
        return nil
    end
    local emission, store = sim.light.read(light), sim.flow.store(light)
    if emission == nil or store == nil then
        return nil
    end
    local fields = sim.field.read(light, PAGE_FIELDS)
    local memory: light_flags.LightMemory? = fields[light_flags.MEMORY]
    local color, brightness, socket = light_flags.settings_of(emission, memory)
    local source = store.source or "none"
    local drawn = 0
    if socket == "ok" and source == "grid" then
        drawn = watts or emission.watts or 0
    elseif socket == "ok" and source == "store" then
        drawn = light_program.CELL_WATTS
    end
    return {
        color = color,
        brightness = (brightness * 100 + 0.5) // 1,
        source = source,
        watts = drawn,
        socket = socket,
        faulted = fields[light_flags.FAULTED] == true,
    }
end

-- An act off the page. A value the page cannot send changes nothing.
function light_page.on_act(ev: InteractionActPayload): boolean | { replaced: boolean }
    if ev.channel ~= light_page.CHANNEL then
        return { replaced = false }
    end
    local light, value = ev.subject, ev.value or ""
    local color: string? = nil
    local brightness: number? = nil
    if ev.action == "light_color" then
        if not light_program.is_color(value) then
            return true
        end
        color = value:upper()
    elseif ev.action == "light_brightness" then
        local percent = if value:find("^%d+$") then tonumber(value) else nil
        if percent == nil or percent > 100 then
            return true
        end
        brightness = percent / 100
    else
        return { replaced = false }
    end
    sim.ledger.record({
        kind = SET_KIND,
        fields = { light = light, by = ev.actor, color = color, brightness = brightness },
    })
    light_flags.adjust(light, { color = color, brightness = brightness })
    return true
end

return light_page
