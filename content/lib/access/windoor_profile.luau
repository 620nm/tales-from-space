-- Shared windoor prototypes and timing from the pinned tgstation source.
-- code/game/machinery/doors/windowdoor.dm:95-111,238-258,287-305.
local rules = require("@lib/action_rules")
local sides = require("@lib/access/windoor_sides")
local windoor_panel = require("@lib/access/windoor_panel")

local windoor_profile = {}

type DirectionalSprites = {
    north: string,
    east: string,
    south: string,
    west: string,
}

type Paint = {
    id: string,
    closed: DirectionalSprites,
    open: DirectionalSprites,
    opening: DirectionalSprites,
    closing: DirectionalSprites,
    denied: DirectionalSprites,
    lamps: { [string]: { [string]: string } },
}

-- tg plays each deny state's whole art: 1,2,1 ticks, and 1,1,1 secure
-- (icons/obj/doors/windoor.dmi `leftdeny`, `leftsecuredeny`; windowdoor.dm:84-85).
local DENIED_SECONDS = 0.4
local SECURE_DENIED_SECONDS = 0.3

local function directional_sprites(stem: string): DirectionalSprites
    return {
        north = stem .. "_n",
        east = stem .. "_e",
        south = stem .. "_s",
        west = stem .. "_w",
    }
end

local function paint(prefix: string, hand: "left" | "right"): Paint
    local leaf = prefix .. "_" .. hand
    return {
        id = hand,
        closed = directional_sprites(leaf .. "_closed"),
        open = directional_sprites(leaf .. "_open"),
        opening = directional_sprites(leaf .. "_opening"),
        closing = directional_sprites(leaf .. "_closing"),
        denied = directional_sprites(leaf .. "_deny"),
        lamps = sides.lamps(),
    }
end

function windoor_profile.create(grade: "standard" | "secure"): { [string]: unknown }
    local secure = grade == "secure"
    local prefix = if secure then "windoor_secure" else "windoor"
    local jack = rules.fact("held.proto", "doorjack")
    -- A screwdriver works the panel instead of the leaf.
    local tools: rules.Selector = { any = { jack, rules.fact("held.proto", "screwdriver") } }
    local hand_held: rules.Selector = { ["not"] = tools }
    local closed = rules.fact("target.door_open", false)
    local powered = rules.fact("target.door_powered", true)
    local hand = { any = { powered, rules.fact("held.present", false) } }
    local crowbar = rules.fact("held.proto", "crowbar")
    local dark = rules.fact("target.door_powered", false)
    local actions: { rules.Action } = {
        {
            id = "open",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.open",
            held = hand_held,
            target = { all = { closed, hand } },
        },
        {
            id = "close",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.close",
            held = hand_held,
            target = { all = { rules.fact("target.door_open", true), hand } },
        },
        -- A dark leaf answers the crowbar itself, at once (windowdoor.dm:468-482).
        {
            id = "pry_door",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.pry_door",
            held = crowbar,
            uses_held = true,
            target = { all = { closed, dark } },
        },
        {
            id = "pry_shut",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.pry_shut",
            held = crowbar,
            uses_held = true,
            target = { all = { rules.fact("target.door_open", true), dark } },
        },
        {
            id = "override_windoor",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.override_windoor",
            held = jack,
            uses_held = true,
            target = closed,
        },
    }
    for _, row in windoor_panel.actions() do
        actions[#actions + 1] = row
    end

    return {
        id = prefix,
        entity_class = "passage",
        visual_layer = "fixture",
        -- Foreground edges draw over same-tile standing mobs; north stays behind them.
        facing_visual_layers = { south = "above_mob", east = "above_mob", west = "above_mob" },
        energy_network = "power",
        load_class = "environment",
        name_label = if secure
            then "lunatic/tfs:entity.windoor_secure.name"
            else "lunatic/tfs:entity.windoor.name",
        name = if secure then "secure window door" else "window door",
        sprite = prefix .. "_left_closed_s",
        fixture = "Door",
        states = { "idle" },
        shape = "face",
        facings = { "south", "west", "north", "east" },
        latches = sides.latches(),
        default_props = { dir = "south" },
        -- tg lights a powered leaf with a free side (windowdoor.dm:89-93).
        light = { range = 2, power = 1, enabled = false },
        layers = { south = { "glass", "window_face" } },
        structural_response = if secure
            then {
                capacity = 30,
                impact = 1,
                absorb = 16,
                thresholds = {
                    {
                        id = "shattered",
                        remaining = 0,
                        becomes = {
                            despawn = true,
                            drops = {
                                { prototype = "shard", quantity = 2 },
                                { prototype = "rod", quantity = 1 },
                            },
                        },
                    },
                },
            }
            else {
                capacity = 16,
                impact = 1,
                absorb = 8,
                thresholds = {
                    {
                        id = "shattered",
                        remaining = 0,
                        becomes = {
                            despawn = true,
                            drops = { { prototype = "shard", quantity = 2 } },
                        },
                    },
                },
            },
        door_profile = {
            opening = {
                seconds = 0.9,
                movement_at = 0.7,
                air_at = 0.9,
                projectile_at = 0.7,
                sound = "windoor_slide",
            },
            closing = {
                seconds = 0.9,
                movement_at = 0.2,
                air_at = 0.2,
                projectile_at = 0.2,
                sound = "windoor_slide",
            },
            autoclose = "hold",
            denied = { seconds = if secure then SECURE_DENIED_SECONDS else DENIED_SECONDS },
        },
        script = prefix,
        actions = actions,
        hint_flags = { windoor_panel.FLAG },
        link = { device_link_interface = true, role = "endpoint", class = "atmos" },
        category = "power",
        paints = { paint(prefix, "left"), paint(prefix, "right") },
    }
end

return windoor_profile
