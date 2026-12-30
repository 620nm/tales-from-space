-- Both leaves of the boarding sleeve run from one self-contained motor.
-- tg code/game/machinery/doors/airlock.dm:2246-2251 (titanium) and
-- :673-693 (swing), :2581-2607 (multi-tile leaf).
return {
    id = "shuttle_hatch",
    entity_class = "passage",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.shuttle_hatch.name",
    name = "titanium shuttle hatch",
    sprite = "door_titanium",
    fixture = "Door",
    -- 25 mm titanium shuttle hatch leaf (4506 kg/m3, CRC Handbook) + steel frame (20 kg/m2).
    shielding = {
        { material = "titanium", kg_per_m2 = 113 },
        { material = "steel", kg_per_m2 = 20 },
    },
    -- The sleeve reaches aft of the leaf at the bow, whichever way the ship
    -- points. Both tiles look the same from every side.
    facings = { "north", "east", "south", "west" },
    footprint = {
        { at = { 0, 0 } },
        { at = { 0, 1 } },
    },
    occupancy = { "door" },
    states = { "idle" },
    state_occupancy = { idle = { "door" } },
    structural_response = {
        capacity = 85,
        impact = 1,
        absorb = 35,
        thresholds = {
            {
                id = "destroyed",
                remaining = 0,
                becomes = {
                    despawn = true,
                    drops = { { prototype = "titanium", quantity = 4 } },
                },
            },
        },
    },
    door_profile = {
        opening = {
            seconds = 0.6,
            movement_at = 0.5,
            air_at = 0.5,
            projectile_at = 0.5,
            opacity_at = 0.1,
            sound = "airlock_open",
        },
        closing = {
            seconds = 0.6,
            movement_at = 0.2,
            air_at = 0.2,
            projectile_at = 0.2,
            opacity_at = 0.5,
            sound = "airlock_close",
        },
        autoclose = { after_seconds = 3 },
    },
    latches = {
        { id = "bolted", holds = true, needs_power = true, needs_stillness = true },
    },
    script = "airlock",
    actions = {
        {
            id = "open",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.open",
            target = { fact = "target.door_open", value = "false" },
        },
        {
            id = "close",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:action.close",
            target = { fact = "target.door_open", value = "true" },
        },
    },
    paints = {
        {
            id = "titanium",
            closed = { "door_titanium", "door_titanium" },
            lamps = { bolted = { "door_titanium_bolt_lights", "door_titanium_bolt_lights" } },
            open = { "door_titanium_open", "door_titanium_open" },
            opening = { "door_titanium_opening", "door_titanium_opening" },
            closing = { "door_titanium_closing", "door_titanium_closing" },
        },
    },
}
