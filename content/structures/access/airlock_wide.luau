-- THE TWO-TILE AIRLOCK. One leaf, two tiles, one doorway, either way
-- the wall runs.
--
-- tg's /obj/machinery/door/airlock/multi_tile
-- (code/game/machinery/doors/airlock.dm:2581-2607): one door object hung
-- off a single tile with an invisible filler standing on the tile beside
-- it -- east of a leaf facing north or south, north of one facing east
-- or west (`set_filler` and `n(dir)`,
-- code/game/machinery/doors/door.dm:198-208) -- so both tiles block,
-- both tiles seal, and one swing moves them together.
--
-- Here that is a `footprint` and a `facings` list. The footprint is the
-- SOUTH shape: the anchor a map names, and the second cell one step
-- east. Placed `dir = "east"` the engine turns it a quarter at a time
-- and the second cell lands one step NORTH instead, which is exactly
-- where tg's filler goes for that facing (docs/content-schema/facings.md,
-- docs/FOOTPRINTS.md). One entry, two doorways.
--
-- THE PICTURES ARE NOT ONE DRAWING TURNED, which is why they are said
-- per facing. tg authors the leaf in a 64x64 cell and draws each
-- direction separately -- the south-facing door across the bottom
-- 64x32, the east-facing one down the left 32x64 -- so a turn moves the
-- cells and the file says what each cell wears once it gets there.
--
-- WHY IT IS NOT A VARIANT of `airlock`: a footprint is a fact about the
-- entry, not about a placement. `airlock` stands in one doorway and this
-- stands in two, and nothing a map could write turns one into the other.
--
-- GLAZED BY CONSTRUCTION. tg ships no solid multi-tile leaf: the sheet
-- has no `fill_` family at all, only the frame and the glass overlay
-- that fills it (multi_tile/public/glass.dmi beside its overlays.dmi),
-- and the object sets `glass = TRUE`, `opacity = FALSE` at :2586-2587.
-- So the livery below declares its glazed pictures and no solid ones,
-- which is the schema's way of saying this door has a window in it and
-- there was never a version that did not. It never blocks sight, shut or
-- open or halfway through either swing, from EITHER of its tiles, in
-- EITHER facing.
--
-- No `paints` beyond the one: a wide door is a hallway door, and tg
-- draws no department stripes on this sheet.
return {
    id = "airlock_wide",
    entity_class = "passage",
    visual_layer = "fixture",
    energy_network = "power",
    -- tg's AREA_USAGE_ENVIRON, door.dm:16 (docs/POWER.md).
    load_class = "environment",
    name_label = "lunatic/tfs:entity.airlock_wide.name",
    name = "wide airlock",
    sprite = "door_wide_w",
    fixture = "Door",
    -- 16 mm pressure glazing (2500 kg/m3) + steel door frame (~4.5 mm smeared, 7870 kg/m3) per tile.
    shielding = {
        { material = "glass", kg_per_m2 = 40 },
        { material = "steel", kg_per_m2 = 35 },
    },
    occupancy = { "door" },
    states = { "idle" },
    state_occupancy = { idle = { "glass" } },
    structural_response = {
        capacity = 65,
        impact = 1,
        absorb = 25,
        thresholds = {
            {
                id = "destroyed",
                remaining = 0,
                becomes = {
                    despawn = true,
                    drops = { { prototype = "metal", quantity = 4 } },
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
    facings = { "south", "west", "north", "east" },
    -- The south shape: the anchor, then the tile east of it. That order
    -- is the order every per-cell row below is written in, and it
    -- survives a turn -- so the second name is the second cell wherever
    -- the turn puts it.
    footprint = {
        { at = { 0, 0 } },
        { at = { 1, 0 }, sprite = "door_wide_e" },
    },
    paints = {
        {
            id = "interior",
            closed_occupancy = { "glass" },
            lamps = {
                bolted = {
                    south = { "door_wide_bolt_lights_w", "door_wide_bolt_lights_e" },
                    north = { "door_wide_bolt_lights_e", "door_wide_bolt_lights_w" },
                    east = { "door_wide_bolt_lights_s", "door_wide_bolt_lights_n" },
                    west = { "door_wide_bolt_lights_n", "door_wide_bolt_lights_s" },
                },
            },
            closed = {
                south = { "door_wide_w", "door_wide_e" },
                north = { "door_wide_e", "door_wide_w" },
                east = { "door_wide_s", "door_wide_n" },
                west = { "door_wide_n", "door_wide_s" },
            },
            open = {
                south = { "door_wide_open_w", "door_wide_open_e" },
                north = { "door_wide_open_e", "door_wide_open_w" },
                east = { "door_wide_open_s", "door_wide_open_n" },
                west = { "door_wide_open_n", "door_wide_open_s" },
            },
            opening = {
                south = { "door_wide_opening_w", "door_wide_opening_e" },
                north = { "door_wide_opening_e", "door_wide_opening_w" },
                east = { "door_wide_opening_s", "door_wide_opening_n" },
                west = { "door_wide_opening_n", "door_wide_opening_s" },
            },
            closing = {
                south = { "door_wide_closing_w", "door_wide_closing_e" },
                north = { "door_wide_closing_e", "door_wide_closing_w" },
                east = { "door_wide_closing_s", "door_wide_closing_n" },
                west = { "door_wide_closing_n", "door_wide_closing_s" },
            },
        },
    },
    examine = {
        flavor = "A doorway two men wide, glazed the whole way across. "
            .. "Both leaves run off the one motor.",
    },
}
