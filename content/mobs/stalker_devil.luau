-- Possessable hostile NPC steered by the prey_hunter program and prey_scent
-- heatmap. Ordinary devil body with no special grants.
return {
    id = "stalker_devil",
    body = "devil_body",
    name = "stalker devil",
    sprite = "devil",
    program = "prey_hunter",
    unmanned = "prey_hunter",
    possessable = true,
}
