local roles = require("@lib/crew/roles")
local role = roles.get("scientist")

return {
    id = role.id,
    initial_contents = role.kit,
}
