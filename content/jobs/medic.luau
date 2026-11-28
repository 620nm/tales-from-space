local roles = require("@lib/crew/roles")
local role = roles.get("medic")

return {
    id = role.id,
    name = "Medical Doctor",
    slots = role.cap,
    outfit = role.kit,
}
