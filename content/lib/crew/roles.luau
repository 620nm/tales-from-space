-- Crew role roster: one source for kit prototypes, preparation fallback,
-- and the late-join crew screen (`docs/LIB-CONTRACT.md`).
local crew_outfits = require("@lib/crew/outfits")

export type RoleSpec = {
    id: string,
    label: string,
    cap: number?,
    kit: { crew_outfits.OutfitRow },
}

local roles = {}

roles.fallback = "assistant"

roles.list = {
    {
        id = "assistant",
        label = "lunatic/tfs:ui.crew.role.assistant",
        kit = crew_outfits.assistant,
    },
    {
        id = "captain",
        label = "lunatic/tfs:ui.crew.role.captain",
        cap = 1,
        kit = crew_outfits.captain,
    },
    {
        id = "engineer",
        label = "lunatic/tfs:ui.crew.role.engineer",
        kit = crew_outfits.engineer,
    },
    {
        id = "medic",
        label = "lunatic/tfs:ui.crew.role.medic",
        cap = 1,
        kit = crew_outfits.medic,
    },
    {
        id = "security",
        label = "lunatic/tfs:ui.crew.role.security",
        cap = 1,
        kit = crew_outfits.security,
    },
} :: { RoleSpec }

roles.by_id = {} :: { [string]: RoleSpec }
for _, spec in ipairs(roles.list) do
    roles.by_id[spec.id] = spec
end

function roles.get(id: string): RoleSpec
    return assert(roles.by_id[id], "unknown crew role: " .. id)
end

return roles
