-- The guest-program ledger rows of one program slot. Lights, alarms and power
-- boxes run stock programs of their own, so a spec about one machine's program
-- counts its slot's rows and never the round's.
local slot_rows = {}

function slot_rows.of(kind: string, slot: string): { SpecLedgerRow }
    local rows: { SpecLedgerRow } = {}
    for _, row in t.ledger_rows(kind) do
        if row.slot == slot then
            rows[#rows + 1] = row
        end
    end
    return rows
end

return slot_rows
