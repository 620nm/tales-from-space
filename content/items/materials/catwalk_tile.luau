local action_rules = require("@lib/action_rules")
local catwalk_floor = require("@lib/catwalk_floor")
local dial_panel = require("@lib/dial_panel")
local item_actions = require("@lib/item_actions")
local physical_profiles = require("@lib/physical_profiles")

-- Catwalk floor tile stack (tg /obj/item/stack/tile/catwalk_tile,
-- tile_types.dm:1340-1370). Self-use opens the shared tiling configuration
-- menu (`kind = "tiling"`, `mode = "catwalk"`) with Kinds and Paints.
local function option_labels(rows: { read [number]: { read label: string } }): { string }
    local out: { string } = {}
    for index, row in rows do
        out[index] = row.label
    end
    return out
end

local paint_swatches: { string } = {}
for index, paint in catwalk_floor.PAINTS do
    paint_swatches[index] = paint.swatch
end
table.freeze(paint_swatches)

local DIALS: { dial_panel.DialDecl } = {
    {
        key = "kind",
        label = "Kinds",
        options = option_labels(catwalk_floor.KINDS),
        start = 0,
    },
    {
        key = "paint",
        label = "Paints",
        options = option_labels(catwalk_floor.PAINTS),
        colors = paint_swatches,
        start = 0,
    },
}
table.freeze(DIALS[1].options)
table.freeze(DIALS[1])
table.freeze(DIALS[2].options)
table.freeze(DIALS[2])
table.freeze(DIALS)

local content = {
    id = "catwalk_tile",
    category = "materials/tiles",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.catwalk_tile.name",
    name = "catwalk floor tiles",
    sprite = "catwalk_tile",
    inhand_sprite = { "held_catwalk_tile_l", "held_catwalk_tile_r" },
    pickup_sound = "metal_pickup",
    drop_sound = "metal_drop",
    -- tg /obj/item/stack/tile max_amount (tile_types.dm:19) and scatter (:35-36).
    stack = 60,
    scatter = 3,
    acts_on_items = true,
    dials = DIALS,
    properties = dial_panel.properties(DIALS),
    interaction_labels = {
        self = { label = "lunatic/tfs:ui.affordance.view_interface" },
    },
    actions = {
        action_rules.self_use("view_interface"),
    },
}

if sim ~= nil then
    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    local sets = table.freeze({
        table.freeze({ value = "0", id = "catwalk", label = "Catwalk Floor" }),
    })
    local kinds_view = {}
    for index, spec in catwalk_floor.KINDS do
        kinds_view[index] = table.freeze({
            value = tostring(index - 1),
            id = spec.id,
            label = spec.label,
            previews = table.freeze({ catwalk = spec.closed_sprite }),
        })
    end
    table.freeze(kinds_view)
    local paints_view = {}
    for index, paint in catwalk_floor.PAINTS do
        paints_view[index] = table.freeze({
            value = tostring(index - 1),
            id = paint.id,
            label = paint.label,
            swatch = paint.swatch,
        })
    end
    table.freeze(paints_view)

    local actions: { [string]: number } = {
        cycle_paint = 0,
    }
    local direct_targets: { [string]: { read key: string, read value: number } } = {}
    for index = 0, #catwalk_floor.KINDS - 1 do
        local key = "set_kind_" .. index
        actions[key] = 0
        direct_targets[key] = table.freeze({ key = "kind", value = index })
    end
    for index = 0, #catwalk_floor.PAINTS - 1 do
        local key = "set_paint_" .. index
        actions[key] = 0
        direct_targets[key] = table.freeze({ key = "paint", value = index })
    end
    table.freeze(actions)
    table.freeze(direct_targets)

    local live_keys: { string } = { "dial.kind", "dial.paint" }
    table.freeze(live_keys)
    local live: UiLiveFeed = { keys = live_keys }

    local function read_dial_index(item: Handle, key: string): number
        local row = sim.dial.read(item, key)
        return if row ~= nil then row.index else 0
    end

    local function read_selection(item: Handle): (catwalk_floor.CatwalkKindSpec, catwalk_floor.CatwalkPaintSpec)
        local kind_index = read_dial_index(item, "kind")
        local paint_index = read_dial_index(item, "paint")
        local kind_spec = catwalk_floor.KINDS[kind_index + 1] or catwalk_floor.KINDS[1]
        local paint_spec = catwalk_floor.PAINTS[paint_index + 1] or catwalk_floor.PAINTS[1]
        return kind_spec, paint_spec
    end

    local function build_view()
        return {
            kind = "tiling",
            mode = "catwalk",
            sets = sets,
            kinds = kinds_view,
            paints = paints_view,
            slots = {},
            valid_dirs = {},
            layers = {},
        }
    end

    local function open_menu(ev: InteractionUsePayload | InteractionActPayload): boolean
        ui.open({
            viewer = ev.actor,
            owner = ev.subject,
            possession = true,
            view = build_view(),
            actions = actions,
            live = live,
        })
        return true
    end

    local function act_menu(ev: InteractionActPayload): boolean | { replaced: boolean }
        if ev.channel ~= nil then
            return { replaced = false }
        end
        local item = ev.subject
        local action = ev.action :: string
        local direct = direct_targets[action]
        if direct ~= nil then
            sim.property.set({
                subject = item,
                values = { ["dial." .. direct.key] = tostring(direct.value) },
            })
            return true
        end
        if action == "cycle_paint" then
            local current = read_dial_index(item, "paint")
            local next_index = (current + 1) % #catwalk_floor.PAINTS
            sim.property.set({
                subject = item,
                values = { ["dial.paint"] = tostring(next_index) },
            })
            return true
        end
        return { replaced = false }
    end

    local function tile_is_bare_plating(at: TileAddress): boolean
        local has_base = false
        for _, row in sim.components_at(at) do
            if row.component == "station_base" then
                has_base = true
            elseif row.component ~= "roof_membrane" then
                return false
            end
        end
        return has_base
    end

    behavior:handle("interaction.use", { kind = "replace", route = "self" }, open_menu)
    item_actions.attach(behavior, {
        id = content.id,
        sprite = content.sprite,
        label = "lunatic/tfs:ui.actions.catwalk_tile",
    }, open_menu, act_menu)

    behavior:handle("interaction.use", {
        kind = "replace",
        route = "use",
        hidden = "places configured catwalk floor tiles onto bare station plating",
    }, function(ev: InteractionUsePayload)
        local material = ev.subject
        local target = ev.target
        if target ~= nil and target.tile == nil then
            return { replaced = false }
        end
        if ev.claim ~= nil and ev.claim.entity ~= nil then
            return { replaced = false }
        end
        if not tile_is_bare_plating(ev.at) then
            return { replaced = false }
        end
        local kind_spec, paint_spec = read_selection(material)
        sim.spawn_task(ev.actor, function()
            if sim.do_after(ev.actor, 0.5, {}) == "interrupted" then
                return
            end
            if not material.alive or not tile_is_bare_plating(ev.at) then
                return
            end
            local live_kind, live_paint = read_selection(material)
            if live_kind.id ~= kind_spec.id or live_paint.id ~= paint_spec.id then
                return
            end
            sim.composition.place({
                at = ev.at,
                component = live_kind.closed,
                color = live_paint.color,
                material = material,
                count = 1,
            })
            sim.sound.play({ sound = "smash", at = ev.at })
            sim.message.send({
                recipient = ev.actor,
                message = sim.msg("lunatic/tfs:items.catwalk_tile.placed", {}),
            })
        end)
        return true
    end)
end

return content
