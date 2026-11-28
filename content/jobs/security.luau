-- Robust. The stun baton arrives with the combat gate; until then, a
-- security officer is a toolbox with a warrant.
local roles = require("@lib/crew/roles")
local role = roles.get("security")

return {
    id = role.id,
    name = "Security Officer",
    slots = role.cap,
    outfit = role.kit,
}
