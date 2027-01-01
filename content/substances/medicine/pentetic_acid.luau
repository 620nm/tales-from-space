-- Pentetic acid (DTPA): clinical radioisotope chelator that removes internal
-- radioactive isotopes from circulation into an open waste vessel or onto the
-- deck while conserving every mole and its live radioactivity.
--
-- interactions we use:
--   NH3(l) + Cl2(l) + C + NaCl -> 2 pentetic_acid (pentetic_acid)
-- interactions we know exist but don't need:
--   DTPA + metal chelates as distinct substance ids: excreted radioisotopes
--     leave as their real element/species so decay chains and external dose
--     rates remain physically conserved wherever the waste lands
--
-- Physical constants: molar mass 393.35 g/mol (IUPAC for DTPA, C14H23N3O10),
-- shelf flat `cv = 100.0` J/(mol*K) and `unmodeled = "liquid"` clinical
-- chelation solution (D2, docs/CHEMISTRY.md), density 1.35 g/mL (concentrated
-- aqueous DTPA solution; crystalline solid is 1.56 g/mL). `metabolism_rate =
-- 0.0025` matches the c2/medicine cadence (`content/substances/multiver.luau`).
-- tg: /datum/reagent/medicine/pen_acid (medicine_reagents.dm:529-546).
local content = {
    id = "pentetic_acid",
    name = "pentetic acid",
    molar_mass = 393.35,
    cv = 100.0,
    phase = { unmodeled = "liquid" },
    density = { liquid = 1.35 },
    metabolism_rate = 0.0025,
    -- Pale mint-white through glass (tg: medicine_reagents.dm:532).
    color = "#E6FFF0",
    -- Dosed clinical chelator: mild health scale, non-flammable, stable.
    hazard = { health = 1, fire = 0, instability = 0 },
}

if sim ~= nil then
    local MSG_CHELATING = "lunatic/tfs:substances.pentetic_acid.chelating"

    -- Sorted roster of internal radioactive substances chelated out of
    -- circulation (`docs/RADIATION.md`).
    local RADIOACTIVE_SUBSTANCES: { string } = {
        "polonium",
        "radium",
        "radon",
        "tritiated_water",
        "tritium",
        "uf6",
        "uranium",
    }
    table.freeze(RADIOACTIVE_SUBSTANCES)

    local ALL_PHASES: { "solid" | "liquid" | "gas" | "suspended" } = {
        "solid",
        "liquid",
        "gas",
        "suspended",
    }
    table.freeze(ALL_PHASES)

    -- Up to 0.005 mol of each radioisotope chelated per full 2 s metabolism
    -- pass (2:1 molar clearance capacity), plus light toxin purging.
    local CHELATE_MOL_PER_PASS = 0.005
    local TOX_HEAL = 1.5
    local MOLES_EPSILON = 1e-12
    local MIN_HEADSPACE_L = 1e-6
    local MSG_CHANCE = 0.2
    -- Leave fuel for all isotope transfers before committing to a destination.
    local TRANSFER_RESERVE = 0.1

    sim.define("message", MSG_CHELATING, { placeholders = {} })

    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    local function is_open_waste_vessel(item: Handle): boolean
        local read = sim.matter_read(item)
        if read == nil then
            return false
        end
        return not read.sealed and read.headspace_l > MIN_HEADSPACE_L
    end

    -- Prefer an open vessel held in either hand, then the nearest in-reach
    -- open vessel on the deck. An incomplete search must not trigger a spill.
    local function find_waste_vessel(mob: Handle, tile: TileAddress): (Handle?, boolean)
        local held = sim.inventory(mob, { nested = false })
        for index = 1, #held do
            local row = held[index]
            if row.location.kind == "hand" and row.item.kind == "item" and is_open_waste_vessel(row.item) then
                return row.item, true
            end
        end
        local nearby = sim.query.things({
            center = tile,
            shape = { circle = { radius = 1 } },
            filter = { kind = "item", placement = "placed" },
            order = "distance",
        })
        if nearby.cut_short or nearby.next_cursor ~= nil then
            return nil, false
        end
        for _, candidate in nearby.rows do
            if sim.headroom() < TRANSFER_RESERVE then
                return nil, false
            end
            if is_open_waste_vessel(candidate) and sim.entity.in_reach(mob, candidate, nil) then
                return candidate, true
            end
        end
        return nil, true
    end

    local function transfer_isotope(
        mob: Handle,
        tile: TileAddress,
        waste_vessel: Handle?,
        substance: string,
        amount: number | "all"
    ): boolean
        if waste_vessel ~= nil then
            local refused = sim.matter.transfer({
                from = mob,
                to = waste_vessel,
                amount = amount,
                substance = substance,
                phases = ALL_PHASES,
                overflow = "spill",
                reason = "chelate",
            })
            if refused == nil then
                return true
            end
        end
        return sim.matter.transfer({
            from = mob,
            to = tile.matter,
            amount = amount,
            substance = substance,
            phases = ALL_PHASES,
            reason = "chelate",
        }) == nil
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

        sim.healing.apply({ target = mob, amounts = { tox = TOX_HEAL * scale } })

        local tile = mob.tile
        if tile == nil then
            return
        end
        local circ = sim.matter_read(mob)
        if circ == nil then
            return
        end

        local budget = CHELATE_MOL_PER_PASS * scale
        local waste_vessel: Handle? = nil
        local checked_vessel = false
        local chelated_any = false

        for _, sub_id in RADIOACTIVE_SUBSTANCES do
            local phases = circ.contents[sub_id]
            if phases ~= nil then
                local have = (phases.solid or 0)
                    + (phases.liquid or 0)
                    + (phases.gas or 0)
                    + (phases.suspended or 0)
                if have > MOLES_EPSILON then
                    if not checked_vessel then
                        waste_vessel, checked_vessel = find_waste_vessel(mob, tile)
                        if not checked_vessel or sim.headroom() < TRANSFER_RESERVE then
                            return
                        end
                    end
                    local transfer_amount: number | "all" = if have <= budget
                        then "all"
                        else budget
                    if transfer_isotope(mob, tile, waste_vessel, sub_id, transfer_amount) then
                        chelated_any = true
                    end
                end
            end
        end

        if chelated_any and sim.random("substance_pentetic_acid") < MSG_CHANCE then
            sim.message.send({
                recipient = mob,
                message = sim.msg(MSG_CHELATING, {}),
            })
        end
    end

    script_definition:handle("mob.life", { kind = "react", route = "metabolize" }, on_metabolize)
end

return content
