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
local fields_defined = false

local function armed_of(material: Handle): string
    local value = sim.field.get(material, ARMED_KEY)
    return if type(value) == "string" then value else ""
end

local function hand_slot_of(holder: Handle, material: Handle): number?
    if not holder.alive then
        return nil
    end
    local target_key = tostring(material)
    for _, row in ipairs(sim.inventory(holder, { nested = false })) do
        if row.location.kind == "hand" and tostring(row.item) == target_key then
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
    material: Handle,
    material_id: string,
    recipes: { build_recipes.BuildRecipe },
    armed: string
): { [string]: any }
    local have = material.count or 1
    local rows = {}
    for _, row in ipairs(recipes) do
        table.insert(rows, {
            item = material_id,
            recipe = row.recipe,
            sprite = row.sprite,
            have = have,
            cost = row.cost,
            secs = row.secs,
        })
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
    armed_seat: ArmedSeat?
): ()
    watched[tostring(material)] = {
        handle = material,
        material_id = material_id,
        recipes = recipes,
        last_count = material.count or 1,
        armed_seat = armed_seat,
    }
    ui.update_all({
        owner = material,
        view = build_view(material, material_id, recipes, armed),
        actions = ACTIONS,
    })
end

local function sync_watched_entry(key: string, entry: WatchedMaterial): ()
    local material = entry.handle
    if not material.alive then
        watched[key] = nil
        return
    end
    local armed = armed_of(material)
    if armed ~= "" and not armed_seat_holds(entry.armed_seat, material) then
        sim.field.clear({ entity = material, key = ARMED_KEY })
        sync_view(material, entry.material_id, entry.recipes, "", nil)
        if material.tile ~= nil then
            watched[key] = nil
        end
        return
    end
    local count = material.count or 1
    if count ~= entry.last_count then
        sync_view(material, entry.material_id, entry.recipes, armed, entry.armed_seat)
    end
    if material.tile ~= nil then
        watched[key] = nil
    end
end

local function recipe_secs(recipes: { build_recipes.BuildRecipe }, recipe_id: string): number
    for _, row in ipairs(recipes) do
        if row.recipe == recipe_id then
            return row.secs
        end
    end
    return 0
end

-- The compass word from `at` toward a builder on an edge-adjacent tile of
-- the same level, when the recipe faces its builder; nil leaves the
-- engine's default aim.
local function builder_facing(
    recipes: { build_recipes.BuildRecipe },
    recipe_id: string,
    actor: Handle,
    at: TileAddress
): string?
    local faces = false
    for _, row in recipes do
        if row.recipe == recipe_id then
            faces = row.faces_builder == true
        end
    end
    local from = actor.tile
    if not faces or from == nil or from.instance ~= at.instance or from.z ~= at.z then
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
        for key, entry in pairs(watched) do
            sync_watched_entry(key, entry)
        end
    end)
    sim.handle("entity.location.changed", { kind = "react" }, function(ev)
        local material = ev.entity
        local key = tostring(material)
        if not material.alive then
            watched[key] = nil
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
        if armed_of(material) ~= "" then
            sim.field.clear({ entity = material, key = ARMED_KEY })
            if watched[key] ~= nil then
                sync_view(material, proto, recipes, "", nil)
            end
        end
        if material.tile ~= nil then
            watched[key] = nil
        end
    end)
end

function material_build.attach(material_id: string): ()
    ensure_fields()
    local recipes = assert(
        build_recipes.for_material(material_id),
        "no build recipes declared for material: " .. material_id
    )
    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. material_id, { prototype = material_id })
    local next_place_token = 0
    local pending_places: { [number]: PendingPlace } = {}

    behavior:handle("interaction.use", { kind = "replace", route = "self" }, function(ev)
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
        watched[key] = {
            handle = material,
            material_id = material_id,
            recipes = recipes,
            last_count = material.count or 1,
            armed_seat = seat,
        }
        ui.open({
            viewer = ev.actor,
            owner = material,
            possession = true,
            view = build_view(material, material_id, recipes, armed),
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
        sync_view(material, material_id, recipes, next_armed, next_seat)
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
            sync_view(material, material_id, recipes, "", nil)
            return { replaced = false }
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
            facing = builder_facing(recipes, armed, ev.actor, ev.at),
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
                watched[key] = nil
                return
            end
            local prior = watched[key]
            local seat = if prior ~= nil then prior.armed_seat else nil
            sync_view(material, material_id, recipes, armed_of(material), seat)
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
