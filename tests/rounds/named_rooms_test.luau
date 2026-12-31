-- Named rooms end-to-end verification across alarms, firelocks, shuttles,
-- crew records, and radiation alarms:
--   1. Fire, air alarm, and firelock in a named room broadcast the room name
--      and record `area` on `lunatic/tfs:fire_count`.
--   2. Ship rooms on the arrival courier keep their names (`Courier cabin`,
--      `Courier helm`, `Courier engines`) across flight from `terminal_a` to
--      `apron_a` in `maps/shuttle_yard.ron`.
--   3. The crew record UI shows a crewman's live room name and updates when
--      they walk into an adjacent named room.
--   4. The `radiation_alarm` in `maps/radiation_demo.ron` broadcasts `Hot room`
--      when a radiation storm trips it to hazard.

local ui_controls = require("@helpers/ui_controls")

type WalkDirection = "north" | "south" | "east" | "west"

local function format_script_errors(errors: { SpecScriptError }): string
    local parts: { string } = {}
    for _, err in errors do
        parts[#parts + 1] = err.file .. ": " .. err.why .. " (x" .. tostring(err.count) .. ")"
    end
    return table.concat(parts, "; ")
end

local function assert_no_script_errors(stage: string): ()
    local errors = t.script_errors()
    assert(#errors == 0, stage .. ": unexpected script errors: " .. format_script_errors(errors))
end

local function has_message(messages: { string }, needle: string): boolean
    for _, line in messages do
        if string.find(line, needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function has_message_both(messages: { string }, first: string, second: string): boolean
    for _, line in messages do
        if string.find(line, first, 1, true) ~= nil and string.find(line, second, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function has_area_name(list: { SpecArea }, want: string): boolean
    for _, area in list do
        if area.name == want then
            return true
        end
    end
    return false
end

local function area_names(list: { SpecArea }): string
    local names: { string } = {}
    for _, area in list do
        names[#names + 1] = area.name
    end
    return table.concat(names, ", ")
end

local function step_dir(player: number, dir: WalkDirection, want_x: number, want_y: number): ()
    t.move(player, dir)
    t.run_seconds(0.5)
    local px, py = t.pos(player)
    assert(
        px == want_x and py == want_y,
        "expected player at ("
            .. tostring(want_x)
            .. ", "
            .. tostring(want_y)
            .. "), got ("
            .. tostring(px)
            .. ", "
            .. tostring(py)
            .. ")"
    )
end

local function pass_airlock(
    player: number,
    door_x: number,
    door_y: number,
    dir: WalkDirection,
    exit_x: number,
    exit_y: number
): ()
    local door = assert(
        t.door_at(door_x, door_y),
        "expected airlock at (" .. tostring(door_x) .. ", " .. tostring(door_y) .. ")"
    )
    if not door.open then
        t.move(player, dir)
        t.run_seconds(0.8)
        local after_bump = t.door_at(door_x, door_y)
        assert(after_bump ~= nil and after_bump.open, "airlock opened on bump")
    end
    step_dir(player, dir, door_x, door_y)
    step_dir(player, dir, exit_x, exit_y)
end

-- ---------------------------------------------------------------------------
-- 1. FIRE, AIR ALARM, AND FIRELOCK NAME THEIR ROOM; `fire_count` LOGS `area`.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "Named room fire and alarms",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'W': (composition: (components: [(component: "station_base"), (component: "grille"), (component: "reinforced_window_pane")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [(
        rows: [
            "#########",
            "#..W....#",
            "#.oW...g#",
            "#########",
        ],
        tagged_areas: [
            (key: "hot_room", name: (key: "lunatic/tfs:area.hot_room.name"), priority: 10, spans: [(y: 1, x0: 1, x1: 6), (y: 2, x0: 1, x1: 6)], tags: ["room"], kind: "room", fields: {"department": "science"}),
        ],
        painted: [
            (1, 1, "burning_mix"),
            (2, 1, "burning_mix"),
            (1, 2, "burning_mix"),
            (2, 2, "burning_mix"),
        ],
        structures: [
            (5, 2, "player_spawn", { "jobs": "engineer" }),
            (1, 1, "air_alarm", { "device_link_1": "network_card", "mount": "north" }),
            (5, 1, "firelock"),
            (6, 2, "apn"),
        ],
        links: [
            (6, 2, 1, 1),
            (6, 2, 5, 1, (child: Some((kind: Structure, index: 0, interface: 0)))),
        ],
        conduits: [
            (x: 7, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 6, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
    )],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
    ],
    blends: {
        "burning_mix": (
            rows: [("plasma", 10.0), ("o2", 14.0)],
            temperature_k: 700.0,
            amount: per_m3,
        ),
    },
)]==],
    0
)
t.set_environment({ sink_k = 293.15, insolation = 0 })
t.set_round_flag("lunatic/tfs:breathing", false)

local engineer = t.join("engineer")
t.tick()
assert(t.target_at(engineer, 1, 1, "air_alarm") ~= nil, "engineer sees the air alarm through the window")
assert(t.target_at(engineer, 5, 1, "firelock") ~= nil, "engineer sees the linked firelock")

t.run_seconds(8)

local alarm_leaf = assert(t.door_at(5, 1), "linked firelock stands at (5, 1)")
assert(not alarm_leaf.open and alarm_leaf.latches.alarm, "firelock closed and latched on alarm")

local room_messages = t.messages(engineer)
assert(
    has_message_both(room_messages, "Danger!", "Hot room"),
    "air alarm broadcast must name Hot room; heard: " .. table.concat(room_messages, " | ")
)
assert(
    has_message(room_messages, "Firelock alarm triggered in Hot room!"),
    "firelock alarm broadcast must name Hot room; heard: " .. table.concat(room_messages, " | ")
)

local saw_hot_room_fire = false
for _, row in t.ledger_rows("lunatic/tfs:fire_count") do
    local fields = ui_controls.record(row.fields)
    if fields.kind == "fires_lit" and fields.area == "Hot room" then
        saw_hot_room_fire = true
    end
end
assert(saw_hot_room_fire, "lunatic/tfs:fire_count must record area == Hot room for ignited fire")
assert_no_script_errors("proof 1 fire and alarms")

-- ---------------------------------------------------------------------------
-- 2. SHIP ROOMS KEEP THEIR NAMES AFTER FLIGHT (`maps/shuttle_yard.ron`).
-- ---------------------------------------------------------------------------
-- Arrival courier (`content/regions/arrival_courier.region`) has reference
-- `(3, 0, 0)` facing North:
--   * helm at local `(2, 3, 0)` -> offset `(-1, +3)`
--   * cabin aisle at local `(3, 5, 0)` -> offset `(0, +5)`
--   * engines at local `(3, 10, 0)` -> offset `(0, +10)`
-- In `maps/shuttle_yard.ron`:
--   * `terminal_a` reference is `(10, 9, 2)` facing North
--   * `apron_a` reference is `(10, 30, 0)` facing North
t.world_file("shuttle_yard.ron", 0, "free_build")
local yard_player = t.join()
t.run_seconds(1)

local pre_cabin = t.areas_at(10, 14, 2)
local pre_helm = t.areas_at(9, 12, 2)
local pre_engines = t.areas_at(10, 19, 2)
assert(
    has_area_name(pre_cabin, "Courier cabin"),
    "courier cabin at terminal_a before launch, got: " .. area_names(pre_cabin)
)
assert(
    has_area_name(pre_helm, "Courier helm"),
    "courier helm at terminal_a before launch, got: " .. area_names(pre_helm)
)
assert(
    has_area_name(pre_engines, "Courier engines"),
    "courier engines at terminal_a before launch, got: " .. area_names(pre_engines)
)

-- Wait for the automatic arrival courier flight (`9 s` hold + `15 s` transit).
t.run_seconds(26)

local landed_on_apron = false
for _, row in t.ledger_rows("region_moved") do
    if row.placement == "arrivals" and row.target_site == "apron_a" then
        landed_on_apron = true
    end
end
assert(landed_on_apron, "arrival courier completed flight across ship_flight to apron_a")

local post_cabin = t.areas_at(10, 35, 0)
local post_helm = t.areas_at(9, 33, 0)
local post_engines = t.areas_at(10, 40, 0)
assert(
    has_area_name(post_cabin, "Courier cabin"),
    "courier cabin keeps name at apron_a after flight, got: " .. area_names(post_cabin)
)
assert(
    has_area_name(post_helm, "Courier helm"),
    "courier helm keeps name at apron_a after flight, got: " .. area_names(post_helm)
)
assert(
    has_area_name(post_engines, "Courier engines"),
    "courier engines keeps name at apron_a after flight, got: " .. area_names(post_engines)
)
assert(
    not has_area_name(t.areas_at(9, 12, 2), "Courier helm"),
    "courier helm left terminal_a after launch"
)
assert(t.pos(yard_player) ~= nil, "yard player remained in round during flight")
assert_no_script_errors("proof 2 shuttle room names")

-- ---------------------------------------------------------------------------
-- 3. CREW RECORD SHOWS LIVE ROOM NAME AND UPDATES ON MOVEMENT.
-- ---------------------------------------------------------------------------
local function read_first_crew_record_area(viewer: number): string
    local panel = ui_controls.record(assert(t.ui(viewer, "crew_record"), "crew_record UI opens"))
    local data = ui_controls.record(panel.data)
    local row = assert(data.row_001, "crew_record lists the joined crewman")
    local ref = ui_controls.label_reference(row, "pack")
    assert(
        ref == "lunatic/tfs:ui.crew_record.entry_in_area"
            or ref == "lunatic/tfs:ui.crew_record.entry_untyped_in_area",
        "crew_record row must use an in-area entry label, got: " .. tostring(ref)
    )
    return assert(ui_controls.label_argument(row, "area", "plain"), "crew_record row includes area argument")
end

t.world(
    [==[(
    name: "Two named rooms crew record",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(
        rows: [
            "########",
            "#......#",
            "########",
        ],
        tagged_areas: [
            (key: "storeroom", name: (key: "lunatic/tfs:area.storeroom.name"), priority: 10, spans: [(y: 1, x0: 1, x1: 3)], tags: ["room"], kind: "room", fields: {"department": "supply"}),
            (key: "main_belt_hall", name: (key: "lunatic/tfs:area.main_belt_hall.name"), priority: 10, spans: [(y: 1, x0: 4, x1: 6)], tags: ["room"], kind: "room", fields: {"department": "cargo"}),
        ],
        structures: [
            (2, 1, "player_spawn", { "jobs": "medic" }),
        ],
    )],
    roof: [
        "........",
        "........",
        "........",
    ],
)]==],
    0
)

local medic = t.join("medic")
t.run_seconds(3)
assert(has_area_name(t.areas_at(medic), "Storeroom"), "medic starts in Storeroom")

t.unequip(medic, "id")
t.run_ticks(2)
assert(t.hands(medic).held == "id_medical", "medic holds medical ID card")
t.use_self(medic)
t.run_ticks(2)
assert(read_first_crew_record_area(medic) == "Storeroom", "crew record reports initial Storeroom")

t.ui_close(medic, "crew_record")
t.run_ticks(2)

step_dir(medic, "east", 3, 1)
step_dir(medic, "east", 4, 1)
step_dir(medic, "east", 5, 1)
assert(has_area_name(t.areas_at(medic), "Main belt hall"), "medic moved into Main belt hall")

t.use_self(medic)
t.run_ticks(2)
assert(
    read_first_crew_record_area(medic) == "Main belt hall",
    "crew record updates live room name to Main belt hall"
)
t.ui_close(medic, "crew_record")
assert_no_script_errors("proof 3 crew record live area")

-- ---------------------------------------------------------------------------
-- 4. RADIATION ALARM NAMES ITS ROOM (`maps/radiation_demo.ron`).
-- ---------------------------------------------------------------------------
t.world_file("radiation_demo.ron", 0, "free_build")
local demo_a = t.join()
local demo_b = t.join()
t.run_seconds(2)

local worker = demo_a
local ax, ay = t.pos(demo_a)
if not (ax == 13 and ay == 10) then
    worker = demo_b
end
local wx, wy = t.pos(worker)
assert(wx == 13 and wy == 10, "worker starts at (13, 10) in radiation_demo")

-- Walk into the hot room beside `radiation_alarm` at `(6, 6)` so the worker
-- has direct sight of the alarm's hazard broadcast.
step_dir(worker, "west", 12, 10)
step_dir(worker, "west", 11, 10)
step_dir(worker, "west", 10, 10)
pass_airlock(worker, 9, 10, "west", 8, 10)
step_dir(worker, "west", 7, 10)
step_dir(worker, "west", 6, 10)
step_dir(worker, "west", 5, 10)
step_dir(worker, "north", 5, 9)
step_dir(worker, "north", 5, 8)
step_dir(worker, "north", 5, 7)
step_dir(worker, "north", 5, 6)
assert(has_area_name(t.areas_at(worker), "Hot room"), "worker stands inside Hot room")
assert(t.target_at(worker, 6, 6, "radiation_alarm") ~= nil, "worker sees radiation_alarm at (6, 6)")

-- Drain prior messages, trigger a short radiation storm, and confirm the alarm
-- broadcasts its Hot room hazard warning.
t.messages(worker)
local storm = t.staff_action(worker, "lunatic/tfs:radiation_storm_cycle", {
    args = {
        warning_s = 2,
        ramp_s = 1,
        peak_s = 6,
        clear_s = 1,
    },
})
assert(storm.ok, "radiation_storm_cycle started cleanly: " .. tostring(storm.refused))
t.run_seconds(5.0)

local rad_alarm = assert(t.structure_at(6, 6), "radiation_alarm stands at (6, 6)")
assert(rad_alarm.state == "hazard", "radiation_alarm tripped to hazard during storm peak")
local rad_messages = t.messages(worker)
assert(
    has_message(rad_messages, "Radiation hazard alarm in Hot room!"),
    "radiation alarm broadcast must name Hot room; heard: " .. table.concat(rad_messages, " | ")
)
assert_no_script_errors("proof 4 radiation alarm room name")
