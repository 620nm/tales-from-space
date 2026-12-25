-- Ungranted probe NPC: declares no capability grants, so through-wall
-- sight and locked-door overrides are denied and ledgered.
return {
    id = "security_probe",
    body = "android",
    name = "security probe",
    sprite = "android",
    program = "grant_probe",
    unmanned = "grant_probe",
    possessable = true,
}
