-- Shared pack-driven build menu for buildable material stacks: self-use opens
-- a possession-bound script UI document listing the material's recipes;
-- selecting a recipe arms it on the stack and clicking a tile places it via
-- `sim.construction.place`. Unarmed clicks decline so direct construction runs.
local build_recipes = require("@lib/build_recipes")

local ARMED_KEY = "lunatic/tfs:build_recipe"
local ACTIONS = { select = 64 }

local material_build = {}

local fields_defined = false

local function ensure_fields(): ()
    if fields_defined then
        return
    end
    fields_defined = true
    sim.define("entity_field", ARMED_KEY, {
        schema = { kind = "str", max_bytes = 64 },
        replicate = "server",
    })
end

local function armed_of(material: Handle): string
    local value = sim.field.get(material, ARMED_KEY)
    return if type(value) == "string" then value else ""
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
            label = row.label,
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

function material_build.attach(material_id: string): ()
    ensure_fields()
    local recipes = assert(
        build_recipes.for_material(material_id),
        "no build recipes declared for material: " .. material_id
    )
    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. material_id, { prototype = material_id })
    local next_place_token = 0
    local pending_places: { [number]: Handle } = {}

    behavior:handle("interaction.use", { kind = "replace", route = "self" }, function(ev)
        local material = ev.subject
        ui.open({
            viewer = ev.actor,
            owner = material,
            possession = true,
            view = build_view(material, material_id, recipes, armed_of(material)),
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
        if next_armed == "" then
            sim.field.clear({ entity = material, key = ARMED_KEY })
        else
            sim.field.set({ entity = material, key = ARMED_KEY, value = next_armed })
        end
        ui.update_all({
            owner = material,
            view = build_view(material, material_id, recipes, next_armed),
            actions = ACTIONS,
        })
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
        next_place_token += 1
        local token = next_place_token
        pending_places[token] = material
        sim.construction.place({
            actor = ev.actor,
            material = material,
            structure = armed,
            at = ev.at,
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
            local material = pending_places[id]
            pending_places[id] = nil
            if material == nil or not material.alive then
                return
            end
            ui.update_all({
                owner = material,
                view = build_view(material, material_id, recipes, armed_of(material)),
                actions = ACTIONS,
            })
        end
    )

    behavior:handle("entity.location.changed", { kind = "react" }, function(ev)
        local material = ev.entity
        if material.alive and armed_of(material) ~= "" then
            sim.field.clear({ entity = material, key = ARMED_KEY })
        end
    end)
end

return material_build
