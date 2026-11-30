-- Script seat moves on the ledger (`MindSeated` rows a script caused).
local seat_rows = {}

-- How many script seat rows there are; with `moved_only`, only those that
-- left a body (a spawn seat into a first body leaves none).
function seat_rows.script_seats(moved_only: boolean?): number
    local count = 0
    for _, row in ipairs(t.ledger_rows("MindSeated")) do
        if row.actor.kind == "script" and (not moved_only or row.left ~= nil) then
            count += 1
        end
    end
    return count
end

return seat_rows
