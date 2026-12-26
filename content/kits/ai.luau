-- The station AI has a body plan but receives no humanoid starting kit.
local roles = require("@lib/crew/roles")
local role = roles.get("ai")

return {
    id = role.id,
    body = role.body,
    initial_contents = role.kit,
}
