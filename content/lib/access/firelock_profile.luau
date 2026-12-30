-- tg code/game/machinery/doors/firedoor.dm:6-24,545-576,620-665,725-759,793-799
-- and code/game/machinery/doors/door.dm:578-640.
local rules = require("@lib/action_rules")
local native_panel = require("@lib/native_panel")

local firelock_profile = {}

firelock_profile.INTERFACES = {
    { id = "side_a", name = "Side A" },
    { id = "side_b", name = "Side B" },
}

type FirelockId = "firelock" | "firelock_edge"
type Directions = { north: string, east: string, south: string, west: string }

local function sprites(stem: string, directional: boolean): string | Directions
    if not directional then
        return stem
    end
    return { north = stem .. "_n", east = stem .. "_e", south = stem .. "_s", west = stem .. "_w" }
end

-- Edge occupancy belongs to the rotating face. A whole leaf's paint
-- determines whether the shut door passes sight.
local function paint(id: string, stem: string, mask: string?): { [string]: unknown }
    local edge = mask == nil
    return {
        id = id,
        closed_occupancy = if mask then { mask } else nil,
        closed = sprites(stem .. "_closed", edge),
        open = sprites(stem .. "_open", edge),
        opening = sprites(stem .. "_opening", edge),
        closing = sprites(stem .. "_closing", edge),
        lamps = { alarm = sprites(stem .. "_alarm", edge) },
    }
end

local function pry_action(open: boolean): rules.Action
    return {
        id = if open then "pry_shut" else "pry_door",
        gesture = "primary",
        route = "receiver",
        label = if open then "lunatic/tfs:ui.affordance.pry_shut" else "lunatic/tfs:ui.affordance.pry_firelock_hold",
        held = rules.fact("held.proto", "crowbar"),
        uses_held = true,
        target = rules.fact("target.door_open", open),
    }
end

function firelock_profile.create(id: FirelockId): { [string]: unknown }
    local edge = id == "firelock_edge"
    return {
        id = id,
        name = if edge then "edge firelock" else "firelock",
        name_label = if edge then "lunatic/tfs:entity.firelock_edge.name" else "lunatic/tfs:entity.firelock.name",
        sprite = if edge then "firelock_edge_closed_s" else "firelock_closed",
        entity_class = "passage",
        visual_layer = "fixture",
        facing_visual_layers = if edge then { south = "above_mob", east = "above_mob", west = "above_mob" } else nil,
        fixture = "Door",
        fixture_glyph = false,
        states = { "idle" },
        shape = if edge then "face" else nil,
        facings = if edge then { "south", "west", "north", "east" } else nil,
        layers = if edge then { south = { "glass", "window_face" } } else nil,
        occupancy = if edge then nil else { "door" },
        state_occupancy = if edge then nil else { idle = { "door" } },
        structural_response = if edge
            then {
                capacity = 30,
                impact = 1,
                absorb = 15,
                thresholds = {
                    {
                        id = "breached",
                        remaining = 0,
                        becomes = {
                            despawn = true,
                            drops = { { prototype = "metal", quantity = 1 } },
                        },
                    },
                },
            }
            else {
                capacity = 40,
                impact = 1,
                absorb = 20,
                thresholds = {
                    {
                        id = "breached",
                        remaining = 0,
                        becomes = {
                            despawn = true,
                            drops = { { prototype = "metal", quantity = 2 } },
                        },
                    },
                },
            },
        default_props = { open = true, dir = if edge then "south" else nil },
        energy_network = "power",
        load_class = "environment",
        category = "power",
        -- Each side gets its own interface card. Nothing joins the nearest
        -- network implicitly; the two links are a mapper's deliberate choice.
        link = {
            role = "endpoint",
            class = "firelock",
            socket = "device_link",
            auto_join = "never",
            interfaces = firelock_profile.INTERFACES,
        },
        ui = { modules = { "link", "files", "editor" }, opens_on_click = false },
        properties = native_panel.parts_properties(),
        files = {
            capacity = 65536,
            files = 16,
            seed = { { reference = "firelock_program" } },
        },
        drive = { reads = { "disl" } },
        seats = { parts = { layout = "list", cap = 2 } },
        parts = { seat = "parts", slots = { "device_link", "device_link" } },
        program_slots = { { id = "firelock", file = "firelock.disl" } },
        latches = { { id = "alarm", lamp_indicator = true } },
        script = id,
        actions = { pry_action(false), pry_action(true) },
        gestures = { "secondary" },
        interaction_labels = { secondary = { label = "lunatic/tfs:ui.affordance.pry_firelock" } },
        door_profile = {
            opening = {
                seconds = 1.2,
                movement_at = 1.0,
                air_at = 1.2,
                projectile_at = 1.0,
                opacity_at = if edge then nil else 0,
                sound = false,
            },
            closing = {
                seconds = 1.2,
                movement_at = 0.2,
                air_at = 1.2,
                projectile_at = 0.2,
                opacity_at = if edge then nil else 1.2,
                sound = false,
            },
            autoclose = "hold",
            crossing = if edge then nil else "shutter",
            open_visual_layer = if edge then nil else "below_open_door",
            closed_visual_layer = if edge then nil else "closed_firedoor",
        },
        paints = if edge then { paint("standard", "firelock_edge", nil) } else {
            paint("standard", "firelock", "glass"),
            paint("heavy", "firelock_heavy", "door"),
        },
        variants = if edge then nil else {
            heavy = {
                name_label = "lunatic/tfs:entity.firelock.heavy.name",
                name = "heavy firelock",
                props = { paint = "heavy", open = true },
            },
        },
    }
end

return table.freeze(firelock_profile)
