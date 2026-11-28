-- The captain: one per shift, and every door on the station knows it.
local roles = require("@lib/crew/roles")
local role = roles.get("captain")

return {
    id = role.id,
    name = "Captain",
    slots = role.cap,
    outfit = role.kit,
}
