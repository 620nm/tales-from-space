local action_rules = require("@lib/action_rules")
local build_recipes = require("@lib/build_recipes")
local item_actions = require("@lib/item_actions")
local physical_profiles = require("@lib/physical_profiles")
local tiling_menu = require("@lib/tiling_menu")

-- Floor tiles. Self-use opens the shared tiling configuration menu
-- (`lib/tiling_menu.luau`), combining set/kind/paint/direction/subfloor
-- selection with the deck construction roster.
local content = {
    id = "floor_tile",
    category = "materials/tiles",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.floor_tile.name",
    name = "floor tiles",
    sprite = "floor_tile",
    inhand_sprite = { "held_floor_tile_l", "held_floor_tile_r" },
    -- tg /obj/item/stack/tile max_amount (tile_types.dm:19); every floor
    -- tile item takes it.
    stack = 60,
    -- Armed recipes and custom-tiled decks build over what lies there.
    acts_on_items = true,
    -- Tiles arrive crooked. tg jitters every tile stack by +/-3 in its
    -- own `Initialize` (code/game/objects/items/stacks/tiles/
    -- tile_types.dm:35-36).
    scatter = 3,
    dials = tiling_menu.dials({ mode = "tile" }),
    properties = tiling_menu.properties({ mode = "tile" }),
    interaction_labels = {
        self = { label = "lunatic/tfs:ui.affordance.view_interface" },
    },
    actions = {
        action_rules.self_use("view_interface"),
    },
}

local REFRESH_TIMER = "lunatic/tfs:floor_tile_refresh"

if sim ~= nil then
    local recipes = assert(
        build_recipes.for_material(content.id),
        "no build recipes declared for material: " .. content.id
    )
    local menu = tiling_menu.setup({
        mode = "tile",
        material_id = content.id,
        recipes = recipes,
    })
    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    local refresh_timer = sim.define("timer", REFRESH_TIMER, { scope = "entity" })

    refresh_timer:handle("timer.fire", { kind = "react" }, function(ev: TimerFirePayload)
        if ev.timer ~= REFRESH_TIMER or ev.scope_entity == nil then
            return
        end
        if ev.scope_entity.alive then
            menu.sync(ev.scope_entity, nil)
        end
    end)

    sim.handle("entity.location.changed", { kind = "react" }, function(ev)
        local entity = ev.entity
        if entity.alive and entity.prototype == content.id and entity.tile ~= nil then
            if menu.armed_of(entity) ~= "" then
                menu.clear_armed(entity)
                menu.sync(entity, nil)
            end
        end
    end)

    behavior:handle("interaction.use", { kind = "replace", route = "self" }, menu.open)
    item_actions.attach(behavior, {
        id = content.id,
        sprite = content.sprite,
        label = "lunatic/tfs:ui.actions.floor_tile",
    }, menu.open, menu.act)

    local function tile_has_base_and_no_floor(at: TileAddress): boolean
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

    local next_place_token = 0
    local pending_places: { [number]: { material: Handle, secs: number } } = {}

    local function recipe_secs(recipe_id: string): number
        for _, row in recipes do
            if row.recipe == recipe_id then
                return row.secs
            end
        end
        return 0
    end

    behavior:handle("interaction.use", {
        kind = "replace",
        route = "use",
        hidden = "places configured floor tiles or armed deck recipes; unarmed non-plating clicks use native construction hints",
    }, function(ev)
        local material = ev.subject
        local target = ev.target
        if target ~= nil and target.tile == nil then
            return { replaced = false }
        end
        local armed = menu.armed_of(material)
        if armed ~= "" and armed ~= "plating" then
            next_place_token += 1
            local token = next_place_token
            pending_places[token] = {
                material = material,
                secs = recipe_secs(armed),
            }
            sim.construction.place({
                actor = ev.actor,
                material = material,
                structure = armed,
                at = ev.at,
                token = token,
            })
            return true
        end
        if ev.claim ~= nil and ev.claim.entity ~= nil then
            return { replaced = false }
        end
        if not tile_has_base_and_no_floor(ev.at) then
            return { replaced = false }
        end
        local sel = menu.read_selection(material)
        sim.spawn_task(ev.actor, function()
            if sim.do_after(ev.actor, 0.5, {}) == "interrupted" then
                return
            end
            if not material.alive or not tile_has_base_and_no_floor(ev.at) then
                return
            end
            local live_sel = menu.read_selection(material)
            if live_sel.component ~= sel.component then
                return
            end
            sim.composition.place({
                at = ev.at,
                component = live_sel.component,
                color = live_sel.color,
                controls = live_sel.controls,
                material = material,
                count = 1,
            })
            sim.sound.play({ sound = "smash", at = ev.at })
            sim.message.send({
                recipient = ev.actor,
                message = sim.msg("lunatic/tfs:items.floor_tile.tiled", {}),
            })
            sim.timer.schedule({
                id = REFRESH_TIMER,
                scope = material,
                delay_seconds = 0.1,
            })
        end)
        return true
    end)

    behavior:handle(
        "construction.place.done",
        { kind = "react", issued_by_me = true },
        function(ev: ConstructionPlaceDonePayload)
            local id = ev.token
            if type(id) ~= "number" then
                return
            end
            local pending = pending_places[id]
            pending_places[id] = nil
            if pending == nil or not pending.material.alive then
                return
            end
            menu.sync(pending.material, nil)
            if ev.result == "done" and pending.secs > 0 then
                sim.timer.schedule({
                    id = REFRESH_TIMER,
                    scope = pending.material,
                    delay_seconds = pending.secs + 0.1,
                })
            end
        end
    )
end

return content
