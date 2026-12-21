local physical_profiles = require("@lib/physical_profiles")

-- Small rechargeable power cells: base plus four upgrade tiers.
-- Capacities and charge rates come verbatim from tgstation
-- (`code/__DEFINES/power.dm`: STANDARD_CELL_CHARGE = 10 kJ,
-- STANDARD_CELL_RATE = 10 kW; `code/modules/power/cell.dm`:
-- base cell, high, super, hyper, bluespace). Internal tier names use
-- `tier_1`..`tier_5` (`power_cell` is tier 1).
local content = {
    id = "power_cell",
    entity_class = "carried",
    visual_layer = "item",
    category = "machine components",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.power_cell.name",
    name = "power cell",
    sprite = "power_cell_tier_1",
    inhand_sprite = { "held_power_cell_l", "held_power_cell_r" },
    hint_tags = { "power_cell" },
    store = {
        capacity_j = 10000,
        charge_w = 500,
    },
    examine = {
        flavor = "A rechargeable electrochemical power cell.",
    },
    variants = {
        tier_2 = {
            name_label = "lunatic/tfs:entity.power_cell.tier_2.name",
            name = "high-capacity power cell",
            sprite = "power_cell_tier_2",
            store = {
                capacity_j = 100000,
                charge_w = 7500,
            },
        },
        tier_3 = {
            name_label = "lunatic/tfs:entity.power_cell.tier_3.name",
            name = "super-capacity power cell",
            sprite = "power_cell_tier_3",
            store = {
                capacity_j = 200000,
                charge_w = 10000,
            },
        },
        tier_4 = {
            name_label = "lunatic/tfs:entity.power_cell.tier_4.name",
            name = "hyper-capacity power cell",
            sprite = "power_cell_tier_4",
            store = {
                capacity_j = 300000,
                charge_w = 15000,
            },
        },
        tier_5 = {
            name_label = "lunatic/tfs:entity.power_cell.tier_5.name",
            name = "bluespace power cell",
            sprite = "power_cell_tier_5",
            store = {
                capacity_j = 400000,
                charge_w = 20000,
            },
        },
    },
}

if sim ~= nil then
    sim.define("message", "lunatic/tfs:entity.power_cell.examine_charge", {
        placeholders = { "percent", "capacity" },
    })

    local definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    local function examine_lines(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
        local lines: { ExamineLineRow } = {}
        for _, line in ev.lines do
            lines[#lines + 1] = line
        end
        local subject = ev.subject
        if subject == nil then
            return { lines = lines }
        end
        local store = sim.flow.store(subject)
        if store ~= nil and store.capacity_j > 0 then
            local pct = (100 * store.charge_j / store.capacity_j + 0.5) // 1
            lines[#lines + 1] = {
                key = "power_cell_charge",
                message = sim.msg("lunatic/tfs:entity.power_cell.examine_charge", {
                    percent = sim.qty(pct, "percent", { precision = "integer" }),
                    capacity = sim.qty(store.capacity_j, "j", { precision = "integer" }),
                }),
            }
        end
        return { lines = lines }
    end

    definition:handle("examine.lines", { kind = "transform" }, examine_lines)
end

return content
