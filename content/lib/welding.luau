-- What a welding step's hint says it needs: the torch LIT, since an unlit
-- welder cannot start the step (its `flame` must be burning).
local ui_label = require("@lib/ui_label")

local welding = {}

welding.LIT = ui_label.pack("lunatic/tfs:ui.requirement.lit_welder")

-- `hint` (or an empty one) captioning its implement as a lit welder.
function welding.lit(hint: { [string]: any }?): { [string]: any }
    local captioned = if hint ~= nil then table.clone(hint) else {}
    captioned.requirement = welding.LIT
    return captioned
end

return welding
