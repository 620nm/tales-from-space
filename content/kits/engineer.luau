-- Keep the power on, patch the hull (the essence's own example).
local roles = require("@lib/crew/roles")
local role = roles.get("engineer")

return {
    id = role.id,
    initial_contents = role.kit,
}
