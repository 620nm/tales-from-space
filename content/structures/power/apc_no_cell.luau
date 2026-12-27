-- The mains-only area power control: an APC with no backup cell or parts.
-- It shares the lock, lines, gates and panel with the cell-backed form.
local area_power = require("@lib/power/area_power")

return area_power.apc("apc_no_cell", "passthrough")
