-- Saline-glucose solution: the medicine anybody can make. Water, salt
-- and sugar (reactions/salglu.luau), which is three dispenser buttons
-- and the only healing chem on this bench whose legs are all on the
-- shelf.
--
-- WHERE THE NUMBERS COME FROM. The bridge is spelled out in
-- substances/multiver.luau. Salglu metabolizes at `0.5 x
-- REAGENTS_METABOLISM` (medicine_reagents.dm:310) like a c2, so its
-- `metabolization_ratio` is 0.5.
--
-- tg's line is
--   if(SPT_PROB(18, spt))
--     adjust_brute_loss(-0.5 x ratio)
--     adjust_fire_loss(-0.5 x ratio)
-- (medicine_reagents.dm:333-338). Note what is NOT on those two lines:
-- `seconds_per_tick`. The heal is a quarter point of each per tick,
-- and it only lands on the roll -- which tg's own description puts at
-- "a 33% chance per metabolism cycle" (medicine_reagents.dm:308), and
-- which is what `SPT_PROB(18, 2)` works out to. Both halves ship: a
-- weak heal, on a die.
--
-- Permanent blood restoration (`medicine_reagents.dm:310,316,341-348`)
-- restores 0.125 u/s (0.25 u = 0.00625 mol per 2 s pass, scaled by
-- `ev.amount`: extra_regen 0.25 * metabolization_ratio 0.5 * spt 2) up to
-- `fluid_normal` through `sim.matter.deposit`. The temporary virtual
-- saline-glucose dilution substitute is not modeled here.
--
-- Fiction-grade product -- it is a SOLUTION rather than a molecule, so
-- there is nothing real to measure. The mass and the heat capacity are
-- the shelf's convention (D2, docs/CHEMISTRY.md) and the density is a
-- plausible round figure for a sugar solution, which geometry reads
-- when it caps the reaction by the free shell volume (D16).
-- tg: /datum/reagent/medicine/salglu_solution (medicine_reagents.dm:306).
local content = {
    id = "salglu",
    name = "saline-glucose solution",
    molar_mass = 180.0,
    cv = 100.0,
    phase = { unmodeled = "liquid" },
    density = { liquid = 1.1 },
    -- tg's 0.5 x REAGENTS_METABOLISM through this engine's own 0.005
    -- mol a tick: 0.0025.
    metabolism_rate = 0.0025,
    -- What it looks like through glass (tg: medicine_reagents.dm:309).
    color = "#DCDCDC",
    -- What a placard says about this substance alone
    -- (docs/chemistry/substances.md, `hazard`).
    -- Saline and sugar: it is what a drip bag holds.
    hazard = { health = 0, fire = 0, instability = 0 },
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
        local snap = sim.body.read(mob)
        if snap ~= nil and snap.fluid ~= nil and snap.fluid_normal ~= nil and snap.fluid < snap.fluid_normal then
            local gain = 0.00625 * scale
            local room = snap.fluid_normal - snap.fluid
            if gain > room then
                gain = room
            end
            sim.matter.deposit({
                owner = mob,
                substance = "blood",
                moles = gain,
                temp_k = 310.15,
            })
        end
        -- tg's SPT_PROB(18, 2), which its own description rounds to a
        -- third of the ticks.
        if sim.random("substance_salglu") < (1 / 3) then
            sim.healing.apply({
                target = mob,
                amounts = { brute = 0.25 * scale, burn = 0.25 * scale },
            })
        end
    end
    script_definition:handle("mob.life", { kind = "react", route = "metabolize" }, on_metabolize)
end

return content
