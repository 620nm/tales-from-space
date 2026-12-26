-- WHOSE AIR AN ALARM MINDS, and who hears of it: a chamber whose air is meant to
-- be foul has an alarm of its own, and the room outside keeps its white light.
--
-- The chamber's vent and alarm are on the chamber's access point, and the room's
-- alarm and light are on the box that feeds them. The access point hangs from
-- that same box, so what the chamber's alarm says does reach the light: the
-- light is what does not heed it (content/lib/light_flags.luau). The access
-- point also stands nearer the room's alarm than its socket does, and the alarm
-- goes to the box all the same.
--
-- The alarms run their stock program (reference/scripts/air_alarm.luau) and the
-- light its own.
local ui_controls = require("@helpers/ui_controls")

t.world(
    [==[(
    name: "alarm siblings",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
        'l': (composition: (components: [(component: "station_base")]), fixture: Some(Light)),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            // The room, the chamber, and a closet the room's box also serves.
            rows: [
                "######################",
                "#.....o.....#.o#....g#",
                "#..l........#..#.....#",
                "######################",
            ],
            structures: [
                (9, 2, "player_spawn"),
                (8, 2, "air_alarm", { "device_link_1": "network_card", "mount": "south" }),
                (10, 2, "air_alarm", { "device_link_1": "network_card", "mount": "south" }),
                (13, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (13, 2, "air_alarm", { "device_link_1": "network_card", "mount": "south" }),
                (14, 2, "vent"),
                (16, 1, "air_sensor", { "mount": "north" }),
                (19, 1, "apn"),
            ],
            links: [(13, 1, 13, 2), (13, 1, 14, 2), (19, 1, 16, 1), (19, 1, 8, 2)],
            conduits: [
                (x: 20, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 19, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 19, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 18, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 17, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 16, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 15, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 14, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 13, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "......................",
        "......................",
        "......................",
        "......................",
    ],
)]==],
    0
)
t.set_environment({ sink_k = 293.15, insolation = 0 })
t.set_round_flag("lunatic/tfs:breathing", false)
local p = t.join()
t.run_seconds(6)

local RED = "#FF2828"

local function danger(x: number): string
    local alarm = assert(t.structure_at(x, 2), "an alarm hangs there")
    return ui_controls.text(ui_controls.record(alarm.fields["lunatic/tfs:air_alarm_status"]).danger)
end
local function lamp(): SpecLight
    return assert(t.light_at(3, 2), "the room has a light")
end
-- How often an alarm has run its program.
local function asked(): number
    local count = 0
    for _, row in t.ledger_rows("disl_run") do
        if row.slot == "alarm" then
            count += 1
        end
    end
    return count
end

local tube = lamp().color
assert(lamp().lit and tube ~= RED, "the room is lit as usual: " .. tube)
assert(danger(10) == "none" and danger(13) == "none", "and the air is good everywhere")

-- The second alarm on the room's box ignores the air. Both alarms
-- still show the same mode. The chamber's alarm has a different parent.
t.use_item(p, assert(t.target_at(p, 8, 2, "air_alarm")), "secondary")
t.run_ticks(3)
t.click(p, 8, 2, assert(t.target_at(p, 8, 2, "air_alarm")))
t.run_ticks(2)
ui_controls.details(p)
ui_controls.script_action(p, "preset_no_checks")
t.run_ticks(2)
ui_controls.script_action(p, "mode_off")
t.run_ticks(2)
local function mode(x: number): string
    local alarm = assert(t.structure_at(x, 2))
    return ui_controls.text(ui_controls.record(alarm.fields["lunatic/tfs:air_alarm_status"]).mode)
end
assert(mode(8) == "off" and mode(10) == "off", "a mode change reaches both alarms on the same box")
assert(mode(13) == "filtering", "the chamber keeps its own mode")
t.ui_close(p)

-- 1. THE CHAMBER'S OWN BUSINESS.
local quiet = asked()
assert(t.foul_room(13, 1, "plasma", 5.0), "a leak in the chamber")
t.run_seconds(8)
assert(danger(13) == "hazard", "the chamber's alarm reads it: " .. danger(13))
assert(assert(t.structure_at(13, 2)).sprite == "air_alarm_hazard_s", "and its lamp is red")
assert(asked() > quiet, "and its program sends word")
assert(danger(10) == "none", "the room's alarm has nothing to say: " .. danger(10))
assert(lamp().color == tube, "and the room's light stays as it was: " .. lamp().color)

-- 2. THE SAME LEAK ON THE ROOM'S OWN BOX, in a closet the alarm cannot see into
-- but for the sensor there.
assert(t.foul_room(16, 1, "plasma", 5.0), "a leak in the closet")
t.run_seconds(8)
assert(danger(10) == "hazard", "the room's alarm reads the sensor's tile: " .. danger(10))
assert(assert(t.structure_at(10, 2)).sprite == "air_alarm_hazard_s", "its lamp is red")
assert(lamp().color == RED, "and so is the room: " .. lamp().color)
-- A light lets go of a warning it has not heard for twelve seconds.
t.run_seconds(20)
assert(lamp().color == RED, "the warning is repeated and stands: " .. lamp().color)

-- 3. ITS LIMITS ARE THE ONLY JUDGE. With none it lets the light go, and a leak
-- in the room itself changes nothing until it has them back.
t.use_item(p, assert(t.target_at(p, 10, 2, "air_alarm")), "secondary")
t.run_ticks(3)
t.click(p, 10, 2, assert(t.target_at(p, 10, 2, "air_alarm")))
t.run_ticks(2)
ui_controls.details(p)
ui_controls.script_action(p, "preset_no_checks")
t.run_seconds(4)
assert(danger(10) == "none", "an alarm that checks nothing is calm")
assert(lamp().color == tube, "and lets the light go: " .. lamp().color)
assert(t.foul_room(8, 1, "plasma", 5.0), "a leak in the room")
t.run_seconds(4)
assert(lamp().color == tube, "nobody minds it: " .. lamp().color)
ui_controls.script_action(p, "preset_standard")
t.run_seconds(4)
assert(danger(10) == "hazard" and lamp().color == RED, "and now it is red: " .. lamp().color)

assert(#t.ledger_rows("disl_fault") == 0, "no program faulted")
assert(#t.script_errors() == 0, "and no handler raised")
