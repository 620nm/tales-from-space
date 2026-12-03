-- Gameplay-feel constants, tunable to taste (engine
-- docs/content-schema/tuning.md). A missing legacy knob falls back to the
-- engine's default; a missing off-by-default knob switches its mechanism
-- off, and `breathing` is required because this pack breathes. This
-- pack's specs boot with THESE values, so a change here can move what
-- they measure.
return {
    -- Minimum amount for each grouped substance/phase row in vessels and
    -- visible tile matter on examine; warmth follows admitted vessel rows.
    matter_examine_min_mol = 0.005,

    -- How far an appliance's power cord reaches, in path cells (never
    -- through walls; closed doors count as walls). Engine default: 6.
    cord_range = 6,

    -- Electrical calibration and the default fitting/store-face wash.
    -- A prototype's own `atmos.watts` still overrides the two device draws.
    power = {
        default_light_range = 6,
        default_light_power = 1.0,
        store_glow = {
            charged = 0.26,
            charging = 0.22,
            on_cell = 0.14,
        },
        vent_w = 150,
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

    -- The pressure (kPa) this station calls SAFE to stand in. It is a
    -- number about legibility rather than about the body: a machine
    -- emptying the tile it is bolted to wears its warning picture only
    -- once that air has fallen below this, so an air scrubber turned
    -- round in a full room looks like the ordinary machine it is being
    -- used as, and a corridor going red means a corridor actually
    -- emptying. Raise it and the station cries wolf; drop it and the
    -- warning arrives too late to walk out on. Engine default: 85.
    safe_pressure_kpa = 85.0,

    -- How long it takes to lay a dragged body out on a surface it can
    -- rest on, such as an operating table. The whole of that
    -- gesture's feel: raise it and a surgeon works for their
    -- patient, drop it and a body on a table is a click. It is a wait
    -- the victim can walk out of, which is the point. Engine default:
    -- 2.0, tg's own number for putting somebody somewhere
    -- (code/modules/recycling/disposal/bin.dm:225).
    lay_body_secs = 2.0,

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
    -- number `safe_pressure_kpa` above is, and 16 kPa is the partial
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

    -- The pressure (kPa) past which a SEALED vessel with no failure rule
    -- of its own -- a stoppered beaker, a capped bottle -- says on
    -- examine that it strains against its lid. A sentence, not a
    -- promise: nothing breaks at it. Omitted, no such vessel ever says so.
    vessel_strain_kpa = 150,

    -- Operation-time arithmetic (engine docs/surgery/state-machine.md).
    -- `bare_surface` is the location modifier on a tile no table, bed or
    -- stasis unit improves: tg's `var/mod = 2.0`
    -- (code/modules/surgery/operations/_operation.dm:797). Past
    -- `failure_threshold` a slower operation stops getting slower and
    -- starts failing instead, at `failure_per_second` percent a second:
    -- tg's SURGERY_MODIFIER_FAILURE_THRESHOLD 2.5 and
    -- FAILURE_CHANCE_PER_SECOND 10 (code/__DEFINES/surgery.dm:173,175).
    surgery = {
        bare_surface = 2.0,
        failure_per_second = 10,
        failure_threshold = 2.5,
    },

    -- An implement at or above this many kelvin counts as hot for an
    -- operation that wants heat: tg's FIRE_MINIMUM_TEMPERATURE_TO_EXIST,
    -- 100 C (code/__DEFINES/atmospherics/atmos_core.dm:130).
    implement_hot_at_k = 373.15,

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

    -- A loose vessel's heat exchange with the deck it stands on: the share
    -- of the gap conducted per atmos pass, and the kelvin gap under which
    -- the two count as settled.
    vessel_deck_coeff = 0.02,
    vessel_deck_deadband_k = 0.5,

    -- Failed attempts a walk-to route survives without gaining a tile.
    navigation_max_failures = 3,

    -- How far a viewpoint with no arm -- the round camera -- keeps an
    -- object window: interactive within 1 tile, updating but inert
    -- within 2, open within 5, closed past that. tg's tgui distance
    -- bands (`shared_living_ui_distance`, code/modules/tgui/states.dm:110-121).
    bodiless_window = {
        interactive_within = 1,
        updating_within = 2,
        open_within = 5,
    },
    -- What one breath draws and what it does to a body (engine
    -- docs/matter-world/breathing.md). This pack's bodies breathe, so the
    -- block is required. tg's lung numbers, verbatim: BREATH_VOLUME 1.99 L
    -- (code/__DEFINES/atmospherics/atmos_mob_interaction.dm:10),
    -- safe_oxygen_min 16 kPa, safe_co2_max 10 and safe_plasma_max 0.05
    -- (code/modules/surgery/organs/internal/lungs/_lungs.dm:47,50,53),
    -- SUFFOCATION_OXYLOSS 3 (code/__DEFINES/mobs.dm:247), the CO2 marks
    -- at 12 and 30 seconds costing 3 and 8 more (_lungs.dm:330-338),
    -- HAZARD_LOW_PRESSURE 20 kPa (atmos_mob_interaction.dm:45), the
    -- plasma ratio's x10 (_lungs.dm:380) and MIN/MAX_TOXIC_GAS_DAMAGE 1
    -- and 10 (atmos_mob_interaction.dm:31-32). Two are calibrated rather
    -- than ported: a good breath heals 5 oxy, and hard vacuum costs 20 a
    -- breath on unprotected skin (crit in about 40 s).
    breathing = {
        breath_volume_l = 1.99,
        breathable_min_kpa = 16,
        suffocation_damage = 3,
        breath_heal = 5,
        low_pressure_below_kpa = 20,
        low_pressure_damage = 20,
        waste_max_kpa = 10,
        waste_overload_secs = 12,
        waste_lethal_secs = 30,
        waste_overload_damage = 3,
        waste_lethal_damage = 8,
        toxic_max_kpa = 0.05,
        toxic_damage_scale = 10,
        toxic_damage_min = 1,
        toxic_damage_max = 10,
    },
}
