local anchorable = require("@lib/anchorable")
local welding = require("@lib/welding")

local wrench_anchor, wrench_unanchor = anchorable.pair({
    sound = "smash",
    secs = 4.0,
    anchor = {
        start = "You start securing the girder.",
        done = "The girder is bolted to the deck.",
    },
    unanchor = {
        start = "You start unsecuring the girder.",
        done = "The girder shifts loose of its bolts.",
    },
})

-- The first stage of every wall (tg's girders.dm). Two sheets stand one
-- up; two more plate it into hull; a torch cuts it back down to exactly
-- what it cost. Both numbers below are the only copy of themselves --
-- the radial reads cost and time from here, so the menu can no longer
-- disagree with the validator.
--
-- A girder comes out of the box bolted down: tg's stack recipe is
-- literally "wall girders (anchored)" and spawns an anchored girder, so
-- the wrench is not a step in raising one -- it is how you take the
-- bolts back out. A displaced girder is a girder you can shove around
-- the deck, and it will not take a wall until it is bolted down again
-- (tg's wall recipes all demand GIRDER_NORMAL).
return {
    id = "girder",
    entity_class = "installed",
    -- Large and loose, so it draws over items (large_object in content/compositions.luau).
    visual_layer = "large_object",
    name_label = "lunatic/tfs:entity.girder.name",
    name = "girder",
    sprite = "girder",
    occupancy = { "structure" },
    structural_response = {
        capacity = 35,
        impact = 1,
        absorb = 0,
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
    -- Open structural steel I-beam frame (~2.5 mm smeared steel, 7870 kg/m3 -> 20 kg/m2);
    -- lightest structural barrier in tgstation's order (code/__DEFINES/radiation.dm:31).
    shielding = { { material = "steel", kg_per_m2 = 20 } },
    motion_response = {
        mass = 50.0,
        restitution = 0.1,
        friction = 0.8,
        half_extent = 0.45,
        public_contacts = true,
    },
    states = { "anchored", "displaced" },
    state_sprites = { displaced = "girder_displaced" },
    -- Nothing holds a displaced girder to the deck, so a walker can
    -- shove it and a decompression can drag it.
    loose = { "displaced" },
    build = {
        sound = "smash",
        on = { "component:station_base" },
        with = { metal = 2 },
        secs = 4.0,
        start = "You start assembling a girder.",
        done = "The girder stands.",
    },
    transitions = {
        -- A Wall is a turf, not a thing standing on one: the girder is
        -- consumed into the geometry, and the seam does the rest. Only
        -- from the bolted state -- you cannot plate hull onto something
        -- that slides when you lean on it.
        {
            sound = "smash",
            at = "anchored",
            with = { metal = 2 },
            secs = 4.0,
            into = "add_component:wall",
            start = "You start plating the girder into a wall.",
            done = "The wall stands.",
        },
        -- The same plating step in titanium closes a shuttle's hull again
        -- (tg girders.dm, a mineral sheet's `walltype`).
        {
            sound = "smash",
            at = "anchored",
            with = { titanium = 2 },
            secs = 4.0,
            into = "add_component:titanium_wall",
            start = "You start plating the girder with titanium.",
            done = "The hull is closed.",
        },
        -- Two heavy lead sheets line a bolted steel girder into a 5 cm lead bulkhead.
        {
            sound = "smash",
            at = "anchored",
            with = { lead_sheet = 2 },
            secs = 5.0,
            into = "add_component:lead_wall",
            start = "You start lining the girder with lead sheets.",
            done = "The lead wall stands.",
        },
        -- Two heavy uranium sheets line a bolted steel girder into an installed
        -- 3 cm uranium bulkhead that both shields and emits radiation.
        {
            sound = "smash",
            at = "anchored",
            with = { uranium_sheet = 2 },
            secs = 5.0,
            gone = true,
            leaves = "uranium_wall",
            start = "lunatic/tfs:entity.girder.uranium_wall.start",
            done = "lunatic/tfs:entity.girder.uranium_wall.done",
        },
        -- One sheet of plasteel makes it the reinforced frame instead,
        -- five seconds (tg girders.dm:59-61, `try_construction_step(...,
        -- 5 SECONDS, req_state = GIRDER_NORMAL, amount = 1)` followed by
        -- `replace_girder`). Bolted down only, for the same reason the
        -- wall step is: tg asks GIRDER_NORMAL, and a frame that slides
        -- when you lean on it takes no reinforcement either. tg swaps
        -- one object for another, so this row does too -- the girder
        -- goes and the reinforced one is what stands there.
        {
            sound = "smash",
            at = "anchored",
            with = { plasteel = 1 },
            secs = 5.0,
            gone = true,
            leaves = "reinforced_girder",
            start = "You start reinforcing the girder.",
            done = "The plasteel struts into the frame.",
        },
        wrench_unanchor,
        wrench_anchor,
        -- No `at`: a torch cuts one apart bolted or not (tg's
        -- welder_act asks no state at all).
        {
            sound = "smash",
            tool = "welder",
            hint = welding.lit(),
            secs = 4.0,
            fuel = 0.3,
            yields = { metal = 2 },
            gone = true,
            start = "You start cutting the girder apart.",
            done = "The girder comes apart.",
        },
    },
}
