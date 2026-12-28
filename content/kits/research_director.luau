-- Head of science: one per shift, holding department and director access.
local roles = require("@lib/crew/roles")
local role = roles.get("research_director")

return {
    id = role.id,
    initial_contents = role.kit,
}
