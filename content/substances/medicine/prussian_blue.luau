-- Prussian blue: ferric ferrocyanide suspension that accelerates recovery from
-- acute radiation burden and clears accompanying toxin wear.
--
-- interactions we use:
--   Fe + C + K + NH3(l) -> 2 prussian_blue (prussian_blue)
-- interactions we know exist but don't need:
--   Prussian blue + Cs-137 / Tl-201 gut ion exchange: the pack carries heavy
--     actinide/alpha chains rather than cesium/thallium, so Prussian blue acts
--     as a systemic burden-repair accelerator (docs/RADIATION.md)
--
-- Physical constants: molar mass 306.89 g/mol (soluble Prussian blue monomer
-- KFe[Fe(CN)6], IUPAC), shelf flat `cv = 100.0` J/(mol*K) and `unmodeled =
-- "liquid"` oral/injectable suspension (D2, docs/CHEMISTRY.md), density
-- 1.80 g/mL (ferric ferrocyanide crystal density, CRC Handbook 97th ed.).
-- `metabolism_rate = 0.0025` matches the c2/medicine bench cadence
-- (`content/substances/multiver.luau`).
local content = {
    id = "prussian_blue",
    name = "prussian blue",
    molar_mass = 306.89,
    cv = 100.0,
    phase = { unmodeled = "liquid" },
    density = { liquid = 1.80 },
    metabolism_rate = 0.0025,
    -- Deep ferric ferrocyanide pigment blue.
    color = "#1B4F9C",
    -- Dosed medicine: mild health scale, non-flammable, stable.
    hazard = { health = 1, fire = 0, instability = 0 },
}

if sim ~= nil then
    local MSG_WARMTH = "lunatic/tfs:substances.prussian_blue.steady_warmth"
    local MSG_OVERDOSE = "lunatic/tfs:substances.prussian_blue.overdose"

    -- Accelerated burden clearance (0.22 Sv per 2 s pass = 0.11 Sv/s; one
    -- 0.05 mol dose heals 4.4 Sv over 40 s, bringing a 5.5 Sv ARS patient
    -- below the 4 Sv severe line before crit when paired with KI).
    local BURDEN_HEAL_SV = 0.22
    local TOX_HEAL = 1.0
    -- Stacking more than 0.15 mol (~60 u, three full doses) in circulation at
    -- once causes mild liver wear while metabolizing.
    local OVERDOSE_THRESHOLD_MOL = 0.15
    local OVERDOSE_LIVER_WEAR = 0.5
    local MSG_CHANCE = 0.1

    sim.define("message", MSG_WARMTH, { placeholders = {} })
    sim.define("message", MSG_OVERDOSE, { placeholders = {} })

    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    local function remaining_moles(mob: Handle): number
        local circ = sim.matter_read(mob)
        if circ == nil then
            return 0.0
        end
        local phases = circ.contents[content.id]
        if phases == nil then
            return 0.0
        end
        return (phases.solid or 0)
            + (phases.liquid or 0)
            + (phases.gas or 0)
            + (phases.suspended or 0)
    end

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
        if not mob.alive then
            return
        end

        local dose = sim.radiation.get_dose(mob)
        if dose ~= nil and dose.burden_sv > 0 then
            sim.radiation.heal_dose(mob, BURDEN_HEAL_SV * scale)
        end
        sim.healing.apply({ target = mob, amounts = { tox = TOX_HEAL * scale } })

        if remaining_moles(mob) > OVERDOSE_THRESHOLD_MOL then
            sim.component.wear({
                host = mob,
                selector = "liver",
                amount = OVERDOSE_LIVER_WEAR * scale,
            })
            if sim.random("substance_prussian_blue_od") < MSG_CHANCE then
                sim.message.send({
                    recipient = mob,
                    message = sim.msg(MSG_OVERDOSE, {}),
                })
            end
        elseif sim.random("substance_prussian_blue") < MSG_CHANCE then
            sim.message.send({
                recipient = mob,
                message = sim.msg(MSG_WARMTH, {}),
            })
        end
    end

    script_definition:handle("mob.life", { kind = "react", route = "metabolize" }, on_metabolize)
end

return content
