local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local dial_panel = require("@lib/dial_panel")
local item_actions = require("@lib/item_actions")
local paints = require("@lib/colors/paints")

-- The decal painter: tg's `/obj/item/airlock_painter/decal`
-- (code/game/objects/items/tools/engineering/painter/decal_painter.dm:1-30),
-- merged with the station's peel-newest-first erase mode (a deliberate
-- divergence from tg, where decals come off only with the floor tile under
-- them).
--
-- It lays down the markings a station is READ by: the trim round a
-- department, the hazard line across a threshold, the arrow that says
-- which way the cargo goes. What it lays down is supposed to be there,
-- so no mop takes it off. It comes off with the deck it was painted on
-- (decal_painter.dm:3, "Decals break when the floor tiles are
-- removed"), or in Erase mode newest first.
--
-- NOT PORTED: the toner cartridge. tg's painter runs on one
-- (`initial_ink_type = /obj/item/toner/large`, decal_painter.dm:9),
-- refuses when it is empty, and carries an Alt-Click to pull it. This
-- one paints free and unlimited the way `piping/pipe_painter.luau`
-- does, because a consumable needs a supply chain to mean anything and
-- the protolathe does not carry a toner design yet. A FOLLOW-UP, not a
-- decision against it.
--
-- tg picks decal, color and direction out of a tgui window with a live
-- preview. We have no such window, so the choice is four dials, the
-- surface the RPD already wears (`piping/rpd.luau`). tg's fourth
-- control, the free color wheel (`set_painting_tool_color`,
-- decal_painter.dm:135-138), is deliberately absent: the pack declares
-- `decal_colors.free.play = false`, so a raw #RRGGBB in play is refused
-- where it compiles. Free color is a MAPPER's tool here.
local PAINTS = paints.decal.colors

local MODE_PAINT, MODE_ERASE = 0, 1

type DecalChoice = {
    read id: string,
    read label: string,
    read icon: string,
    read group: string,
    read colored: boolean,
    read facing: boolean,
}

-- Every decal a player may lay down, and what the dial calls it. The
-- ids are `content/compositions.luau`'s `decals` roster.
local DECALS: { DecalChoice } = table.freeze({
    table.freeze({ id = "trim", label = "Trim line", icon = "decal_trim_box", group = "Trim", colored = true, facing = false }),
    table.freeze({ id = "trim_fill", label = "Trim line, filled", icon = "decal_trim_fill_box", group = "Trim", colored = true, facing = false }),
    table.freeze({ id = "tile", label = "Tiling", icon = "decal_tile_edge_s", group = "Tile", colored = true, facing = false }),
    table.freeze({ id = "tile_corner", label = "Tile corner", icon = "decal_tile_corner_nw", group = "Tile", colored = true, facing = true }),
    table.freeze({ id = "tile_alternating", label = "Tile alternating", icon = "decal_tile_alternating_nw_se", group = "Tile", colored = true, facing = true }),
    table.freeze({ id = "hazard_line", label = "Hazard stripes", icon = "decal_hazard_box", group = "Hazard", colored = true, facing = false }),
    table.freeze({ id = "hazard_line.warningline", label = "Warning stripes", icon = "decal_hazard_box", group = "Hazard", colored = true, facing = false }),
    table.freeze({ id = "mark_square_fill", label = "Filled square", icon = "decal_mark_square_fill", group = "Marks", colored = true, facing = false }),
    table.freeze({ id = "mark_square", label = "Square outline", icon = "decal_mark_square", group = "Marks", colored = true, facing = false }),
    table.freeze({ id = "mark_loading", label = "Loading area", icon = "decal_mark_loading_s", group = "Marks", colored = true, facing = true }),
    table.freeze({ id = "mark_arrow", label = "Arrow", icon = "decal_mark_arrow_s", group = "Marks", colored = true, facing = true }),
    table.freeze({ id = "mark_caution", label = "Caution", icon = "decal_mark_caution_s", group = "Marks", colored = true, facing = true }),
    table.freeze({ id = "mark_stand_clear", label = "Stand clear", icon = "decal_mark_stand_clear_s", group = "Marks", colored = true, facing = true }),
})

-- The engine takes a cardinal letter; the dial says the word.
local FACING_WORDS = { "South", "North", "East", "West" }
local FACING_LETTERS = { "s", "n", "e", "w" }
local FACING_SLOTS: { dial_panel.CompassSlot } = { "s", "n", "e", "w" }
table.freeze(FACING_SLOTS)
local FACING_SHORT: { string } = { "S", "N", "E", "W" }
table.freeze(FACING_SHORT)
local FACING_SPEC: dial_panel.DialDisplaySpec = {
    layout = "compass",
    slots = FACING_SLOTS,
    short_labels = FACING_SHORT,
}
table.freeze(FACING_SPEC)
local PANEL_DISPLAY: dial_panel.PanelDisplay = { facing = FACING_SPEC }
table.freeze(PANEL_DISPLAY)

-- The engine's own ceiling on one tile (`MAX_DECALS_PER_TILE`, the
-- engine's `docs/content-schema/decals.md`), read here only to tell a
-- full tile from a deck that never takes paint.
local DECAL_CAP = 8

local content = {
    interaction_labels = {
        self = { label = "lunatic/tfs:ui.affordance.view_interface" },
    },
    id = "decal_painter",
    category = "tools/engineering",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.decal_painter.name",
    name = "decal painter",
    -- tg's own art off the device sheet (`icon = 'icons/obj/devices/tool.dmi'`,
    -- `icon_state = "decal_sprayer"`, decal_painter.dm:5-7).
    sprite = "decal_painter",
    inhand_sprite = { "held_decal_painter_l", "held_decal_painter_r" },
    dials = {
        {
            key = "mode",
            label = "Mode",
            options = { "Paint", "Erase" },
            icons = { "decal_painter", "decal_eraser" },
            start = MODE_PAINT,
        },
        {
            key = "decal",
            label = "Decal",
            options = (function()
                local names = {}
                for index, choice in DECALS do
                    names[index] = choice.label
                end
                return names
            end)(),
            icons = (function()
                local icons = {}
                for index, choice in DECALS do
                    icons[index] = choice.icon
                end
                return icons
            end)(),
            groups = (function()
                local groups = {}
                for index, choice in DECALS do
                    groups[index] = choice.group
                end
                return groups
            end)(),
            -- tg opens on `warningline` (decal_painter.dm:15); ours is
            -- the trim line, because a station is trimmed far more
            -- often than it is striped.
            start = 0,
        },
        {
            key = "paint",
            label = "Paint",
            options = (function()
                local names = {}
                for index, paint in PAINTS do
                    names[index] = paint.id
                end
                return names
            end)(),
            colors = (function()
                local hexes = {}
                for index, paint in PAINTS do
                    hexes[index] = paint.hex
                end
                return hexes
            end)(),
            -- tg ships `selected_color = "yellow"` (decal_painter.dm:13),
            -- the fifth entry of `lib/colors/paints.luau`'s decal roster.
            start = 4,
        },
        {
            key = "facing",
            label = "Facing",
            options = FACING_WORDS,
            -- tg ships `selected_dir = SOUTH` (decal_painter.dm:11).
            start = 0,
        },
    },
}

