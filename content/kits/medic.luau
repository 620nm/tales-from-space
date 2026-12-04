local roles = require("@lib/crew/roles")
local role = roles.get("medic")

return {
    id = role.id,
    initial_contents = role.kit,
}
