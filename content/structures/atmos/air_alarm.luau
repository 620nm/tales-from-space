-- The air alarm: the box on the wall that a room's plumbing answers to.
--
-- tg's `/obj/machinery/airalarm` is the console every vent and scrubber
-- on a station is actually set from: a vent pump carries a direction, a
-- pressure check and two bounds, and an area's alarm writes all four
-- (`vent_pump.dm:24-30`). It finds the machines it drives by AREA and by
-- nothing else -- `my_area.air_vents` and `my_area.air_scrubbers`
-- (code/modules/atmospherics/machinery/air_alarm/_air_alarm.dm:119,
-- 315, 332) -- so there is no distance in tg to copy here.
--
-- This engine has no areas. What it has is a device forest, so an alarm
-- is a HUB: the vents and scrubbers of the room JOIN it, and the `reach`
-- module draws the settings of everything it holds (the engine's
-- `docs/TGUI.md`). A machine paired to one goes read-only at its own
-- casing, which is the same fact tg states by giving a vent no window of
-- its own at all.
--
-- SEVENTEEN TILES, and the number is this pack's own rather than a
-- port, because the thing being replaced is an area. A Chebyshev
-- seventeen is a thirty-five by thirty-five square. It is a pack-wide
-- ceiling for a commissioned hull, so an alarm near its middle reaches
-- every ordinary room and one near an outer wall still reaches most of
-- the far side.
--
-- That is deliberate, and it says what the radius IS: a ceiling and
-- nothing more, never a room measurement, and WHICH machines an alarm
-- holds is decided by the two things below it -- `accepts = { "atmos",
-- "control_button" }`, which admits plumbing and airlock buttons and
-- refuses everything else, and the join gesture itself, which an
-- engineer makes one machine at a time. A room's alarm is the
-- one somebody joined its vents to, not the one that happens to be
-- within reach of them.
--
-- The access point's five is a different claim and stays five: a comms
-- box covers the room it is in and the doorway out, where an alarm has
-- to reach a whole room's plant.
--
-- WHAT IT WILL TAKE, and the word it takes it by. `accepts` is the one
-- thing that makes this box different from an access point standing in
-- the same bracket: it holds atmospherics and airlock buttons
-- (`control_button`) and refuses everything else, so an alarm bolted up
-- next to a transceiver never adopts it and never lists it. Both are
-- this pack's words and the engine knows nothing about them -- it
-- compares opaque strings, which is what keeps a class from becoming a
-- permission (the engine's `docs/content-schema/link.md`).
--
-- WHAT DOES NOT WEAR IT, and why, since three machines in the kit have
-- a window and are still not on any alarm:
--
--   * the MANUAL VALVE has no window at all and is meant not to. It is
--     the one component nobody operates from a chair -- somebody walks
--     to it and puts a hand on the wheel -- and the digital valve
--     beside it exists precisely to be the remote one
--     (structures/atmos/manual_valve.luau, structures/atmos/digital_valve.luau).
--   * the CANISTER has a window, and it is a bottle on wheels: it is
--     unanchored until a wrench fastens it to a port, and a crewman
--     rolls it out of the room mid-shift. A radius join would bind a
--     moving target and suspend itself the moment it left, and tg's
--     alarm never drove a portable device either
--     (structures/atmos/canister.luau).
--   * the STATIONARY TANK has a window with nothing in it to turn. It
--     is a holder table -- what is inside and what it is rated to --
--     and its valves are its ports, worked with a wrench and a pipe
--     (the engine's `crates/lunatic-server/src/sim/ui/settings/tank_panel.rs`).
--     Proxying it would put a page of readouts on the console and hand
--     a crewman nothing to press.
--
-- The meters and the passive vent are the same argument as the tank:
-- gauges, and a hole in a wall.
--
-- IT GATHERS NOBODY BY ITSELF. It has no `auto_radius`: what an alarm runs is
-- what somebody gave it.
--
-- WHERE ITS ADDRESS COMES FROM, and what its lock is keyed to, are the
-- access point's answers exactly (structures/access/access_point.luau): a card
-- in the network socket, and the placement's own `access` word. Neither
-- is written here and neither can be.
local media_drive = require("@lib/media_drive")
local native_panel = require("@lib/native_panel")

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
    -- `link` is the network half -- the address, the lock, the roster,
    -- what it could take. Linked pipe-machine controls stream through
    -- `live.linked` in `fixtures/air_alarm.luau`; `parts` is the card socket.
    ui = { modules = { "link", "files", "editor" }, opens_on_click = false },
    properties = native_panel.parts_properties(),
    files = { capacity = 65536, files = 16 },
    seats = { drive = { accepts = { tags = { "floppy" } } }, parts = { layout = "list", cap = 1 } },
    drive = { seat = "drive", reads = { "disl" } },
    program_slots = { "controller" },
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
        role = "hub",
        auto_join = "wire",
        -- Joins are made by hand; this only refuses or suspends past 17.
        radius = 17,
        capacity = 64,
        socket = "device_link",
        locked = true,
        accepts = { "atmos", "control_button" },
    },
    examine = {
        flavor = "A flat panel with a lamp on it, wired into the room's "
            .. "plumbing. Every fan in here is set from this box.",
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
        -- comes back out is the card that went in -- address, joins and
        -- every vent in the room still bound to it.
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
