-- Gameplay-feel constants, tunable to taste (engine
-- docs/content-schema/tuning.md). A missing legacy knob falls back to the
-- engine's default; a missing off-by-default knob switches its mechanism
-- off, and `breathing` is required because this pack breathes. This
-- pack's specs boot with THESE values, so a change here can move what
-- they measure.
return {
    -- How far an appliance's power cord reaches, in path cells (never
    -- through walls; closed doors count as walls). Engine default: 1.
    cord_range = 10,

    -- Maximum inclusive tile distance for finding a cycle-linked door partner.
    -- tg's DOOR_VISION_DISTANCE (code/game/machinery/doors/airlock.dm:73, 227–236).
    cycle_link_range = 11,

    -- Electrical calibration and the default fitting/store-face wash.
    -- A prototype's own `atmos.watts` overrides `pipe_device_w`.
    power = {
        default_light_range = 6,
        default_light_power = 1.0,
        store_glow = {
            charged = 0.26,
            charging = 0.22,
            on_cell = 0.14,
        },
        pipe_device_w = 25,
        door_idle_w = 10,
        light_lit_w = 20,
        appliance_w = 100,
    },

    -- One pipe length's share of its run's volume, in cubic meters.
    pipe = {
        length_volume_m3 = 0.070,
    },

    -- Dynamic pressure of the wind over a tile (Pa) above which loose
    -- items slide one tile downwind, and above which a body is dragged
    -- off its feet. q = 1/2 rho v^2 off that tile's own air, so a
    -- vented room stops pushing on its own -- nothing switches the wind
    -- off, it runs out. Drag sits UNDER slide: a body standing up in
    -- the airstream is a sail, a toolbox on the deck is a brick. A
    -- breach at the end of a long corridor peaks near 0.87 beside the
    -- hole, drags seven tiles back and slides five; a three-tile closet
    -- peaks near 0.54 one tile in and 0.23 two in, so it drags both and
    -- slides the first; a door onto a vacuumed room peaks near 1.1. A
    -- vent (~0.09), a scrubber (~0.05), a door evening out 10 kPa
    -- (~0.02) and a crewman's own wake (~2.4e-4) take neither. Engine
    -- defaults: 0.3 and 0.15.
    wind_slide_pa = 0.3,
    wind_drag_pa = 0.15,

    -- How much air (m/s) a body pushes ahead of it per step it walks,
    -- and the fraction of that a thrown thing pushes. This is what
    -- makes a crowded room mix faster than an empty one. Engine
    -- defaults: 0.02 and 0.01 -- calibrated so a walker's wake stays
    -- under both thresholds above (docs/MATTER-WORLD.md §6).
    stir_mob_mps = 0.02,
    stir_throw_scale = 0.01,


    -- The two bands a vent or a scrubber sorts the air on its own tile
    -- into, once an atmos pass, and reports over the network when it
    -- crosses one (docs/atmos/hazard-sensing.md). DEADLY is air nobody
    -- survives working in; UNBREATHABLE is air nobody should be asked
    -- to. Everything else is `none`, and staying in a band says
    -- nothing -- a room that is still on fire is not news twice.
    --
    -- The temperatures are round Celsius rather than a port: 100 and
    -- -30 for the outer pair, 50 and -20 for the inner. tg's own limits
    -- are about a body that is already cooking; an instrument on a wall
    -- is supposed to say so before that. `health_at_least` is the 0..=4
    -- rating the tile's own mix earns on the same scale a hazard
    -- placard is drawn from (docs/matter/hazard.md), and 3 is where a
    -- room full of something reads as lethal rather than merely foul.
    --
    -- The two pressures are the room the LUNGS need: 85 kPa is the same
    -- number an air scrubber's warning line is
    -- (content/structures/atmos/air_scrubber.luau), and 16 kPa is the partial
    -- pressure of everything a substance file flagged breathable. The
    -- engine spells no gas here, which is why raising the floor is a
    -- decision about the station rather than about oxygen.
    --
    -- Engine defaults: exactly these, but `breathable_below_kpa`, whose
    -- default 0 reports nothing thin. Both are moved together or not at
    -- all -- a band whose floor is not under its ceiling is ignored
    -- outright and the engine's pair stands.
    hazard = {
        deadly = {
            temp_above_k = 373.15,
            temp_below_k = 243.15,
            health_at_least = 3,
        },
        unbreathable = {
            temp_above_k = 323.15,
            temp_below_k = 253.15,
            pressure_below_kpa = 85.0,
            breathable_below_kpa = 16.0,
        },
    },

    -- Seconds a mob waits between throws: tg's CLICK_CD_THROW, eight
    -- deciseconds (code/__DEFINES/combat.dm:103).
    throw_cooldown_secs = 0.8,

    -- Pixels either way a dropped item lands off its anchor, and a thrown
    -- one off center: tg's dropItemToGround +-6
    -- (code/modules/mob/inventory.dm:356-357) and after_throw +-8
    -- (code/game/objects/items.dm:898-900).
    drop_scatter_px = 6,
    throw_scatter_px = 8,

    -- The factor either way one part refresh may move a stock part's
    -- efficiency off its file value: a ladder of eight rungs, with room for
    -- a handler to double the top of it.
    part_efficiency_span = 16,

    -- Seconds a device service's reply token stays redeemable.
    device_reply_ttl_secs = 60,

    -- A loose vessel's heat exchange with the tile it stands on: the share
    -- of the gap conducted per atmos pass, and the kelvin gap under which
    -- the two count as settled.
    vessel_tile_coeff = 0.02,
    vessel_tile_deadband_k = 0.5,

    -- Failed attempts a walk-to route survives without gaining a tile.
    navigation_max_failures = 3,

    -- How big the station's device networks may get. MetaStation places 616
    -- lights, 503 vents and scrubbers, 193 air alarms and 154 power boxes
    -- (tgstation/_maps/map_files/MetaStation/MetaStation.dmm), and every one
    -- of them is a node. Deliveries stay near what a tick's script fuel can
    -- answer: past it a message is lost rather than late. A box reaches its
    -- own 64 members and what stands beside it.
    device_network = {
        max_nodes = 4096,
        deliveries_per_tick = 1024,
        recipients_per_emission = 128,
        emissions_per_second = 4,
    },

    -- How many guest programs a round runs, remembers and keeps. Machines
    -- running stock share one compiled program, so the last is how many
    -- different edits a round can hold.
    programs = {
        runs_per_tick = 192,
        memory_stores = 1024,
        cached_programs = 1024,
    },

    -- When liquid landing from the level above throws a splash
    -- (`content/lib/liquid_splash.luau`): a beaker's worth, and in a steady
    -- pour once every second and a half on each tile it lands on.
    liquid_fall = { min_ml = 50, interval_secs = 1.5 },

    -- How far a viewpoint with no arm keeps an object window: updating but
    -- inert within 2, open within 5, closed past that. tg's tgui distance
    -- bands (`shared_living_ui_distance`, code/modules/tgui/states.dm:110-121).
    -- Its first band, interactive within 1, is left out: the only such viewer is
    -- someone dead (`content/lib/rounds/death_view.luau`), who works nothing.
    bodiless_window = {
        interactive_within = 0,
        updating_within = 2,
        open_within = 5,
    },
}
