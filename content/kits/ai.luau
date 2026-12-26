-- The fixed station AI receives its role kit without a humanoid loadout.
local roles = require("@lib/crew/roles")
local role = roles.get("ai")

return {
    id = role.id,
    body = role.body,
    initial_contents = role.kit,
}
