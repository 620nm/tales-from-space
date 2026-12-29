-- Crew role roster: one source for kit prototypes, preparation fallback,
-- spawn marker job/category filters, and the late-join crew screen
-- (`docs/LIB-CONTRACT.md`).
local crew_outfits = require("@lib/crew/outfits")

export type RoleSpec = {
    id: string,
    label: string,
    category: string,
    cap: number?,
    body: string,
    kit: { crew_outfits.OutfitRow },
}

local TOKEN_PATTERN = "^[a-z0-9_]+$"

local roles = {}

-- The human job available even without a compatible spawn marker. Set
-- this to an empty string to require authored spawns for every job.
roles.fallback = "assistant"

roles.list = {
    {
        id = "assistant",
        label = "lunatic/tfs:ui.crew.role.assistant",
        category = "general",
        body = "human",
        kit = crew_outfits.assistant,
    },
    {
        id = "captain",
        label = "lunatic/tfs:ui.crew.role.captain",
        category = "command",
        cap = 1,
        body = "human",
        kit = crew_outfits.captain,
    },
    {
        id = "engineer",
        label = "lunatic/tfs:ui.crew.role.engineer",
        category = "engineering",
        body = "human",
        kit = crew_outfits.engineer,
    },
    {
        id = "medic",
        label = "lunatic/tfs:ui.crew.role.medic",
        category = "medical",
        cap = 1,
        body = "human",
        kit = crew_outfits.medic,
    },
    {
        id = "security",
        label = "lunatic/tfs:ui.crew.role.security",
        category = "security",
        cap = 1,
        body = "human",
        kit = crew_outfits.security,
    },
    {
        id = "research_director",
        label = "lunatic/tfs:ui.crew.role.research_director",
        category = "science",
        cap = 1,
        body = "human",
        kit = crew_outfits.research_director,
    },
    {
        id = "scientist",
        label = "lunatic/tfs:ui.crew.role.scientist",
        category = "science",
        body = "human",
        kit = crew_outfits.scientist,
    },
    {
        id = "ai",
        label = "lunatic/tfs:ui.crew.role.ai",
        category = "silicon",
        cap = 1,
        body = "station_ai",
        kit = {
            { slot = "back", item = "radio_pack" },
        },
    },
} :: { RoleSpec }

roles.by_id = {} :: { [string]: RoleSpec }
roles.category_by_id = {} :: { [string]: string }
roles.job_filter_tokens = {} :: { [string]: boolean }
local job_ids: { string } = {}
local extra_categories: { string } = {}
local seen_extra: { [string]: boolean } = {}
for _, spec in roles.list do
    assert(
        type(spec.id) == "string" and spec.id:match(TOKEN_PATTERN) ~= nil,
        "invalid crew role id: " .. tostring(spec.id)
    )
    assert(roles.by_id[spec.id] == nil, "duplicate crew role id: " .. spec.id)
    assert(
        type(spec.category) == "string" and spec.category:match(TOKEN_PATTERN) ~= nil,
        "crew role missing valid category: " .. spec.id
    )
    roles.by_id[spec.id] = spec
    roles.category_by_id[spec.id] = spec.category
    roles.job_filter_tokens[spec.id] = true
    roles.job_filter_tokens[spec.category] = true
    job_ids[#job_ids + 1] = spec.id
end
for _, spec in roles.list do
    if roles.by_id[spec.category] == nil and not seen_extra[spec.category] then
        seen_extra[spec.category] = true
        extra_categories[#extra_categories + 1] = spec.category
    end
end
table.sort(job_ids)
table.sort(extra_categories)
roles.job_filter_options = {} :: { string }
for _, id in job_ids do
    roles.job_filter_options[#roles.job_filter_options + 1] = id
end
for _, category in extra_categories do
    roles.job_filter_options[#roles.job_filter_options + 1] = category
end

function roles.get(id: string): RoleSpec
    return assert(roles.by_id[id], "unknown crew role: " .. id)
end

if roles.fallback ~= "" then
    assert(roles.get(roles.fallback).body == "human", "the crew fallback must be a human job")
end

return roles
