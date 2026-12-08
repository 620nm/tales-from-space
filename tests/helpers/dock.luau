-- The record of a vessel put into a machine's dock (content/lib/dock.luau):
-- one `entity_transferred` row under the reason `docked`.
local dock = {}

-- The dock rows whose name contains `name`, oldest first.
function dock.rows(name: string): { SpecLedgerRow }
    local found: { SpecLedgerRow } = {}
    for _, row in ipairs(t.ledger_rows("entity_transferred")) do
        local named = row.name
        if row.reason == "docked" and type(named) == "string" and string.find(named, name, 1, true) ~= nil then
            table.insert(found, row)
        end
    end
    return found
end

-- The undock rows whose name contains `name`, oldest first.
function dock.undocked_rows(name: string): { SpecLedgerRow }
    local found: { SpecLedgerRow } = {}
    for _, row in ipairs(t.ledger_rows("entity_transferred")) do
        local named = row.name
        if row.reason == "undocked" and type(named) == "string" and string.find(named, name, 1, true) ~= nil then
            table.insert(found, row)
        end
    end
    return found
end

return dock
