-- The charge line a hand-sized power store adds to its examine text.
local cell_readout = {}

local CHARGE = "lunatic/tfs:entity.power_cell.examine_charge"

function cell_readout.examine_lines(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local subject = ev.subject
    local store = if subject ~= nil then sim.flow.store(subject) else nil
    if store ~= nil and store.capacity_j > 0 then
        local pct = (100 * store.charge_j / store.capacity_j + 0.5) // 1
        lines[#lines + 1] = {
            key = "power_cell_charge",
            message = sim.msg(CHARGE, {
                percent = sim.qty(pct, "percent", { precision = "integer" }),
                capacity = sim.qty(store.capacity_j, "j", { precision = "integer" }),
            }),
        }
    end
    return { lines = lines }
end

return cell_readout
