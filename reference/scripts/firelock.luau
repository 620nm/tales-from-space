-- A side that reports danger closes this leaf. An unknown configured side
-- holds the current alarm seal until that side can report again. Only when
-- every configured side reports clear does the leaf release its alarm seal.
--
-- `networks` is an ordered list of { id, name, status, alarms, parent?, mem? }
-- rows. `id` is `side_a` or `side_b`; `parent` is its network MAC. `status` is
-- `danger`, `clear`, `unknown` or `unconfigured`; alarm keys are ids and
-- values are their latest `open`, `close`, `abstain` or `unknown` report.
-- A custom program receives the fitted card's private `mem` on each side
-- and the machine's own store as global `mem`. The stock program needs neither.
-- Return `open`, `close` or `hold`; nil means no actuation.

local configured = false
local unknown = false
for _, network in networks do
    if network.status == "danger" then
        return "close"
    elseif network.status == "unknown" then
        configured = true
        unknown = true
    elseif network.status == "clear" then
        configured = true
    elseif network.status ~= "unconfigured" then
        return "hold"
    end
end

if not configured or unknown then
    return "hold"
end
return "open"
