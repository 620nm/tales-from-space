-- The classic: no access, no duties, unlimited slots, infinite schemes.
local roles = require("@lib/crew/roles")
local role = roles.get("assistant")

return {
    id = role.id,
    initial_contents = role.kit,
}
