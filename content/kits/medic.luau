local roles = require("@lib/crew/roles")
local role = roles.get("medic")

return {
    id = role.id,
    outfit = role.kit,
}
