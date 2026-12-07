-- Hazard diamond initialization: reads the map blend named by the placement's
-- `blend` knob via `sim.blend.hazard` and paints the NFPA 704 overlay stack
-- once via `sim.appearance.set_layers`. An unfilled placard wears nothing.
local content = {
    id = "hazard_diamond",
}

local BLEND_FIELD = "lunatic/tfs:placard_blend"

local HEALTH_SPRITES: { string } = {
    "nfpa_704_health_0",
    "nfpa_704_health_1",
    "nfpa_704_health_2",
    "nfpa_704_health_3",
    "nfpa_704_health_4",
}

local FIRE_SPRITES: { string } = {
    "nfpa_704_fire_0",
    "nfpa_704_fire_1",
    "nfpa_704_fire_2",
    "nfpa_704_fire_3",
    "nfpa_704_fire_4",
}

local INSTABILITY_SPRITES: { string } = {
    "nfpa_704_reactivity_0",
    "nfpa_704_reactivity_1",
    "nfpa_704_reactivity_2",
    "nfpa_704_reactivity_3",
    "nfpa_704_reactivity_4",
}

-- Worst first: what will kill you outright, then what will keep killing you,
-- then what will kill the next person, then the two that only matter in quantity.
local SPECIAL_PRIORITY: { { string } } = {
    { "skull", "nfpa_704_special_skull" },
    { "radioactive", "nfpa_704_special_radioactive" },
    { "biohazard", "nfpa_704_special_biohazard" },
    { "water_reactive", "nfpa_704_special_water_reactive" },
    { "asphyxiant", "nfpa_704_special_asphyxiant" },
    { "oxidizer", "nfpa_704_special_oxidizer" },
}

local function has_special(specials: { string }, word: string): boolean
    for _, candidate in ipairs(specials) do
        if candidate == word then
            return true
        end
    end
    return false
end

local function layers_for_summary(summary: BlendHazardRead): { string }
    local layers: { string } = {}
    local health = HEALTH_SPRITES[summary.health + 1]
    if health ~= nil then
        table.insert(layers, health)
    end
    local fire = FIRE_SPRITES[summary.fire + 1]
    if fire ~= nil then
        table.insert(layers, fire)
    end
    local instability = INSTABILITY_SPRITES[summary.instability + 1]
    if instability ~= nil then
        table.insert(layers, instability)
    end
    for _, row in ipairs(SPECIAL_PRIORITY) do
        if has_special(summary.specials, row[1]) then
            table.insert(layers, row[2])
            break
        end
    end
    return layers
end

if sim ~= nil then
    sim.define("entity_field", BLEND_FIELD, {
        schema = { kind = "str", max_bytes = 128 },
        replicate = "server",
    })

    local behavior =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    behavior:handle("entity.initialize.done", { kind = "react" }, function(ev)
        local blend = sim.field.get(ev.entity, BLEND_FIELD)
        if type(blend) ~= "string" or blend == "" then
            return
        end
        local summary = sim.blend.hazard({ blend = blend, map = ev.entity.tile })
        if summary == nil then
            return
        end
        sim.appearance.set_layers({
            subject = ev.entity,
            layers = layers_for_summary(summary),
        })
    end)
end

return content
