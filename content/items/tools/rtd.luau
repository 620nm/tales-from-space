local action_rules = require("@lib/action_rules")
local floor_tiling = require("@lib/floor_tiling")
local item_actions = require("@lib/item_actions")
local physical_profiles = require("@lib/physical_profiles")
local tiling_menu = require("@lib/tiling_menu")

-- Rapid Tiling Device (RTD): tg's `/obj/item/construction/rtd`
-- (code/game/objects/items/rcd/RTD.dm). Shares its configuration menu
-- (`lib/tiling_menu.luau`) and declarative layout table (`lib/floor_tiling.luau`)
-- with in-hand `floor_tile` stacks and the map editor's floor preset families.
local MAX_MATTER = 350
local MODE_BUILD, MODE_DECONSTRUCT, MODE_COPY = 0, 1, 2

local MATTER_FIELD = "lunatic/tfs:rtd_matter"
local DECALS_FIELD = "lunatic/tfs:rtd_decals"

-- Matter per unit from tg `sheet_types.dm`, `glass.dm`, and `tile_iron.dm`.
local REFILL_VALUES: { [string]: number } = {
    metal = 4,
    glass = 4,
    rglass = 6,
    plasteel = 12,
    floor_tile = 1,
}
table.freeze(REFILL_VALUES)

local content = {
    id = "rtd",
    category = "tools/engineering",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.rtd.name",
    name = "rapid tiling device",
    sprite = "rtd",
    inhand_sprite = { "held_rtd_l", "held_rtd_r" },
    pickup_sound = "rpd_pickup",
    drop_sound = "rpd_drop",
    acts_on_items = true,
    ranged_use = {
        range = 7,
        crossing = "sight",
        visual_layer = "effects",
        cooldown_seconds = 0.2,
        effect = "spray_puff",
        sound = "click",
    },
    dials = tiling_menu.dials({ mode = "rtd" }),
    properties = tiling_menu.properties({ mode = "rtd" }),
    interaction_labels = {
        self = { label = "lunatic/tfs:ui.affordance.view_interface" },
    },
    actions = {
        action_rules.primary("use_rtd", true),
        action_rules.self_use("view_interface"),
    },
}

