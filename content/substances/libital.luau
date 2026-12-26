-- The brute-healing workhorse (tg's libital, in spirit — tg's unit
-- economy doesn't map to moles, so the numbers are lunatic-calibrated:
-- one 0.15 mol beaker heals ~75 brute over ~100 s).
local content = {
    id = "libital",
    name = "libital",
    molar_mass = 180.0,
    cv = 90.0,
    phase = { unmodeled = "liquid" },
    -- No `density`, which is the shelf's 1.0 g/mL convention (D2,
    -- docs/CHEMISTRY.md) rather than an oversight: 180 g/mol at one
    -- gram a milliliter is 180 mL to the mole, which is where a real
    -- organic of this weight sits. It is load-bearing rather than
    -- decorative now that a recipe MAKES this -- geometry caps a
    -- reaction by the free shell volume (D16, docs/MATTER.md 5) and
    -- three of these come out of every extent, so a fifty-milliliter
    -- bottle makes about a tenth of one.
    metabolism_rate = 0.003,
    -- What it looks like through glass (tg: cat2_medicine_reagents.dm:105).
    color = "#ECEC8D",
    -- What a placard says about this substance alone
    -- (docs/chemistry/substances.md, `hazard`).
    -- A dosed medicine: harmful in quantity, inert otherwise.
    hazard = { health = 1, fire = 0, instability = 0 },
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
        sim.healing.apply({ target = mob, amounts = { brute = 1.5 * scale } })
        -- tg cat2 liver wear (`cat2_medicine_reagents.dm:102-120`).
        sim.component.wear({ host = mob, selector = "liver", amount = 0.3 * scale })
        if sim.random("substance_libital") < 0.1 then
            sim.message.send({
                recipient = mob,
                message = sim.msg("lunatic/tfs:substances.libital.your_bruises_ache_less", {}),
            })
        end
    end
    script_definition:handle("mob.life", { kind = "react", route = "metabolize" }, on_metabolize)
end

return content