content.properties = dial_panel.properties(content.dials)

-- Every deck, not just the ones a decal sits on: a grating refuses in
-- words rather than offering nothing at all.
content.actions = {
    action_rules.primary("paint_decal", action_rules.any_deck()),
    action_rules.self_use("view_interface"),
}

if sim ~= nil then
    local bloodshed = require("@lib/bloodshed")
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    local panel = dial_panel.setup(content.dials, PANEL_DISPLAY)

    script_definition:handle(
        "interaction.use",
        { kind = "replace", route = "self" },
        panel.open
    )
    item_actions.attach(script_definition, {
        id = content.id,
        sprite = content.sprite,
        label = "lunatic/tfs:ui.actions.decal_painter",
    }, panel.open, panel.act)

    script_definition:handle("interaction.use", { kind = "replace", route = "use" }, function(ev)
        local self, user, x, y, choice = ev.subject, ev.actor, ev.at.x, ev.at.y, ev.choice
        local clicked = ev.claim
        local _x, _y, _choice = x, y, choice
        -- The server appends the validated clicked atom after the
        -- legacy choice slot. A deck click carries a turf or component
        -- claim and nothing else; an entity was aimed at, not a floor.
        -- A decal is never pickable in play, so a painted tile is still
        -- a bare deck click, which is what makes repainting work.
        if clicked ~= nil and clicked.entity ~= nil then
            return { replaced = false }
        end
        if assert(sim.dial.read(self, "mode")).index == MODE_ERASE then
            local newest: number? = nil
            for _, decal in sim.decals_at(ev.at) do
                if newest == nil or decal.instance > newest then
                    newest = decal.instance
                end
            end
            if newest == nil then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.decal_painter.nothing_to_erase", {}),
                })
                return true
            end
            sim.decal.remove({ at = ev.at, instance = newest })
            bloodshed.clear_forensics(newest)
            sim.sound.play({ sound = "paint_spray", at = ev.at })
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.decal_painter.erased", {}),
            })
            return true
        end
        local decal = DECALS[assert(sim.dial.read(self, "decal")).index + 1]
        local paint = if decal.colored
            then PAINTS[assert(sim.dial.read(self, "paint")).index + 1].id
            else nil
        local facing = if decal.facing
            then FACING_LETTERS[assert(sim.dial.read(self, "facing")).index + 1]
            else nil
        -- One authority on whether this lands: the engine's own
        -- compile-and-probe. The handler never second-guesses it.
        if not sim.decal_installable(x, y, decal.id, paint) then
            -- A full tile and a deck that holds nothing are the same
            -- refusal to the engine and two different sentences to the
            -- crewman; the count is what tells them apart.
            local full = #sim.decals_at(x, y) >= DECAL_CAP
            local key = if full
                then "lunatic/tfs:items.decal_painter.nothing_to_paint_on"
                else "lunatic/tfs:items.decal_painter.no_deck_for_paint"
            sim.message.send({ recipient = user, message = sim.msg(key, {}) })
            return true
        end
        sim.decal.place({
            at = ev.at,
            decal = decal.id,
            color = paint,
            facing = facing,
        })
        -- tg plays `spray2.ogg` at volume 50 out of `use_paint`
        -- (airlock_painter.dm:52-55); this roster carries no per-clip
        -- gain, so the volume is NOT PORTED.
        sim.sound.play({ sound = "paint_spray", at = ev.at })
        sim.message.send({
            recipient = user,
            message = sim.msg("lunatic/tfs:items.decal_painter.painted", { decal = decal.label }),
        })
        return true
    end)
end

return content
