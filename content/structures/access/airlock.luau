-- Whole-tile airlocks share one prototype.
--
-- tg has a subtype per department and per glazing:
-- /obj/machinery/door/airlock/engineering beside /glass beside
-- /glass/engineering, each one a copy of the same object with a
-- different sheet name and a different `req_access` (airlock.dm). That
-- ladder collapses into `paints`, placement `access` and glazed variants.
-- A door is one noun; livery and access belong to the leaf, while a glazed
-- variant carries both the window art default and its occupancy:
--
--   (10, 3, "airlock.engineering_glass")
--
-- Four appearances per livery, not two: the two rests and the two
-- swings between them (tg's AIRLOCK_FRAME_OPENING/CLOSING appended by
-- `update_icon_state`, airlock.dm:556). A door that only knew "shut"
-- and "open" would teleport through half of every cycle.
--
-- NOT dense, and that is not a mistake. Whether a leaf fills its
-- doorway is what `open` says, and the engine reads that directly
-- (sim/movement.rs) -- standing occupancy would say "always", and
-- an open door you cannot walk through is not a door.
--
-- No `transitions`: taking an airlock apart is a job nobody has
-- authored yet. tg pries one with a crowbar when it is unpowered and
-- cuts the frame out with a welder; both are construction steps waiting
-- on a door-assembly entry, and until then the leaf is furniture the
-- station came with.
local ordinary_use = { ["not"] = { fact = "held.proto", value = "doorjack" } }

