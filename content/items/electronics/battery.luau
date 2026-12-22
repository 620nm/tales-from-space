local cell_readout = require("@lib/cell_readout")
local physical_profiles = require("@lib/physical_profiles")

-- The big rechargeable store an area power box runs its room off: tg's
-- megacell (code/modules/power/battery.dm:1-19), 1 MJ
-- (STANDARD_BATTERY_CHARGE, code/__DEFINES/power.dm:32). It takes charge at
-- 1% of itself a second, the rate tg's box puts into its cell
-- (CHARGELEVEL, apc_main.dm:9, :708).
--
-- It fits the same socket a power cell does and is the top of that ladder
-- (items/electronics/power_cell.luau), so a box may run off either. It is
-- too big for a power cell's bay, which takes the `power_cell` tag alone.
local content = {
    id = "battery",
    entity_class = "carried",
    visual_layer = "item",
    category = "machine components",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.battery.name",
    name = "battery",
    sprite = "battery",
    inhand_sprite = { "held_power_cell_l", "held_power_cell_r" },
    hint_tags = { "battery" },
    store = { capacity_j = 1000000, charge_w = 10000 },
    component = { kind = "power_cell", tier = 6, efficiency = 1.0 },
    examine = {
        flavor = "A stack of electrochemical cells wired together in one case.",
    },
}

if sim ~= nil then
    local definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    definition:handle("examine.lines", { kind = "transform" }, cell_readout.examine_lines)
end

return content
