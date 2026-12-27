-- The cell-backed, networkless area power control. `apc_no_cell` uses the
-- same APC declaration with a pass-through store and no fitted parts.
local area_power = require("@lib/power/area_power")

return area_power.apc("apc", "cell")
