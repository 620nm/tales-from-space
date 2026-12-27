-- One hatch. Only the deployed portion of its pole claims tiles.
local action_rules = require("@lib/action_rules")
local assembly = require("@lib/process/intake_assembly")
local liquid_draw = require("@lib/process/liquid_draw")

local states: { string } = {}
local scripted: { string } = {}
local counts: { [string]: number } = {}
local service: { string } = {}
type LayeredSprite = { sprite: string, visual_layer: string }
type CellStack = string | { string | LayeredSprite }
local pictures: { [string]: { CellStack } } = {}
local hatch: { [string]: { string } } = {}
local footprint: { { [string]: any } } = {
    { at = { 0, 0, 0 }, occupancy = {}, state_occupancy = hatch },
}

local function shaft(depth: number, clip: string): string
    return (if depth == 1 then "intake_ceiling_" else "intake_deep_") .. clip
end

-- Both endpoints remain solid until the hoist finishes a moving clip.
local function pose(state: string, from: number, to: number, pumping: boolean): ()
    states[#states + 1] = state
    if state ~= "open" then
        scripted[#scripted + 1] = state
    end
    counts[state] = math.max(from, to) + 1
    hatch[state] = if from == 0 or to == 0 then { "machine" } else {}
    local floor = if from == to and to == 0 then "raised"
        elseif from == 0 then "lowering"
        elseif to == 0 then "raising"
        else "lowered"
    -- The flush hatch stays beneath the crew. The raised head and all
    -- moving parts stand on the same layer as the pole in the shaft.
    local deck = "intake_floor_lowered"
    local cells: { CellStack } = { deck }
    if floor ~= "lowered" then
        cells[1] = { deck, { sprite = "intake_floor_" .. floor, visual_layer = "fixture" } }
    end
    for depth = 1, MAX_MAP_LEVELS - 1 do
        local clip: string
        if depth > from and depth > to then
            clip = "retracted"
        elseif from == to then
            clip = if depth < to then "pole" elseif pumping then "pumping" else "hanging"
        elseif from < to then
            clip = if depth == to then "arrive_down" elseif depth == from then "depart_down" else "pole_down"
        else
            clip = if depth == from then "depart_up" elseif depth == to then "arrive_up" else "pole_up"
        end
        cells[depth + 1] = shaft(depth, clip)
    end
    pictures[state] = cells
    if pumping then
        service[#service + 1] = state
    end
end

pose("raised", 0, 0, false)
pose("open", 0, 0, false)
-- Cover every representable map. Actual travel ends at the local floor or map edge.
for depth = 1, MAX_MAP_LEVELS - 1 do
    footprint[depth + 1] = {
        at = { 0, 0, -depth },
        occupancy = { "machine" },
        visual_layer = "fixture",
        sprite = shaft(depth, "retracted"),
    }
    pose("lowering_" .. depth, depth - 1, depth, false)
    pose("lowered_" .. depth, depth, depth, false)
    pose("pumping_" .. depth, depth, depth, true)
    pose("raising_" .. depth, depth, depth - 1, false)
end

local outlet = liquid_draw.device(nil)
outlet.mouth_cap = "intake"
outlet.one_per_tile = true
outlet.fixed_body = true

return {
    id = "intake",
    entity_class = "installed",
    visual_layer = "floor_fixture",
    energy_network = "power",
    load_class = "environment",
    name_label = "lunatic/tfs:entity.intake.name",
    name = "Liquid Intake",
    sprite = "intake_floor_raised",
    script = "intake",
    occupancy = {},
    footprint = footprint,
    states = states,
    scripted_states = scripted,
    state_cells = counts,
    state_sprites = pictures,
    palette_states = { "raised" },
    service_at_tip = service,
    camera_mount = { height_m = 0.25, min_light = 0.03 },
    examine = {
        flavor = "A caged siphon on a jointed pole. A hand winch lowers it through the floor hatch.",
    },
    actions = {
        {
            id = "view_interface",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.view_interface",
            held = action_rules.fact("held.present", false),
        },
    },
    transitions = assembly.transitions(),
    properties = {
        on = { read = { "script" }, write = { "script" } },
        service = { read = { "script" }, write = { "script" } },
        rate_lps = { read = { "script" } },
        line_kpa = { read = { "script" } },
        powered = { read = { "script" } },
        blocked = { read = { "script" } },
    },
    atmos = outlet,
}
