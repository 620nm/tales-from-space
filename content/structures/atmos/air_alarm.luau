-- The air alarm: the box on the wall that minds a room's air.
--
-- tg's `/obj/machinery/airalarm` is the console every vent and scrubber on a
-- station is set from (`vent_pump.dm:24-30`), and it finds them by AREA
-- (`_air_alarm.dm:119, 315, 332`). This engine has no areas. It has a device
-- forest, and a room's plant hangs under the room's hub, so an alarm is one
-- more ENDPOINT there and the room is its SIBLINGS: whatever else that same hub
-- holds. By itself it joins the box its cord leads to and no other, since that
-- is the box the room's lights are on: the fixtures around it may take an access
-- point that stands nearer, but an alarm that did would watch the wrong room.
--
-- WHAT IT READS is its own tile and the tile of every vent, scrubber, air
-- sensor, drain and scupper beside it; `lib/atmos/air_alarm_network.luau` has
-- the list. A chamber whose air is meant to be foul gets a hub of its own
-- (structures/access/access_point.luau) and an alarm of its own if it wants
-- one, joined to that hub on the map or by hand: the fixtures under it are not
-- this room's.
--
-- A mode drives the vents and scrubbers on this hub. The last press wins.
-- Its program also orders the hub's firelocks. Any close takes precedence.
--
-- WHAT IT SAYS to its network is its program's (reference/scripts/air_alarm.luau).
-- Its lamp and its voice are its own.
--
-- ITS LOCK is a latch, shut on every fresh box, and not a network lock: an
-- endpoint has none. A map keys it with `lock_access`; one built by hand opens
-- for whoever stands at it, as an area power control does
-- (structures/power/apc.luau). The latch holds nothing: it is the check the
-- window and every act make.
--
-- Its address is the card's in its network socket
-- (structures/access/access_point.luau). With no card or no hub it still reads
-- its own tile, lights its lamp and speaks.
local area_box = require("@lib/power/area_box")
local media_drive = require("@lib/media_drive")
local native_panel = require("@lib/native_panel")
local requirement_words = require("@lib/access/requirement_words")

return {
    id = "air_alarm",
    occupancy = {},
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    -- tg's AREA_USAGE_ENVIRON, _air_alarm.dm:10 (docs/POWER.md).
    load_class = "environment",
    name_label = "lunatic/tfs:entity.air_alarm.name",
    name = "air alarm",
    sprite = "air_alarm",
    mount = true,
    corded = true,
    -- The sentence a crewman gets for touching it, which is the only
    -- part of this box that is not mechanism (fixtures/air_alarm.luau).
    script = "air_alarm",
    actions = {
        media_drive.action("floppy"),
        native_panel.action({
            protos = { "crowbar", "part_replacer", "laptop" },
            tags = { "floppy" },
        }),
    },
    -- tg's right-click on the box throws its lock (air_alarm_interact.dm:61-67).
    gestures = { "secondary" },
    interaction_labels = {
        secondary = { label = "lunatic/tfs:ui.affordance.toggle_lock" },
    },
    latches = { { id = "locked" } },
    default_props = { locked = true },
    placement = {
        lock_access = {
            field = area_box.LOCK_KEY,
            kind = "choice",
            default = "",
            options = requirement_words.WORDS,
            label = "lunatic/tfs:editor.prop.access",
        },
    },
    -- `link` is the alarm's own place on the network. The settings of the
    -- fixtures beside it stream through `live.linked`
    -- (`lib/atmos/air_alarm_control.luau`); `parts` is the card socket. A hand
    -- gets `link` of these three; `files` and `editor` are for a held laptop.
    ui = { modules = { "link", "files", "editor" }, opens_on_click = false },
    properties = native_panel.parts_properties(),
    files = {
        capacity = 65536,
        files = 16,
        seed = { { reference = "air_alarm_program" } },
    },
    seats = { drive = { accepts = { tags = { "floppy" } } }, parts = { layout = "list", cap = 1 } },
    drive = { seat = "drive", reads = { "disl" } },
    program_slots = { { id = "alarm", file = "air_alarm.disl" } },
    -- WHAT IT LOOKS LIKE IS WHAT IT IS DOING. tg draws this box shut
    -- (`alarmp`) with a lamp overlay chosen by `danger_level` (`alarm0` teal,
    -- `alarm2` yellow warning, `alarm1` red hazard) and draws no lamp while
    -- unpowered, broken or shorted (`_air_alarm.dm:526-569`). `lib/atmos/air_alarm_control.luau`
    -- selects between these four states and matches tg's indicator glow
    -- (`#00FFCC`, `#FFAA00`, `#FF0022`, dark when offline/unpowered).
    -- Every state names both its unmounted sprite and its four wall-mount
    -- faces (assets/sprites/73-network.ron, assets/sprites.ron).
    states = { "off", "normal", "warning", "hazard" },
    scripted_states = { "off", "normal", "warning", "hazard" },
    state_sprites = {
        off = "air_alarm",
        normal = "air_alarm_lit",
        warning = "air_alarm_warning",
        hazard = "air_alarm_hazard",
    },
    facing_sprites = {
        off = {
            north = "air_alarm_n",
            south = "air_alarm_s",
            east = "air_alarm_e",
            west = "air_alarm_w",
        },
        normal = {
            north = "air_alarm_lit_n",
            south = "air_alarm_lit_s",
            east = "air_alarm_lit_e",
            west = "air_alarm_lit_w",
        },
        warning = {
            north = "air_alarm_warning_n",
            south = "air_alarm_warning_s",
            east = "air_alarm_warning_e",
            west = "air_alarm_warning_w",
        },
        hazard = {
            north = "air_alarm_hazard_n",
            south = "air_alarm_hazard_s",
            east = "air_alarm_hazard_e",
            west = "air_alarm_hazard_w",
        },
    },
    -- Indicator glow owned by `lib/atmos/air_alarm_control.luau` (draws no extra cord load).
    light = { range = 1.5, power = 0.26, color = "#00FFCC", enabled = false },
    category = "atmospherics",
    parts = { seat = "parts", slots = { "device_link" } },
    link = {
        role = "endpoint",
        auto_join = "wire",
        reads_siblings = true,
        socket = "device_link",
        class = "atmos_alarm",
    },
    examine = {
        flavor = "A flat panel with a lamp on it, wired into the room's "
            .. "plumbing. Every fan in here can be set from this box.",
    },
    transitions = {
        -- The crowbar, and the assembly with it: the board's one length
        -- of cable plus the wall frame's five, which is the access
        -- point's arithmetic and for the same reason
        -- (structures/access/access_point.luau).
        --
        -- The network card is NOT listed. A `yields` list cannot know
        -- which card this box was built around, and the roster in front
        -- of it can (docs/CONTENT-SCHEMA.md §1.10b), so the card that
        -- comes back out is the card that went in, address and all.
        {
            sound = "smash",
            tool = "crowbar",
            secs = 4.0,
            gone = true,
            leaves = "wall_frame",
            yields = {
                ["machine_board.air_alarm"] = 1,
                cable_coil = 6,
            },
            start = "You start prying the air alarm apart.",
            done = "The air alarm comes apart, leaving its frame on the wall.",
        },
    },
}