if sim ~= nil then
    sim.define("entity_field", MATTER_FIELD, {
        schema = "int",
        replicate = "server",
    })
    sim.define("entity_field", DECALS_FIELD, {
        schema = {
            kind = "list",
            max_len = 8,
            item = { kind = "str", max_bytes = 96 },
        },
        replicate = "server",
    })

    local function matter_of(item: Handle): number
        local raw = sim.field.get(item, MATTER_FIELD)
        if type(raw) ~= "number" then
            return MAX_MATTER
        end
        if raw < 0 then
            return 0
        end
        if raw > MAX_MATTER then
            return MAX_MATTER
        end
        return raw
    end

    local function decals_of(item: Handle): { string }
        local raw = sim.field.get(item, DECALS_FIELD)
        if type(raw) ~= "table" then
            return {}
        end
        return raw :: { string }
    end

    local function sync_charge_overlay(item: Handle): ()
        if not item.alive then
            return
        end
        local matter = matter_of(item)
        if matter <= 0 then
            sim.appearance.set_layers({ subject = item, layers = { "rtd_empty" } })
            return
        end
        local band = (matter * 10 + MAX_MATTER - 1) // MAX_MATTER
        if band < 1 then
            band = 1
        elseif band > 10 then
            band = 10
        end
        sim.appearance.set_layers({ subject = item, layers = { "rtd_charge" .. band } })
    end

    local function set_matter(item: Handle, value: number): ()
        local clamped = value
        if clamped < 0 then
            clamped = 0
        elseif clamped > MAX_MATTER then
            clamped = MAX_MATTER
        end
        sim.field.set({ entity = item, key = MATTER_FIELD, value = clamped })
        sync_charge_overlay(item)
    end

    local function clear_decals(item: Handle, actor: Handle): ()
        sim.field.clear({ entity = item, key = DECALS_FIELD })
        sim.message.send({
            recipient = actor,
            message = sim.msg("lunatic/tfs:items.rtd.decals_cleared", {}),
        })
    end

    local menu = tiling_menu.setup({
        mode = "rtd",
        read_rtd = function(item: Handle)
            return {
                matter = matter_of(item),
                max_matter = MAX_MATTER,
                copied_decals = #decals_of(item),
            }
        end,
        on_clear_decals = clear_decals,
    })

    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    behavior:handle("entity.initialize.done", { kind = "react" }, function(ev)
        if ev.entity ~= nil and ev.entity.alive then
            sync_charge_overlay(ev.entity)
        end
    end)

    behavior:handle("examine.lines", { kind = "transform" }, function(ev: ExamineLinesPayload)
        local lines = table.clone(ev.lines)
        if ev.subject ~= nil and ev.subject.alive then
            lines[#lines + 1] = {
                key = "rtd_matter",
                message = sim.msg("lunatic/tfs:items.rtd.examine_matter", {
                    matter = matter_of(ev.subject),
                    max = MAX_MATTER,
                }),
            }
        end
        return { lines = lines }
    end)

    behavior:handle("interaction.use", { kind = "replace", route = "self" }, menu.open)
    item_actions.attach(behavior, {
        id = content.id,
        sprite = content.sprite,
        label = "lunatic/tfs:ui.actions.rtd",
    }, menu.open, menu.act)

    local function mode_of(item: Handle): number
        local row = sim.dial.read(item, "mode")
        return if row ~= nil then row.index else MODE_BUILD
    end

    local function find_floor_cover(at: TileAddress): (TileComponentInfo?, floor_tiling.ComponentLookup?, boolean)
        local has_base = false
        for _, row in sim.components_at(at) do
            if row.component == "station_base" then
                has_base = true
            elseif row.component ~= "roof_membrane" then
                return row, floor_tiling.lookup_component(row.component), true
            end
        end
        return nil, nil, has_base
    end

    local function replay_decals(item: Handle, at: TileAddress): ()
        for _, encoded in decals_of(item) do
            local parts = string.split(encoded, "|")
            local decal_id = parts[1]
            if decal_id ~= nil and decal_id ~= "" then
                local paint: string? = if parts[2] ~= nil and parts[2] ~= "" then parts[2] else nil
                local facing: string? = if parts[3] ~= nil and parts[3] ~= "" then parts[3] else nil
                if sim.decal_installable(at, decal_id, paint) then
                    sim.decal.place({
                        at = at,
                        decal = decal_id,
                        color = paint,
                        facing = facing,
                    })
                end
            end
        end
    end

    local function try_refill(item: Handle, user: Handle, target: Handle): boolean
        local proto = target.prototype
        if proto == nil then
            return false
        end
        local value_each = REFILL_VALUES[proto]
        if value_each == nil then
            return false
        end
        local held_by_user = sim.custody.holder(target) == user
        if not held_by_user then
            local user_at = user.tile
            local target_at = target.tile
            if
                user_at == nil
                or target_at == nil
                or user_at.instance ~= target_at.instance
                or user_at.z ~= target_at.z
                or math.max(math.abs(target_at.x - user_at.x), math.abs(target_at.y - user_at.y))
                    > 1
            then
                return false
            end
        end
        local current = matter_of(item)
        local missing = MAX_MATTER - current
        if missing <= 0 then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.rtd.full", {}),
            })
            return true
        end
        local available = target.count or 1
        local need = (missing + value_each - 1) // value_each
        local take = if need < available then need else available
        local added = take * value_each
        local next_matter = current + added
        if next_matter > MAX_MATTER then
            next_matter = MAX_MATTER
            added = next_matter - current
        end
        for _ = 1, take do
            target:consume(nil, "destroy")
        end
        set_matter(item, next_matter)
        menu.sync(item, nil)
        local sound_at = user.tile or target.tile
        if sound_at ~= nil then
            sim.sound.play({ sound = "click", at = sound_at })
        end
        sim.message.send({
            recipient = user,
            message = sim.msg("lunatic/tfs:items.rtd.refilled", {
                added = added,
                matter = next_matter,
                max = MAX_MATTER,
            }),
        })
        return true
    end

    behavior:handle("interaction.use", { kind = "replace", route = "use" }, function(ev)
        local item, user, at = ev.subject, ev.actor, ev.at
        local clicked = ev.claim
        if clicked ~= nil and clicked.entity ~= nil then
            if try_refill(item, user, clicked.entity) then
                return true
            end
            return { replaced = false }
        end

        local mode = mode_of(item)
        if mode == MODE_COPY then
            local comp, lookup = find_floor_cover(at)
            if comp == nil or lookup == nil then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.rtd.nothing_to_copy", {}),
                })
                return true
            end
            local layer_index = if comp.controls.power == "open" or comp.controls.pipe == "open"
                then 1
                else 0
            menu.apply_selection(item, {
                set_id = lookup.set_id,
                kind_id = lookup.kind_id,
                paint_index = floor_tiling.paint_for_color(comp.color),
                direction = lookup.direction,
                layer_index = layer_index,
            })
            local encoded: { string } = {}
            for _, decal in sim.decals_at(at) do
                if #encoded >= 8 then
                    break
                end
                encoded[#encoded + 1] = decal.decal
                    .. "|"
                    .. (decal.paint or "")
                    .. "|"
                    .. (decal.facing or "")
            end
            sim.field.set({ entity = item, key = DECALS_FIELD, value = encoded })
            menu.sync(item, nil)
            sim.sound.play({ sound = "click", at = at })
            if #encoded > 0 then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.rtd.copied_with_decals", {
                        tile = comp.component,
                        count = #encoded,
                    }),
                })
            else
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.rtd.copied", {
                        tile = comp.component,
                    }),
                })
            end
            return true
        end

        if mode == MODE_DECONSTRUCT then
            local comp, lookup = find_floor_cover(at)
            if comp == nil or lookup == nil then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.rtd.no_floor_here", {}),
                })
                return true
            end
            local base_cost = floor_tiling.rtd_cost(lookup.set_id, lookup.kind_id)
            local cost = floor_tiling.deconstruct_cost(base_cost)
            local have = matter_of(item)
            if have < cost then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.rtd.no_matter", {
                        need = cost,
                        have = have,
                    }),
                })
                return true
            end
            local expected_instance = comp.instance
            local expected_name = comp.component
            sim.spawn_task(user, function()
                if sim.do_after(user, base_cost * 0.25, {}) == "interrupted" then
                    return
                end
                if not item.alive then
                    return
                end
                local live_comp = find_floor_cover(at)
                if live_comp == nil or live_comp.instance ~= expected_instance then
                    return
                end
                local live_have = matter_of(item)
                if live_have < cost then
                    sim.message.send({
                        recipient = user,
                        message = sim.msg("lunatic/tfs:items.rtd.no_matter", {
                            need = cost,
                            have = live_have,
                        }),
                    })
                    return
                end
                set_matter(item, live_have - cost)
                menu.sync(item, nil)
                sim.composition.remove({ at = at, instance = expected_instance })
                sim.sound.play({ sound = "crowbar", at = at })
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.rtd.deconstructed", {
                        tile = expected_name,
                    }),
                })
            end)
            return true
        end

        -- Build mode
        local existing, _, has_base = find_floor_cover(at)
        if not has_base or existing ~= nil then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.rtd.no_plating", {}),
            })
            return true
        end
        local sel = menu.read_selection(item)
        local cost = floor_tiling.rtd_cost(sel.set_id, sel.kind_id)
        local have = matter_of(item)
        if have < cost then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.rtd.no_matter", {
                    need = cost,
                    have = have,
                }),
            })
            return true
        end
        sim.spawn_task(user, function()
            if sim.do_after(user, cost * 0.15, {}) == "interrupted" then
                return
            end
            if not item.alive then
                return
            end
            local live_sel = menu.read_selection(item)
            if live_sel.component ~= sel.component
                or live_sel.paint_index ~= sel.paint_index
                or live_sel.layer_index ~= sel.layer_index
            then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.rtd.selection_changed", {}),
                })
                return
            end
            local live_existing, _, live_base = find_floor_cover(at)
            if not live_base or live_existing ~= nil then
                return
            end
            local live_have = matter_of(item)
            if live_have < cost then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.rtd.no_matter", {
                        need = cost,
                        have = live_have,
                    }),
                })
                return
            end
            set_matter(item, live_have - cost)
            menu.sync(item, nil)
            sim.composition.place({
                at = at,
                component = live_sel.component,
                color = live_sel.color,
                controls = live_sel.controls,
            })
            replay_decals(item, at)
            sim.sound.play({ sound = "smash", at = at })
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.rtd.built", {
                    tile = live_sel.component,
                }),
            })
        end)
        return true
    end)
end

return content
