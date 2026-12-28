-- Outlets and remote control share these connection lines.
-- Earlier looks draw first. See docs/looks/connections.md in the engine
-- for the stroke and arrow fields. Lengths are in tiles.
type Stroke = {
    color: string,
    width: number,
    offset: number?,
    source_clearance: number?,
    target_clearance: number?,
    dash: number?,
    gap: number?,
    flow: number?,
}
type Head = {
    color: string,
    width: number,
    length: number,
    sweep: number,
    clearance: number?,
    at: ("target" | "source")?,
}
type Look = { id: string, strokes: { Stroke }, heads: { Head }? }

local POWERED = "#76C8AE"
local CORD_PERIMETER = "#76C8AE99"
local UNPOWERED = "#CFAB63"
local IN_RANGE = "#9CA5B880"
local NETWORK = "#00CCFF"
local WEAK_SIGNAL = "#FFD34E"

local ARROW = math.pi / 4

local function cord(color: string): Stroke
    return { color = color, width = 0.055, source_clearance = 0.20, target_clearance = 0.25 }
end

local function arrow(color: string, width: number): Head
    return { color = color, width = width, length = 0.23, sweep = ARROW, clearance = 0.25 }
end

-- The map editor's hardwired double rail, set wider apart: at 1x zoom the
-- editor's spacing closes up around a power line.
local function rail(color: string, offset: number, target_clearance: number): Stroke
    return {
        color = color,
        width = 0.04,
        offset = offset,
        source_clearance = 0.20,
        target_clearance = target_clearance,
    }
end

local looks: { Look } = {
    {
        id = "in_range",
        strokes = {
            {
                color = IN_RANGE,
                width = 0.035,
                source_clearance = 0.20,
                target_clearance = 0.25,
                dash = 0.14,
                gap = 0.12,
            },
        },
        heads = {
            { color = IN_RANGE, width = 0.035, length = 0.17, sweep = ARROW, clearance = 0.25 },
        },
    },
    -- A flat end, so it differs from "powered" by more than color.
    {
        id = "unpowered",
        strokes = { cord(UNPOWERED) },
        heads = {
            {
                color = UNPOWERED,
                width = 0.055,
                length = 0.16,
                sweep = math.pi / 2,
                clearance = 0.25,
            },
        },
    },
    { id = "powered", strokes = { cord(POWERED) }, heads = { arrow(POWERED, 0.055) } },
    {
        id = "networked",
        strokes = { rail(NETWORK, 0.095, 0.32), rail(NETWORK, -0.095, 0.32) },
        heads = { arrow(NETWORK, 0.05) },
    },
    {
        id = "weak_signal",
        strokes = { rail(WEAK_SIGNAL, 0.095, 0.32), rail(WEAK_SIGNAL, -0.095, 0.32) },
        heads = { arrow(WEAK_SIGNAL, 0.05) },
    },
    {
        id = "powered_networked",
        strokes = {
            rail(NETWORK, 0.095, 0.40),
            rail(NETWORK, -0.095, 0.40),
            cord(POWERED),
        },
        heads = { arrow(POWERED, 0.055) },
    },
    {
        id = "cord_perimeter",
        strokes = {
            {
                color = CORD_PERIMETER,
                width = 0.06,
                dash = 0.24,
                gap = 0.14,
            },
        },
    },
}

return looks
