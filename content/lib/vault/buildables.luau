-- Receiver gestures shared by the vault and the machines that feed it.
local rules = require("@lib/action_rules")
local stock = require("@lib/vault/stock")

local buildables = {}

type Machine = "lockbox" | "conveyor" | "lathe" | "recycler"

function buildables.actions(machine: Machine): { rules.Action }
    local rows: { rules.Action } = {
        {
            id = "open",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.view_interface",
            target = true,
            held = rules.fact("held.present", false),
        },
    }
    if machine ~= "conveyor" then
        rows[#rows + 1] = {
            id = "empty_materials",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.empty_materials",
            target = true,
            held = rules.fact("held.proto", "wrench"),
            uses_held = true,
        }
    end
    if machine == "lockbox" or machine == "conveyor" then
        return rows
    end

    local inputs: { rules.Selector } = {}
    for _, id in stock.MATERIALS do
        inputs[#inputs + 1] = rules.fact("held.proto", id)
    end
    if machine == "recycler" then
        inputs[#inputs + 1] = rules.fact("held.proto", "shard")
        inputs[#inputs + 1] = rules.fact("held.proto", "machine_remains")
    end
    rows[#rows + 1] = {
        id = "load_material",
        gesture = "primary",
        route = "receiver",
        label = if machine == "recycler"
            then "lunatic/tfs:ui.affordance.recycle_material"
            else "lunatic/tfs:ui.affordance.load_material",
        target = true,
        held = { any = inputs },
        uses_held = true,
    }
    return rows
end

return buildables