return {
    id = "airlock",
    entity_class = "passage",
    visual_layer = "fixture",
    energy_network = "power",
    -- tg's AREA_USAGE_ENVIRON, door.dm:16 (docs/POWER.md).
    load_class = "environment",
    name_label = "lunatic/tfs:entity.airlock.name",
    name = "airlock",
    sprite = "door",
    fixture = "Door",
    -- 12 mm powered sliding steel bulkhead door (7870 kg/m3, CRC Handbook);
    -- scaled natively by `1 - open_fraction`.
    shielding = { { material = "steel", kg_per_m2 = 95 } },
    occupancy = { "door" },
    states = { "idle" },
    state_occupancy = { idle = { "door" } },
    structural_response = {
        capacity = 55,
        impact = 1,
        absorb = 25,
        thresholds = {
            {
                id = "destroyed",
                remaining = 0,
                becomes = {
                    despawn = true,
                    drops = { { prototype = "metal", quantity = 2 } },
                },
            },
        },
    },
    -- The swing: tg's airlock, 0.6 s either way, clearing sight at 0.1 s
    -- and passage at 0.5 s opening, sealing passage at 0.2 s and sight at
    -- 0.5 s closing (`animation_segment_delay`,
    -- code/game/machinery/doors/airlock.dm:676-692). It then stands open
    -- 3 s before closing itself: this station's own wait (tg's airlock
    -- waits 8 s at normal speed, airlock.dm:1340).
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
        open_visual_layer = "fixture",
        closed_visual_layer = "closed_door",
    },
    -- tg's two door latches (the engine's docs/construction/doors.md §Latches): bolts
    -- hold the leaf where it is and need power and a still leaf to
    -- throw (airlock.dm:1333,1410); the emergency latch waives every
    -- access check's default answer and leaves a cycle partner alone
    -- (door.dm:50,328, airlock.dm:1351), switchable dead or moving.
    latches = {
        { id = "bolted", holds = true, needs_power = true, needs_stillness = true },
        { id = "emergency", waives_access = true, waives_cycle_link = true },
    },
    script = "airlock",
    actions = {
        {
            id = "open",
            gesture = "primary",
            route = "receiver",
            held = ordinary_use,
            label = "lunatic/tfs:action.open",
            target = {
                all = {
                    { fact = "target.door_open", value = "false" },
                    {
                        any = {
                            { fact = "target.door_powered", value = "true" },
                            { fact = "held.present", value = "false" },
                        },
                    },
                },
            },
        },
        {
            id = "close",
            gesture = "primary",
            route = "receiver",
            held = ordinary_use,
            label = "lunatic/tfs:action.close",
            target = {
                all = {
                    { fact = "target.door_open", value = "true" },
                    { fact = "target.door_powered", value = "true" },
                },
            },
        },
    },
    link = { device_link_interface = true, role = "endpoint", class = "atmos" },
    category = "power",
    paints = {
        -- The station's own, and the default: a placement that names no
        -- livery gets this one. tg's /obj/machinery/door/airlock
        -- (station/public.dmi).
        {
            id = "public",
            closed = "door",
            lamps = { bolted = "door_bolt_lights" },
            open = "door_open",
            opening = "door_opening",
            closing = "door_closing",
        },
        {
            id = "public_glass",
            closed_occupancy = { "glass" },
            closed = "door_glass",
            lamps = { bolted = "door_bolt_lights" },
            open = "door_glass_open",
            opening = "door_glass_opening",
            closing = "door_glass_closing",
        },
        -- Engineering's stripes (station/engineering.dmi). The paint is
        -- a LIVERY and nothing else: what stops somebody walking
        -- through is `access`, said separately, because a striped door
        -- nobody locked is a thing a station has.
        {
            id = "engineering",
            closed = "door_eng",
            lamps = { bolted = "door_bolt_lights" },
            open = "door_eng_open",
            opening = "door_eng_opening",
            closing = "door_eng_closing",
        },
        {
            id = "engineering_glass",
            closed_occupancy = { "glass" },
            closed = "door_eng_glass",
            lamps = { bolted = "door_bolt_lights" },
            open = "door_eng_glass_open",
            opening = "door_eng_glass_opening",
            closing = "door_eng_glass_closing",
        },
        -- tg's titanium shuttle airlock
        -- (`code/game/machinery/doors/airlock.dm:2246-2251`), with
        -- the shuttle sheet's matching bolt-light overlay.
        {
            id = "titanium",
            closed = "door_titanium",
            lamps = { bolted = "door_titanium_bolt_lights" },
            open = "door_titanium_open",
            opening = "door_titanium_opening",
            closing = "door_titanium_closing",
        },
        -- The interior leaf, for a doorway inside the hull rather than
        -- one onto a maintenance shaft: two tall panes over the height
        -- of the door instead of the station livery's letterbox slot.
        -- tg's /obj/machinery/door/airlock/public
        -- (code/game/machinery/doors/airlock.dm:2274-2283).
        {
            id = "interior",
            closed = "door_int",
            lamps = { bolted = "door_int_bolt_lights" },
            open = "door_int_open",
            opening = "door_int_opening",
            closing = "door_int_closing",
        },
        {
            id = "interior_glass",
            closed_occupancy = { "glass" },
            closed = "door_int_glass",
            lamps = { bolted = "door_int_bolt_lights" },
            open = "door_int_glass_open",
            opening = "door_int_glass_opening",
            closing = "door_int_glass_closing",
        },
    },
    examine = {
        flavor = "A powered leaf on a track. It opens for anyone it "
            .. "recognizes and shuts itself behind them.",
    },
    -- The doors a mapper reaches for often enough to name. Each defaults
    -- placement properties; glazed liveries carry `closed_occupancy = { "glass" }`
    -- directly on their `paints` entry.
    variants = {
        engineering = {
            name_label = "lunatic/tfs:entity.airlock.engineering.name",
            name = "engineering airlock",
            props = { paint = "engineering", access = "station.engineering" },
        },
        engineering_glass = {
            name_label = "lunatic/tfs:entity.airlock.engineering_glass.name",
            name = "engineering airlock",
            props = { paint = "engineering_glass", access = "station.engineering" },
        },
        titanium = {
            name_label = "lunatic/tfs:entity.airlock.titanium.name",
            name = "Supply Shuttle Airlock",
            props = { paint = "titanium", access = "station.supply" },
        },
        glass = {
            name_label = "lunatic/tfs:entity.airlock.interior_glass.name",
            name = "glass airlock",
            props = { paint = "public_glass" },
        },
        -- The windowed interior door, which is the one a hallway wants:
        -- the interior livery with the panes glazed, so a corridor can
        -- be shut off without being blinded. Unlocked, because a door
        -- across a public hallway is not a door anybody was meant to be
        -- stopped by.
        interior_glass = {
            name_label = "lunatic/tfs:entity.airlock.interior_glass.name",
            name = "glass airlock",
            props = { paint = "interior_glass" },
        },
    },
}
