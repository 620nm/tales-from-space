-- Possessable engineering worker NPC steered by service_worker. Holds
-- station.engineering access through its pack handler and uses no grants.
return {
    id = "service_worker",
    body = "android",
    name = "service worker",
    sprite = "android",
    program = "service_worker",
    unmanned = "service_worker",
    possessable = true,
}
