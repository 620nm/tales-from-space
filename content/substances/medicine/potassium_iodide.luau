-- Potassium iodide: KI, general radioprotectant and gentle burden reducer.
--
-- interactions we use:
--   2 K + I2(s) -> 2 KI (potassium_iodide)
-- interactions we know exist but don't need:
--   2 K + 2 H2O -> 2 KOH + H2: alkali-metal water explosion is deferred
--   KI + H2O2 -> I2 + KOH: peroxide oxidation has no peroxide substance here
--
-- Clinical departure (docs/RADIATION.md): real KI only saturates the thyroid
-- against radioactive iodine-131 uptake. Tales from Space does not model
-- thyroid iodine kinetics, so active KI halves ongoing radiation dose rates
-- through the `radiation.dose` transform and gently reduces acute burden.
--
-- Physical constants: molar mass 166.00 g/mol (IUPAC / NIST for KI), shelf
-- flat `cv = 100.0` J/(mol*K) and `unmodeled = "liquid"` medicinal solution
-- (D2, docs/CHEMISTRY.md), density 1.70 g/mL (saturated aqueous KI solution,
-- CRC Handbook 97th ed.). `metabolism_rate = 0.0025` matches the c2/medicine
-- bench cadence (half base metabolism; content/substances/multiver.luau).
-- tg: /datum/reagent/medicine/potass_iodide (medicine_reagents.dm:513-527).
local content = {
    id = "potassium_iodide",
    name = "potassium iodide",
    molar_mass = 166.0,
    cv = 100.0,
    phase = { unmodeled = "liquid" },
    density = { liquid = 1.70 },
    metabolism_rate = 0.0025,
    -- Warm amber tint through glass (tg: medicine_reagents.dm:516).
    color = "#BAA15D",
    -- Dosed medicine: mild health scale, non-flammable, stable.
    hazard = { health = 1, fire = 0, instability = 0 },
}

if sim ~= nil then
    local RADIOPROTECT_UNTIL_FIELD = "lunatic/tfs:ki_protect_until_tick"
    local MSG_TASTE = "lunatic/tfs:substances.potassium_iodide.metallic_taste"

    -- Active KI refreshes a 6 s protection window (three 2 s metabolism
    -- passes) so ongoing dose-rate halving stays continuous between passes.
    local PROTECT_WINDOW_S = 6.0
    local DOSE_SCALE = 0.5
    -- Gentle burden reduction (0.06 Sv per 2 s pass = 0.03 Sv/s; 0.05 mol
    -- clears 1.2 Sv over 40 s) plus light toxin relief while irradiated.
    local BURDEN_HEAL_SV = 0.06
    local TOX_HEAL = 0.5
    local TASTE_CHANCE = 0.1

    sim.define("entity_field", RADIOPROTECT_UNTIL_FIELD, {
        schema = "int",
        replicate = "server",
    })
    sim.define("message", MSG_TASTE, { placeholders = {} })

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
        local until_tick = (sim.tick() + sim.ticks(PROTECT_WINDOW_S)) // 1
        sim.field.set({
            entity = mob,
            key = RADIOPROTECT_UNTIL_FIELD,
            value = until_tick,
        })

        local dose = sim.radiation.get_dose(mob)
        if dose ~= nil and dose.burden_sv > 0 then
            sim.radiation.heal_dose(mob, BURDEN_HEAL_SV * scale)
            sim.healing.apply({ target = mob, amounts = { tox = TOX_HEAL * scale } })
        end

        if sim.random("substance_potassium_iodide") < TASTE_CHANCE then
            sim.message.send({
                recipient = mob,
                message = sim.msg(MSG_TASTE, {}),
            })
        end
    end

    -- Halve ongoing radiation dose rates for bodies with active KI. Unused
    -- bodies exit on one field read with zero allocations.
    local function on_radiation_dose(
        ev: RadiationDosePayload
    ): { external_by_kind: { [string]: number }?, internal_by_kind: { [string]: number }? }
        local target = ev.target
        if target.kind ~= "body" then
            return {}
        end
        local until_tick = sim.field.get(target, RADIOPROTECT_UNTIL_FIELD)
        if type(until_tick) ~= "number" or sim.tick() > until_tick then
            return {}
        end
        local ext: { [string]: number } = {}
        for kind, rate in ev.external_by_kind do
            ext[kind] = rate * DOSE_SCALE
        end
        local internal: { [string]: number } = {}
        for kind, rate in ev.internal_by_kind do
            internal[kind] = rate * DOSE_SCALE
        end
        return { external_by_kind = ext, internal_by_kind = internal }
    end

    script_definition:handle("mob.life", { kind = "react", route = "metabolize" }, on_metabolize)
    sim.handle("radiation.dose", { kind = "transform" }, on_radiation_dose)
end

return content
