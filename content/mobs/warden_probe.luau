-- Granted probe NPC: explicitly declares sight_through_walls and
-- free_access, never inherited by a possessing player.
return {
    id = "warden_probe",
    body = "android",
    name = "warden probe",
    sprite = "android",
    program = "grant_probe",
    unmanned = "grant_probe",
    possessable = true,
    grants = { "sight_through_walls", "free_access" },
}
