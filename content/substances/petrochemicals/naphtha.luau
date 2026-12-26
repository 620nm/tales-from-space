-- Light hydrocarbon fuel, solvent and feedstock, represented as C8H16.
-- The fixed liquid phase and rounded mass convention are documented in
-- docs/PETROCHEMISTRY.md; this is a blend, not a pure compound.
local content = {
    id = "naphtha",
    name = "naphtha",
    molar_mass = 112.22,
    cv = 100.0,
    metabolism_rate = 0.004,
    phase = { unmodeled = "liquid" },
    -- A light hydrocarbon blend. Convention rather than a pure-compound
    -- measurement (docs/CHEMISTRY.md, D2).
    density = { liquid = 0.75 },
    flow = {
        viscosity = 0.7,
        surface_tension = 25.0,
        contact_angle = 15,
    },
    -- Fuel use is intentionally close to the old torch fuel's gameplay
    -- feel while using the new name and the blend's broader applications.
    burn = { k = 2100, rate = 0.00125 },
    color = "#9B5A24",
    group = "volatile",
    hazard = { health = 1, fire = 3, instability = 1 },
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    local function on_metabolize(ev: MobLifePayload): ()
        local amount = ev.amount
        if amount == nil or content.metabolism_rate <= 0 then
            return
        end
        local scale = amount / content.metabolism_rate
        if scale <= 0 then
            return
        end
        local mob = ev.entity
        -- Burn rather than brute: swallowed fuel should not open external bleed stacks.
        sim.damage.apply({ target = mob, amounts = { burn = 1.0 * scale } })
        if sim.random("substance_naphtha") < 0.125 then
            sim.message.send({
                recipient = mob,
                message = sim.msg("lunatic/tfs:substances.naphtha.your_throat_burns", {}),
            })
        end
    end
    script_definition:handle("mob.life", { kind = "react", route = "metabolize" }, on_metabolize)
end

return content
