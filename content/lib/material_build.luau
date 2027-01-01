-- Shared pack-driven build menu for buildable material stacks: self-use opens
-- a possession-bound script UI document listing the material's recipes;
-- selecting a recipe arms it on the stack and clicking a tile places it via
-- `sim.construction.place`. Unarmed clicks decline so direct construction runs.
local build_recipes = require("@lib/build_recipes")

local ARMED_KEY = "lunatic/tfs:build_recipe"
local REFRESH_TIMER = "lunatic/tfs:build_refresh"
local ACTIONS = { select = 64 }

local material_build = {}

type ArmedSeat = {
    holder: Handle,
    holder_key: string,
    slot: number,
}

type WatchedMaterial = {
    handle: Handle,
    material_id: string,
    recipes: { build_recipes.BuildRecipe },
    last_count: number,
    armed_seat: ArmedSeat?,
}

type PendingPlace = {
    material: Handle,
    secs: number,
}

local watched: { [string]: WatchedMaterial } = {}
local watched_count = 0
local fields_defined = false

local function set_watched(key: string, entry: WatchedMaterial?): ()
    local prior = watched[key]
    if prior == nil and entry ~= nil then
        watched_count += 1
    elseif prior ~= nil and entry == nil then
        watched_count -= 1
    end
    watched[key] = entry
end

local function armed_of(material: Handle): string
    local value = sim.field.get(material, ARMED_KEY)
    return if type(value) == "string" then value else ""
end

local function hand_slot_of(holder: Handle, material: Handle): number?
    if not holder.alive then
        return nil
    end
    local rows = sim.inventory(holder, { nested = false })
    for i = 1, #rows do
        local row = rows[i]
        if row.location.kind == "hand" and row.item == material then
            return row.location.slot
        end
    end
    return nil
end

local function armed_seat_holds(seat: ArmedSeat?, material: Handle): boolean
    if seat == nil or material.tile ~= nil then
        return false
    end
    return hand_slot_of(seat.holder, material) == seat.slot
end

local function build_view(
    material_id: string,
    recipes: { build_recipes.BuildRecipe },
    armed: string,
    count: number
): { [string]: any }
    local rows = {}
    for _, row in recipes do
        rows[#rows + 1] = {
            item = material_id,
            recipe = row.recipe,
            sprite = row.sprite,
            have = count,
            cost = row.cost,
            secs = row.secs,
            craft_yield = row.craft_yield,
        }
    end
    return {
        kind = "build",
        material = material_id,
        armed = armed,
        recipes = rows,
    }
end

local function sync_view(
    material: Handle,
    material_id: string,
    recipes: { build_recipes.BuildRecipe },
    armed: string,
    armed_seat: ArmedSeat?,
    sampled_count: number?,
    key: string
): ()
    local count = if sampled_count ~= nil then sampled_count else material.count or 1
    set_watched(key, {
        handle = material,
        material_id = material_id,
        recipes = recipes,
        last_count = count,
        armed_seat = armed_seat,
    })
    ui.update_all({
        owner = material,
        view = build_view(material_id, recipes, armed, count),
        actions = ACTIONS,
    })
end

local function sync_watched_entry(key: string, entry: WatchedMaterial): ()
    local material = entry.handle
    if not material.alive then
        set_watched(key, nil)
        return
    end
    local armed = armed_of(material)
    if armed ~= "" and not armed_seat_holds(entry.armed_seat, material) then
        sim.field.clear({ entity = material, key = ARMED_KEY })
        sync_view(material, entry.material_id, entry.recipes, "", nil, nil, key)
        if material.tile ~= nil then
            set_watched(key, nil)
        end
        return
    end
    local count = material.count or 1
    if count ~= entry.last_count then
        sync_view(material, entry.material_id, entry.recipes, armed, entry.armed_seat, count, key)
    end
    if material.tile ~= nil then
        set_watched(key, nil)
    end
end

local function recipe_secs(recipes: { build_recipes.BuildRecipe }, recipe_id: string): number
    for _, row in recipes do
        if row.recipe == recipe_id then
            return row.secs
        end
    end
    return 0
end

-- The compass word from `at` toward a builder on an edge-adjacent tile of
-- the same level, or nil from any other tile.
type Compass = "north" | "south" | "east" | "west"

local function toward(actor: Handle, at: TileAddress): Compass?
    local from = actor.tile
    if from == nil or from.instance ~= at.instance or from.z ~= at.z then
        return nil
    end
    local dx, dy = from.x - at.x, from.y - at.y
    if dx == 0 and dy == -1 then
        return "north"
    elseif dx == 0 and dy == 1 then
        return "south"
    elseif dx == 1 and dy == 0 then
        return "east"
    elseif dx == -1 and dy == 0 then
        return "west"
    end
    return nil
end

