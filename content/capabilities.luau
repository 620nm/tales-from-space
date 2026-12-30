-- TfS exposes the body-shaped client grammar: hands and equipment, jobs,
-- pulling and throwing, vitals, life state and respawn. Body plans alone do
-- not imply this; another pack may use the same native substrate only for
-- non-player actors and leave this declaration absent.
-- The simulation runs at tg's own 20 Hz: TICKLAG 0.5 deciseconds
-- (tgstation/config/config.txt:268-273) mirrors an fps default of 20
-- (tgstation/code/controllers/configuration/entries/general.dm:216-247).
local ui_label = require("@lib/ui_label")
local fall_limits = require("@lib/fall_limits")
local tile_geometry = require("@lib/tile_geometry")

return {
    interactions = {
        body = true,
        -- What a construction step nobody named is called. `{item}` is what
        -- the step takes.
        verbs = {
            tools = {
                wrench = ui_label.pack("lunatic/tfs:ui.verb.wrench"),
                crowbar = ui_label.pack("lunatic/tfs:ui.verb.crowbar"),
                screwdriver = ui_label.pack("lunatic/tfs:ui.verb.screwdriver"),
                welder = ui_label.pack("lunatic/tfs:ui.verb.welder"),
                cutters = ui_label.pack("lunatic/tfs:ui.verb.cutters"),
            },
            material = ui_label.pack("lunatic/tfs:ui.verb.material"),
            part = ui_label.pack("lunatic/tfs:ui.verb.part"),
            board = ui_label.pack("lunatic/tfs:ui.verb.board"),
            place = ui_label.pack("lunatic/tfs:ui.verb.place"),
            panel = ui_label.pack("lunatic/tfs:ui.affordance.view_interface"),
        },
    },
    simulation = {
        atmosphere = true,
        power = true,
        wind = true,
        tick_hz = 20,
        -- A cell is a 1 m floor tile under a 3 m deck-to-deck level: 3 m3
        -- (lib/tile_geometry.luau). tg's turf is 2.5 m3 (`#define CELL_VOLUME 2500`,
        -- tgstation/code/__DEFINES/atmospherics/atmos_core.dm:152). A fall
        -- drops `height_m` per level.
        tile = {
            width_m = tile_geometry.width_m,
            depth_m = tile_geometry.depth_m,
            height_m = tile_geometry.height_m,
        },
        -- The farthest sideways carry an item may answer when it falls, in
        -- tiles (`content/lib/fall_limits.luau`: 2 per level a paper plane
        -- drops, times four levels).
        fall = { glide_max = fall_limits.glide_max_tiles },
        -- Large synchronous mutations pause the clock across deterministic
        -- stages instead of tripping time dilation (`docs/netcode/world-holds.md`).
        hold = {
            min_tiles = 500,
            notice = "lunatic/tfs:ui.pause.calculating",
            allow_ooc = true,
            allow_speech = true,
            allow_radio = true,
            resume_wait_seconds = 3.0,
        },
    },
    -- Seeing down is tg's multi-z look (the engine's
    -- docs/architecture/map-instancing/levels.md "Seeing down"): three levels
    -- below (MAX_EXPECTED_Z_DEPTH, tgstation/code/__DEFINES/layers.dm:393, counts
    -- plane offsets below the top, tgstation/code/controllers/subsystem/mapping.dm:795-819),
    -- each 0.9 darker (tgstation/code/_onclick/hud/rendering/render_plate.dm:47) and
    -- 0.94 smaller, straight down. tg uses 0.965
    -- (tgstation/code/_onclick/hud/rendering/plane_master_group.dm:181); a ship
    -- coming down reads too weakly with it. A level is drawn in whole art pixels, 32
    -- to a tile, so floors meet and no pixel is blended or crawls.
    -- Light crosses levels one tile of distance per level: tg's falloff takes the z
    -- offset unscaled beside x and y (tgstation/code/modules/lighting/lighting_source.dm:277).
    levels = {
        view = { depth = 3, tint = 0.9, scale = 0.94, offset = { x = 0, y = 0 }, pixels = 32 },
        light = { level_distance = 1 },
        -- A ship overhead (docs/SHUTTLES.md): higher than five levels it is only
        -- its shadow, which reaches the pad before the hull shows. A round hole
        -- with a dithered rim, clear two tiles past the viewer's own, is cut in the
        -- hull, so whoever stands under it can see where to run. Seen from below,
        -- people inside never show.
        exterior = {
            footprint_above = 5,
            cutaway = { reach = 2, rim = 0.75 },
            -- Three quarters of the light and more, lamplight included: on a lit
            -- pad less than that is easy to miss.
            shadow = { low = 0.8, high = 0.75, fade = 6 },
            -- Solid up to three levels, nothing at 4.5, where it is first told.
            fade = { whole = 3, over = 1.5 },
            -- The ground below a flying ship, seen from aboard: a pilot steers up to
            -- level 6 and needs it, and at 8 the picture jumps (docs/SHUTTLE-SHIPS.md).
            fade_below = { whole = 6, over = 2 },
            turn_seconds = 1,
        },
    },
    -- A sound reaches 15 tiles (`SOUND_RANGE`, tgstation/code/__DEFINES/sound.dm:36),
    -- Euclidean (tgstation/code/game/sound/sound.dm:75), unless content/sounds.luau
    -- says otherwise. Up through a hole it is heard 2 tiles past the opening. tg
    -- has no per-level drop (its falloff, sound.dm:124, measures x and y only,
    -- tgstation/code/__HELPERS/spatial_info.dm:331-335); here each deck between
    -- halves the volume, so a sound from another level never passes for one in
    -- the room.
    hearing = { range = 15, opening_reach = 2, gain_per_level = 0.5, crossing = "sound" },
    -- Hover lifts every class. Outfitted, carried and installed pictures bob
    -- 2 px up and down over 1 s each way without gravity (`DO_FLOATING_ANIM`,
    -- tgstation/code/__HELPERS/visual_effects.dm:8-10). Passages remember
    -- their last disclosed density; covered fittings do neither.
    entities = {
        classes = {
            outfitted = {
                hover = "lift",
                weightless_bob = { rise_px = 2, rise_seconds = 1 },
                use_worn_offsets = true,
                opacity = 255,
                reveal_only_opacity = 128,
                prediction = { counts_as_body = true },
                lens_bends = true,
            },
            carried = {
                hover = "lift",
                weightless_bob = { rise_px = 2, rise_seconds = 1 },
                opacity = 255,
                reveal_only_opacity = 128,
                prediction = { shovable = true },
                lens_bends = true,
                pickup_bridges_double_click = true,
            },
            drifting = {
                opacity = 255,
                reveal_only_opacity = 128,
                prediction = {
                    counts_as_body = false,
                    ignores_collision = true,
                    ignores_support = true,
                },
            },
            installed = {
                hover = "lift",
                weightless_bob = { rise_px = 2, rise_seconds = 1 },
                opacity = 255,
                reveal_only_opacity = 128,
                prediction = { shovable = true },
                lens_bends = true,
                pickup_bridges_double_click = true,
            },
            passage = {
                hover = "lift",
                opacity = 255,
                reveal_only_opacity = 128,
                remember_passage = true,
            },
            covered = {
                hover = "lift",
                opacity = 255,
                reveal_only_opacity = 128,
            },
        },
    },
}
