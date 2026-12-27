-- What the evaporator shows: one shut cabinet picture under a stack of
-- layers (assets/sprites/95-process-machines.ron) for its lamp, its element,
-- the liquid in its jar, the beaker in its bay and a brass nut on each side
-- that has a pipe. The `open` picture wears only the nuts and a wreck nothing.
-- The nuts are layers because an `atmos.mouth_cap` hides with a pipe under
-- the floor.
local evaporator_look = {}

-- What one look at a machine found. A liquid is its color, nil for none.
export type EvaporatorReading = {
    state: string,
    powered: boolean,
    -- What the element is putting in now, W; 0 while it is idle.
    heating_w: number,
    pipe_west: boolean,
    pipe_east: boolean,
    jar: string?,
    vessel: string?,
}

export type LayerStack = { layers: { string }, colors: { { layer: string, color: string } } }

local LIQUID = "evaporator_liquid"
local BOIL = "evaporator_boil"
local BUBBLES = "evaporator_bubbles"
local BEAKER = "evaporator_beaker_fill"
local HEATER = "evaporator_heater"
local LED_READY = "evaporator_led_ready"
local LED_WORKING = "evaporator_led_working"
local LED_FAULT = "evaporator_led_fault"
local FLANGE_WEST = "evaporator_flange_west"
local FLANGE_EAST = "evaporator_flange_east"

-- The room light of a lit element, range in tiles.
local HEATER_LIGHT = { color = "#F08A45", range = 1.5, power = 0.12 }
table.freeze(HEATER_LIGHT)
evaporator_look.HEATER_LIGHT = HEATER_LIGHT

-- Less liquid than this shows nothing, in mL.
local LEAST_SHOWN_ML = 0.5
-- A mixed color moves in steps, so a slowly changing mix does not redraw
-- the machine on every pass.
local COLOR_STEP = 17
local UNCOLORED = "#FFFFFF"
-- Water's own color is a gray that reads as gravel in a jar. These bring the
-- neutral layers to the cyan the art is drawn in: #4ea3c4 for the body of the
-- liquid, and near #c4eaf5 for its bubbles.
local WATER = "water"
local WATER_TINT = "#65D4FF"
local WATER_BUBBLES = "#C4EAF5"

-- Every layer an evaporator may wear, for its prototype to declare.
function evaporator_look.layers(): { string }
    return {
        LIQUID,
        BOIL,
        BUBBLES,
        BEAKER,
        HEATER,
        LED_READY,
        LED_WORKING,
        LED_FAULT,
        FLANGE_WEST,
        FLANGE_EAST,
    }
end

local function channel(color: string, first: number): number
    return tonumber(string.sub(color, first, first + 1), 16) or 255
end

local function color_of(
    reading: MatterRead,
    total: number,
    red: number,
    green: number,
    blue: number
): string?
    if total < LEAST_SHOWN_ML then
        return nil
    end
    local water = reading.contents[WATER]
    if water ~= nil and (water.liquid_ml or 0) * 2 > total then
        return WATER_TINT
    end
    local step = total * COLOR_STEP
    return string.format(
        "#%02X%02X%02X",
        (red / step + 0.5) // 1 * COLOR_STEP,
        (green / step + 0.5) // 1 * COLOR_STEP,
        (blue / step + 0.5) // 1 * COLOR_STEP
    )
end

-- The liquid color, optionally with condensed liquid and solid totals.
function evaporator_look.liquid_color(
    reading: MatterRead?,
    want_condensed: boolean?
): (string?, number, number)
    if reading == nil then
        return nil, 0, 0
    end
    local total, red, green, blue = 0, 0, 0, 0
    local condensed_ml, condensed_moles = 0, 0
    for _, entry in reading.contents do
        if want_condensed then
            condensed_ml += (entry.liquid_ml or 0) + (entry.solid_ml or 0)
            condensed_moles += (entry.liquid or 0) + (entry.solid or 0)
        end
        local ml = entry.liquid_ml
        if ml ~= nil and ml > 0 then
            local color = entry.color or UNCOLORED
            total += ml
            red += ml * channel(color, 2)
            green += ml * channel(color, 4)
            blue += ml * channel(color, 6)
        end
    end
    return color_of(reading, total, red, green, blue), condensed_ml, condensed_moles
end

-- What a machine with its panel on shows. With the bay shut the jar stands for
-- the docked vessel too, so a loaded machine never looks empty.
local function add_shut(
    reading: EvaporatorReading,
    layers: { string },
    colors: { { layer: string, color: string } }
): ()
    local state = reading.state
    local working = state == "working"
    local heating = working and reading.heating_w > 0
    local bay_open = state == "open_empty" or state == "open_beaker"
    local jar = if bay_open then reading.jar else reading.jar or reading.vessel
    if jar ~= nil then
        local liquid = if heating then BOIL else LIQUID
        layers[#layers + 1] = liquid
        colors[#colors + 1] = { layer = liquid, color = jar }
        if heating then
            layers[#layers + 1] = BUBBLES
            colors[#colors + 1] = { layer = BUBBLES, color = if jar == WATER_TINT then WATER_BUBBLES else jar }
        end
    end
    if state == "open_beaker" and reading.vessel ~= nil then
        layers[#layers + 1] = BEAKER
        colors[#colors + 1] = { layer = BEAKER, color = reading.vessel }
    end
    if working then
        if heating then
            layers[#layers + 1] = HEATER
        end
        layers[#layers + 1] = LED_WORKING
    elseif state == "errored" then
        layers[#layers + 1] = LED_FAULT
    elseif reading.powered then
        layers[#layers + 1] = LED_READY
    end
end

-- The layers of `reading`, bottom first.
function evaporator_look.stack(reading: EvaporatorReading): LayerStack
    local layers: { string } = {}
    local colors: { { layer: string, color: string } } = {}
    local state = reading.state
    if state == "destroyed" then
        return { layers = layers, colors = colors }
    end
    if state ~= "open" then
        add_shut(reading, layers, colors)
    end
    if reading.pipe_west then
        layers[#layers + 1] = FLANGE_WEST
    end
    if reading.pipe_east then
        layers[#layers + 1] = FLANGE_EAST
    end
    return { layers = layers, colors = colors }
end

-- Puts a look on a machine. The light is the element's power draw too. The
-- engine drops an unchanged stack and light.
function evaporator_look.wear(machine: Handle, reading: EvaporatorReading): ()
    local stack = evaporator_look.stack(reading)
    sim.appearance.set_layers({ subject = machine, layers = stack.layers, colors = stack.colors })
    if reading.state == "working" and reading.heating_w > 0 then
        sim.light.set({
            entity = machine,
            enabled = true,
            color = HEATER_LIGHT.color,
            range = HEATER_LIGHT.range,
            power = HEATER_LIGHT.power,
            watts = reading.heating_w,
        })
    else
        sim.light.set({ entity = machine, enabled = false })
    end
end

return evaporator_look