-- A recipe that faces its builder aims at the builder's edge, or refuses
-- with a message key: from a tile not edge-adjacent (tg builds only on the
-- builder's own edge, stack.dm:465-472), or onto an edge a rival already
-- holds (glass.dm:154 CRAFT_CHECK_DIRECTION, stack.dm:542-543).
type Aim = { facing: Compass?, refused: string? }

local function aim_of(
    recipes: { build_recipes.BuildRecipe },
    recipe_id: string,
    actor: Handle,
    at: TileAddress
): Aim
    local rule: build_recipes.BuilderAim? = nil
    for _, row in recipes do
        if row.recipe == recipe_id then
            rule = row.faces_builder
        end
    end
    if rule == nil then
        return {}
    end
    local facing = toward(actor, at)
    if facing == nil then
        return { refused = rule.unaimed }
    end
    if sim.door.on_face(at, facing) ~= nil then
        return { refused = rule.taken }
    end
    -- One tile's things; a rival is a short pack-named list.
    local occupants = sim.query.things({
        center = at,
        shape = { circle = { radius = 0 } },
        filter = { placement = "placed", kind = "structure" },
    })
    if occupants.cut_short then
        return { refused = rule.unaimed }
    end
    for _, thing in occupants.rows do
        local proto = thing.prototype
        if proto ~= nil and table.find(rule.rivals, proto) ~= nil and thing.facing == facing then
            return { refused = rule.taken }
        end
    end
    return { facing = facing }
end

local function ensure_fields(): ()
    if fields_defined then
        return
    end
    fields_defined = true
    sim.define("entity_field", ARMED_KEY, {
        schema = { kind = "str", max_bytes = 64 },
        replicate = "server",
    })
    local refresh_timer = sim.define("timer", REFRESH_TIMER, { scope = "entity" })
    refresh_timer:handle("timer.fire", { kind = "react" }, function(ev: TimerFirePayload)
        if ev.timer ~= REFRESH_TIMER then
            return
        end
        local material = ev.scope_entity
        if material == nil then
            return
        end
        local key = tostring(material)
        local entry = watched[key]
        if entry ~= nil then
            entry.handle = material
            sync_watched_entry(key, entry)
        end
    end)
    sim.handle("clock.second", { kind = "react" }, function()
        for key, entry in watched do
            sync_watched_entry(key, entry)
        end
    end)
    sim.handle("entity.location.changed", { kind = "react" }, function(ev)
        -- Arming a recipe always installs its watch in the same callback.
        if watched_count == 0 then
            return
        end
        local material = ev.entity
        local key: string? = nil
        -- Two handle comparisons cost no string keys and avoid querying
        -- liveness and prototype on unrelated movers. Keep larger sets keyed.
        if watched_count <= 2 then
            for watched_key, entry in watched do
                if entry.handle == material then
                    key = watched_key
                    break
                end
            end
            if key == nil then
                return
            end
        end
        if not material.alive then
            set_watched(key or tostring(material), nil)
            return
        end
        local proto = material.prototype
        if proto == nil then
            return
        end
        local recipes = build_recipes.for_material(proto)
        if recipes == nil then
            return
        end
        local watched_key = key or tostring(material)
        if key == nil and watched[watched_key] == nil then
            return
        end
        if armed_of(material) ~= "" then
            sim.field.clear({ entity = material, key = ARMED_KEY })
            if watched[watched_key] ~= nil then
                sync_view(material, proto, recipes, "", nil, nil, watched_key)
            end
        end
        if material.tile ~= nil then
            set_watched(watched_key, nil)
        end
    end)
end

export type AttachOpts = {
    on_gesture: ((ev: InteractionUsePayload) -> boolean?)?,
}

function material_build.attach(material_id: string, opts: AttachOpts?): ()
    ensure_fields()
    local recipes = assert(
        build_recipes.for_material(material_id),
        "no build recipes declared for material: " .. material_id
    )
    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. material_id, { prototype = material_id })
    local next_place_token = 0
    local pending_places: { [number]: PendingPlace } = {}
    local on_gesture = if opts ~= nil then opts.on_gesture else nil

    behavior:handle("interaction.use", { kind = "replace", route = "self" }, function(ev)
        if on_gesture ~= nil and on_gesture(ev) == true then
            return true
        end
        local material = ev.subject
        local key = tostring(material)
        local prior = watched[key]
        local armed = armed_of(material)
        local seat = if prior ~= nil then prior.armed_seat else nil
        if
            armed ~= ""
            and (
                seat == nil
                or seat.holder_key ~= tostring(ev.actor)
                or hand_slot_of(ev.actor, material) ~= seat.slot
            )
        then
            sim.field.clear({ entity = material, key = ARMED_KEY })
            armed = ""
            seat = nil
        end
        local count = material.count or 1
        set_watched(key, {
            handle = material,
            material_id = material_id,
            recipes = recipes,
            last_count = count,
            armed_seat = seat,
        })
        ui.open({
            viewer = ev.actor,
            owner = material,
            possession = true,
            view = build_view(material_id, recipes, armed, count),
            actions = ACTIONS,
        })
        return true
    end)

    behavior:handle("interaction.act", { kind = "replace", route = "act" }, function(ev)
        if ev.action ~= "select" then
            return { replaced = false }
        end
        local material = ev.subject
        local current = armed_of(material)
        local wanted = if type(ev.value) == "string" then ev.value else ""
        local chosen_recipe: build_recipes.BuildRecipe? = nil
        if wanted ~= "" then
            for _, row in recipes do
                if row.recipe == wanted then
                    chosen_recipe = row
                    break
                end
            end
        end
        if chosen_recipe ~= nil and chosen_recipe.craft_item ~= nil then
            local have = material.count or 1
            local site = ev.actor.tile
            if not material.alive or have < chosen_recipe.cost then
                sim.message.send({
                    recipient = ev.actor,
                    message = sim.msg("lunatic/tfs:lib.material_build.craft_insufficient", {}),
                })
                return true
            end
            if site == nil then
                sim.message.send({
                    recipient = ev.actor,
                    message = sim.msg("lunatic/tfs:lib.material_build.craft_blocked", {}),
                })
                return true
            end
            local yield_count = chosen_recipe.craft_yield or 1
            local refusal = sim.entity.spawn({
                definition = chosen_recipe.craft_item,
                at = site,
                initial = { units = yield_count },
            })
            if refusal ~= nil then
                sim.message.send({
                    recipient = ev.actor,
                    message = sim.msg("lunatic/tfs:lib.material_build.craft_blocked", {}),
                })
                return true
            end
            for _ = 1, chosen_recipe.cost do
                material:consume(nil, "destroy")
            end
            sim.sound.play({ sound = "smash", at = site })
            local msg_key = chosen_recipe.craft_message or "lunatic/tfs:lib.material_build.crafted"
            sim.message.send({
                recipient = ev.actor,
                message = sim.msg(msg_key, { count = yield_count }),
            })
            local remaining = have - chosen_recipe.cost
            if remaining > 0 then
                local prior = watched[tostring(material)]
                local seat = if prior ~= nil then prior.armed_seat else nil
                sync_view(material, material_id, recipes, current, seat, remaining, tostring(material))
            else
                set_watched(tostring(material), nil)
            end
            return true
        end
        local next_armed = ""
        if wanted ~= "" and wanted ~= current then
            if not build_recipes.has_recipe(material_id, wanted) then
                return true
            end
            next_armed = wanted
        end
        local next_seat: ArmedSeat? = nil
        if next_armed == "" then
            sim.field.clear({ entity = material, key = ARMED_KEY })
        else
            sim.field.set({ entity = material, key = ARMED_KEY, value = next_armed })
            local slot = hand_slot_of(ev.actor, material)
            if slot ~= nil then
                next_seat = {
                    holder = ev.actor,
                    holder_key = tostring(ev.actor),
                    slot = slot,
                }
            end
        end
        sync_view(material, material_id, recipes, next_armed, next_seat, nil, tostring(material))
        return true
    end)

    behavior:handle("interaction.use", {
        kind = "replace",
        route = "use",
        hidden = "armed recipe placement; unarmed clicks use native construction hints",
    }, function(ev)
        local material = ev.subject
        local armed = armed_of(material)
        if armed == "" then
            return { replaced = false }
        end
        -- A recipe lands on the map: a thing worn, held or stowed has no tile
        -- of its own, and `ev.at` is then only where the builder stands.
        local target = ev.target
        if target ~= nil and target.tile == nil then
            return { replaced = false }
        end
        local key = tostring(material)
        local prior = watched[key]
        local seat = if prior ~= nil then prior.armed_seat else nil
        if
            seat ~= nil
            and (
                seat.holder_key ~= tostring(ev.actor)
                or hand_slot_of(ev.actor, material) ~= seat.slot
            )
        then
            sim.field.clear({ entity = material, key = ARMED_KEY })
            sync_view(material, material_id, recipes, "", nil, nil, key)
            return { replaced = false }
        end
        local aim = aim_of(recipes, armed, ev.actor, ev.at)
        if aim.refused ~= nil then
            sim.message.send({ recipient = ev.actor, message = sim.msg(aim.refused, {}) })
            return true
        end
        next_place_token += 1
        local token = next_place_token
        pending_places[token] = {
            material = material,
            secs = recipe_secs(recipes, armed),
        }
        sim.construction.place({
            actor = ev.actor,
            material = material,
            structure = armed,
            at = ev.at,
            facing = aim.facing,
            token = token,
        })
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
            if pending == nil then
                return
            end
            local material = pending.material
            local key = tostring(material)
            if not material.alive then
                set_watched(key, nil)
                return
            end
            local prior = watched[key]
            local seat = if prior ~= nil then prior.armed_seat else nil
            sync_view(material, material_id, recipes, armed_of(material), seat, nil, key)
            if ev.result == "done" and pending.secs > 0 then
                sim.timer.schedule({
                    id = REFRESH_TIMER,
                    scope = material,
                    delay_seconds = pending.secs + 0.1,
                })
            end
        end
    )
end

return material_build
