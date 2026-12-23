-- A laptop held to a box locked by its own latch, an air alarm or an area power
-- control: it is refused in the box's words, opens once somebody has unlocked
-- it, and shuts with the lock. Nothing else keeps the box's files from a
-- stranger (content/lib/laptop_contact.luau). What the alarm's page does is the
-- alarm's own; a network lock is laptop_contact_test.luau's.
local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")
local record = ui_controls.record

local APC_X, ALARM_X = 3, 4
t.world(
    [==[(
    name: "locked boxes",
    files: {
        "stops": (name: "stops", ext: "disl", body: r#"error("no")"#),
    },
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#G..o.#",
                "#######",
            ],
            structures: [
                (3, 2, "player_spawn"),
                (2, 2, "apn"),
                (3, 1, "apc", { "mount": "north", "file.stops": true, "program.power": "stops" }),
                (4, 1, "air_alarm", { "mount": "north", "device_link_1": "network_card" }),
            ],
            items: [(3, 2, "laptop")],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
)]==],
    0
)
local p = t.join()
t.run_seconds(5)
laptop.ready(p, 3, 2)

local function heard(needle: string): boolean
    for _, line in t.messages(p) do
        if string.find(line, needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end
local function throw_lock(x: number, id: string): ()
    t.run_seconds(0.5)
    t.use_item(p, assert(t.target_at(p, x, 1, id)), "secondary")
    t.run_ticks(3)
end
local function page(ui: ui_controls.Record): ui_controls.Record
    return record(record(ui.script).data)
end

for _, box in {
    { x = APC_X, id = "apc", words = "The cover is locked." },
    { x = ALARM_X, id = "air_alarm", words = "Unlock the air alarm interface first." },
} do
    local x, id = box.x, box.id
    assert(laptop.connect(p, x, 1, id) == nil, "a locked " .. id .. " opens to no laptop")
    assert(heard(box.words), "and says so: " .. box.words)
    assert(t.ui(p) == nil, "nor does its own window open")

    throw_lock(x, id)
    local ui = assert(laptop.connect(p, x, 1, id), "an unlocked " .. id .. " does")
    assert(#ui_controls.rows(ui.program_slots) == 1, "on its program")
    assert(#ui_controls.rows(ui.files) >= 1, "and its files")

    if id == "air_alarm" then
        -- Its own page is there, and what is set on it shows at once.
        t.run_seconds(0.5)
        ui_controls.script_input(p, "set_threshold", "pressure warning_min 60", "programming")
        t.run_ticks(2)
        local alarm = record(page(laptop.ui(p)).alarm)
        assert(ui_controls.rows(alarm.limits)[1].changed == true, "the limit set shows as changed")
    else
        assert(page(ui).fault == "box", "its program is no use, and the window knows")
    end
    local scope = t.ui_document(p, "programming")
    ui_controls.press(p, "/workspace/programs", nil, scope)
    if id == "apc" then
        ui_controls.node(p, "/programs/failed", scope)
    end

    -- The press that empties the slot, kept from the open window and sent once
    -- the lock is shut.
    local unload = ui_controls.node(p, "/program/0/unload", scope).id
    local running = assert(ui_controls.rows(ui.program_slots)[1].uid, "a program is in the slot")
    throw_lock(x, id)
    assert(t.ui(p, "programming") == nil, "the window shuts with the lock")
    assert(not pcall(function()
        t.ui_press(p, unload)
    end), "and takes no more presses")
    t.run_ticks(2)
    assert(laptop.connect(p, x, 1, id) == nil, "and stays shut")

    throw_lock(x, id)
    ui = assert(laptop.connect(p, x, 1, id), "unlocked, it opens again")
    assert(ui_controls.rows(ui.program_slots)[1].uid == running, "on the same program")
    laptop.close(p)
end
assert(#t.script_errors() == 0, "the laptop's handlers run cleanly")
