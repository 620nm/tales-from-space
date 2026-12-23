-- What the pyrolyzer shows over its case: the fire in the furnace window, the
-- lamp over the bay door, what stands in the bay's beaker, and a port nut on
-- each side a pipe joins (assets/sprites/95-process-machines.ron). The case
-- itself is the state's picture. The wreck wears nothing.
local pyrolyzer_look = {}

export type PyrolyzerSighting = {
    state: string,
    powered: boolean,
    west_joined: boolean,
    east_joined: boolean,
    -- The tint of what the docked vessel holds; nil for nothing to see.
    contents_color: string?,
}

local FIRE = "pyrolyzer_fire"
local LAMP_IDLE = "pyrolyzer_lamp_idle"
local LAMP_WORKING = "pyrolyzer_lamp_working"
local LAMP_FAULT = "pyrolyzer_lamp_fault"
local CONTENTS = "pyrolyzer_contents"
local FLANGE_WEST = "pyrolyzer_flange_west"
local FLANGE_EAST = "pyrolyzer_flange_east"

local LAYERS: { string } = {
    FIRE,
    LAMP_IDLE,
    LAMP_WORKING,
    LAMP_FAULT,
    CONTENTS,
    FLANGE_WEST,
    FLANGE_EAST,
}
table.freeze(LAYERS)

-- The lamp a powered machine lights. The hood's front carries the lamp, so
-- `open` has none.
local LAMP_BY_STATE: { [string]: string } = {
    standby = LAMP_IDLE,
    open_empty = LAMP_IDLE,
    open_beaker = LAMP_IDLE,
    working = LAMP_WORKING,
    errored = LAMP_FAULT,
}
table.freeze(LAMP_BY_STATE)

-- Water's own color is gray. This is what the contents layer's body gray
-- (#C4C4C4) must be multiplied by to show the art's water, #4EA3C4.
pyrolyzer_look.WATER_TINT = "#65D4FF"

-- Every layer a pyrolyzer may wear, for its prototype to declare.
function pyrolyzer_look.layers(): { string }
    return LAYERS
end

-- The layers of a sighting, bottom first.
function pyrolyzer_look.stack(sighting: PyrolyzerSighting): { string }
    local layers: { string } = {}
    local state = sighting.state
    if state == "destroyed" then
        return layers
    end
    if state == "working" then
        layers[#layers + 1] = FIRE
    end
    if state == "open_beaker" and sighting.contents_color ~= nil then
        layers[#layers + 1] = CONTENTS
    end
    local lamp = LAMP_BY_STATE[state]
    if lamp ~= nil and sighting.powered then
        layers[#layers + 1] = lamp
    end
    if sighting.west_joined then
        layers[#layers + 1] = FLANGE_WEST
    end
    if sighting.east_joined then
        layers[#layers + 1] = FLANGE_EAST
    end
    return layers
end

-- Puts a sighting on a machine. The element's light is its power draw too, so
-- it burns exactly while the fire shows.
function pyrolyzer_look.wear(machine: Handle, sighting: PyrolyzerSighting): ()
    local layers = pyrolyzer_look.stack(sighting)
    local color = sighting.contents_color
    sim.appearance.set_layers({
        subject = machine,
        layers = layers,
        colors = if color ~= nil and sighting.state == "open_beaker"
            then { { layer = CONTENTS, color = color } }
            else nil,
    })
    sim.light.set({ entity = machine, enabled = sighting.state == "working" })
end

return pyrolyzer_look
