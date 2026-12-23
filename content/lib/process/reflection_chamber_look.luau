-- What the reflection chamber shows: how hard it reflects at the peephole
-- and as light in the room, its heat on the pips and its pressure on the
-- needle. Three separate readings, one stack of layers
-- (assets/sprites/95-process-machines.ron) worn over the shut picture. The
-- open, broken and destroyed pictures are whole and wear none.
local reflection_chamber_look = {}

-- What one look at a shut chamber found. `watts` is 0 unless it reflects.
export type ChamberReading = { state: string, watts: number, pressure_kpa: number }

-- What a chamber wears; 0 is no glow or no pips.
export type ChamberLook = { glow: number, pips: number, needle: number }

type RoomLight = { color: string, range: number, power: number }
type GlowLevel = { above_w: number, light: RoomLight? }

-- The glow, dimmest first: the heating power each level starts above and the
-- light it throws on the room, range in tiles. Tune the glow here.
local GLOW_LEVELS: { GlowLevel } = {
    { above_w = 0 },
    { above_w = 10e3, light = { color = "#1B67A5", range = 1.5, power = 0.08 } },
    { above_w = 100e3, light = { color = "#3D8BCB", range = 2.0, power = 0.16 } },
    { above_w = 1e6, light = { color = "#00CCFF", range = 2.6, power = 0.28 } },
    { above_w = 5e6, light = { color = "#80FFFF", range = 3.2, power = 0.45 } },
}
table.freeze(GLOW_LEVELS)
-- A worn level holds until the power falls to this share of its start, and a
-- worn needle until the pressure is this many pictures away, so a reading
-- resting on a limit does not flicker.
local GLOW_HOLD_SHARE = 0.95
local NEEDLE_HOLD_PICTURES = 0.6

-- Pips lit in each thermal band; none in any other state.
local PIPS_BY_STATE: { [string]: number } = {
    subcritical = 1,
    critical = 2,
    overheated = 3,
    supercritical = 4,
}
table.freeze(PIPS_BY_STATE)
local MOST_PIPS = 4

-- The needle's pictures, evenly from empty to the rated pressure
-- (`atmos.holds.rated_kpa`, structures/process/reflection_chamber.luau).
local NEEDLES = 7
local RATED_KPA = 4500

local GLOW = "reflection_chamber_glow_"
local HEAT = "reflection_chamber_heat_"
local NEEDLE = "reflection_chamber_needle_"

reflection_chamber_look.RATED_KPA = RATED_KPA

-- Every layer a chamber may wear, for its prototype to declare.
function reflection_chamber_look.layers(): { string }
    local names: { string } = {}
    for level = 1, #GLOW_LEVELS do
        names[#names + 1] = GLOW .. level
    end
    for pips = 1, MOST_PIPS do
        names[#names + 1] = HEAT .. pips
    end
    for needle = 1, NEEDLES do
        names[#names + 1] = NEEDLE .. needle
    end
    return names
end

local function glow_level(watts: number, worn: number): number
    local level = 0
    for index, row in GLOW_LEVELS do
        local start_w = if index <= worn then row.above_w * GLOW_HOLD_SHARE else row.above_w
        if watts > start_w then
            level = index
        end
    end
    return level
end

local function needle_picture(pressure_kpa: number, worn: number?): number
    local place = 1 + pressure_kpa / RATED_KPA * (NEEDLES - 1)
    if place >= NEEDLES then
        place = NEEDLES
    end
    if worn ~= nil and place - worn < NEEDLE_HOLD_PICTURES and worn - place < NEEDLE_HOLD_PICTURES then
        return worn
    end
    return (place + 0.5) // 1
end

-- What `reading` shows on a chamber wearing `worn`, nil for nothing yet.
function reflection_chamber_look.of(reading: ChamberReading, worn: ChamberLook?): ChamberLook
    return {
        glow = glow_level(reading.watts, if worn ~= nil then worn.glow else 0),
        pips = PIPS_BY_STATE[reading.state] or 0,
        needle = needle_picture(reading.pressure_kpa, if worn ~= nil then worn.needle else nil),
    }
end

-- The layers of a look, bottom first.
function reflection_chamber_look.stack(look: ChamberLook): { string }
    local layers: { string } = {}
    if look.glow > 0 then
        layers[#layers + 1] = GLOW .. look.glow
    end
    if look.pips > 0 then
        layers[#layers + 1] = HEAT .. look.pips
    end
    layers[#layers + 1] = NEEDLE .. look.needle
    return layers
end

local function shine(chamber: Handle, light: RoomLight?): ()
    if light == nil then
        sim.light.set({ entity = chamber, enabled = false })
        return
    end
    sim.light.set({
        entity = chamber,
        enabled = true,
        color = light.color,
        range = light.range,
        power = light.power,
    })
end

-- Puts a look on a chamber. A look already worn writes nothing: the engine
-- drops an unchanged stack and an unchanged light.
function reflection_chamber_look.wear(chamber: Handle, look: ChamberLook): ()
    sim.appearance.set_layers({ subject = chamber, layers = reflection_chamber_look.stack(look) })
    local level = GLOW_LEVELS[look.glow]
    shine(chamber, if level ~= nil then level.light else nil)
end

-- Takes every layer and the light off an open, broken or destroyed chamber.
function reflection_chamber_look.strip(chamber: Handle): ()
    sim.appearance.set_layers({ subject = chamber, layers = {} })
    shine(chamber, nil)
end

return reflection_chamber_look
