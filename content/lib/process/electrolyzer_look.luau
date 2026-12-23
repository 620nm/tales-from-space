-- What the electrolyzer shows: its lamp, screen, tubes and beaker, and a
-- brass nut on each side that has a pipe, as one stack of layers
-- (assets/sprites/95-process-machines.ron) over the picture of its state.
-- The nuts are layers rather than an `atmos.mouth_cap` because no state can
-- leave a cap off, and a mapped wreck wears none.
local electrolyzer_look = {}

-- What one look at an electrolyzer found.
export type ElectrolyzerReading = {
    state: string,
    powered: boolean,
    pipe_west: boolean,
    pipe_east: boolean,
    beaker: MatterRead?,
}

local LIQUID = "electrolyzer_liquid"
local BUBBLES = "electrolyzer_bubbles"
local SCREEN = "electrolyzer_screen"
local LED_STANDBY = "electrolyzer_led_standby"
local LED_WORKING = "electrolyzer_led_working"
local LED_ERRORED = "electrolyzer_led_errored"
local BEAKER_WATER = "electrolyzer_beaker_water"
local BEAKER_LIQUID = "electrolyzer_beaker_liquid"
local FLANGE_WEST = "electrolyzer_flange_west"
local FLANGE_EAST = "electrolyzer_flange_east"

-- The lamp in each state that has one; the other states show none.
local LAMPS: { [string]: string } = {
    standby = LED_STANDBY,
    working = LED_WORKING,
    errored = LED_ERRORED,
    open_empty = LED_STANDBY,
    open_beaker = LED_STANDBY,
}
table.freeze(LAMPS)

-- Less liquid than this leaves the beaker looking empty, mol.
local DREGS_MOL = 0.001
-- A liquid whose substance declares no color.
local PLAIN = "#FFFFFF"

-- Every layer an electrolyzer may wear, for its prototype to declare.
function electrolyzer_look.layers(): { string }
    return {
        LIQUID,
        BUBBLES,
        SCREEN,
        LED_STANDBY,
        LED_WORKING,
        LED_ERRORED,
        BEAKER_WATER,
        BEAKER_LIQUID,
        FLANGE_WEST,
        FLANGE_EAST,
    }
end

-- The liquid there is most of in `beaker`: its key and color, nil for none.
-- Ice counts as water, which it becomes.
local function main_liquid(beaker: MatterRead): (string?, string)
    local most, found, color = DREGS_MOL, nil :: string?, PLAIN
    for key, entry in beaker.contents do
        local liquid = (entry.liquid or 0) + (if key == "water" then entry.solid or 0 else 0)
        if liquid > most or (liquid == most and found ~= nil and key < found) then
            most, found, color = liquid, key, entry.color or PLAIN
        end
    end
    return found, color
end

-- Puts on what `reading` shows, and lights the cell while it works: that
-- light is also its power draw. A stack or light already so writes nothing.
function electrolyzer_look.wear(machine: Handle, reading: ElectrolyzerReading): ()
    local layers: { string } = {}
    local colors: { AppearanceLayerColor } = {}
    local state, beaker = reading.state, reading.beaker
    if state == "open_empty" or state == "open_beaker" then
        layers[#layers + 1] = LIQUID
    end
    if state == "working" then
        layers[#layers + 1] = BUBBLES
    end
    local lamp = LAMPS[state]
    if lamp ~= nil and reading.powered then
        layers[#layers + 1] = SCREEN
        layers[#layers + 1] = lamp
    end
    if state == "open_beaker" and beaker ~= nil then
        local liquid, color = main_liquid(beaker)
        if liquid == "water" then
            layers[#layers + 1] = BEAKER_WATER
        elseif liquid ~= nil then
            layers[#layers + 1] = BEAKER_LIQUID
            colors[1] = { layer = BEAKER_LIQUID, color = color }
        end
    end
    if state ~= "destroyed" then
        if reading.pipe_west then
            layers[#layers + 1] = FLANGE_WEST
        end
        if reading.pipe_east then
            layers[#layers + 1] = FLANGE_EAST
        end
    end
    sim.appearance.set_layers({ subject = machine, layers = layers, colors = colors })
    sim.light.set({ entity = machine, enabled = state == "working" })
end

return electrolyzer_look
