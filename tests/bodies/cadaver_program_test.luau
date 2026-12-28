-- The program in a cadaver chamber chooses the lamp and the alert, and may not
-- say everything: whoever is alive inside, the chamber keeps its plain shut
-- face, whatever the program asks for. One that is no use leaves the stock lamp
-- (content/lib/closets/chamber_watch.luau).
local clock = require("@helpers/clock")
local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")
local ui_files = require("@helpers/ui_files")

local WORLD = [==[(
    name: "chamber program",
    files: {
        "guest": (name: "guest", ext: "disl", body: r#"%s"#),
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
                "#.....#",
                "#G.o..#",
                "#######",
            ],
            items: [(2, 2, "headset"), (1, 1, "laptop")],
            structures: [
                (1, 1, "player_spawn", { "jobs": "medic" }),
                (3, 2, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "cadaver_chamber", { "file.guest": true, "program.chamber": "guest" }),
                (2, 3, "apn"),
            ],
            conduits: [
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
)]==]

local function state(): string
    return assert(assert(t.structure_at(2, 1)).state)
end
-- Works the chamber's door and waits out one look at its contents.
local function work_door(who: number)
    t.click(who, 2, 1, assert(t.target_at(who, 2, 1, "cadaver_chamber")))
    t.run_ticks(clock.deadline_ticks(1.0) + 2)
end

-- ---- a program that always asks for the body lamp and never the alert ----
t.world(WORLD:format('return { lamp = "bodies", alert = false }'), 7)
local attendant = t.join("medic")
local patient = t.join("assistant")
t.tick()

work_door(attendant)
work_door(attendant)
assert(state() == "closed_bodies", "it has the lamp for a headset: " .. state())

work_door(attendant)
t.move(patient, "west")
t.run_ticks(4)
t.rest(patient)
t.run_ticks(2)
local _ = t.sounds(attendant)
work_door(attendant)
assert(state() == "closed", "somebody alive inside leaves it dark: " .. state())
assert(table.find(t.sounds(attendant), "cadaver_alert") == nil, "and it asked for no alert")

t.set_health(patient, { brute = 400 })
t.run_ticks(clock.deadline_ticks(1.0) + 2)
assert(state() == "closed_bodies", "and once they stop, the lamp it asks for: " .. state())
assert(#t.script_errors() == 0, "the chamber's handlers run cleanly")

-- ---- a program that stops ------------------------------------------------
t.world(WORLD:format("local nothing = nil return nothing.lamp"), 7)
attendant = t.join("medic")
t.tick()
work_door(attendant)
work_door(attendant)
assert(state() == "closed_items", "the stock lamp stands in: " .. state())
assert(#t.ledger_rows("disl_fault") > 0, "for a program that did stop")

-- Emptied and shut, it asks its program nothing, and still stops calling it
-- broken once somebody has changed it.
work_door(attendant)
t.click(attendant, 2, 2, assert(t.target_at(attendant, 2, 2, "headset")))
t.run_ticks(2)
assert(t.hands(attendant).held == "headset", "the slab is cleared")
t.drop(attendant)
t.run_ticks(2)
work_door(attendant)
assert(state() == "closed", "and the chamber shut on nothing")
laptop.ready(attendant, 1, 1)
laptop.connect(attendant, 2, 1, "cadaver_chamber")
local function fault(): unknown
    local script = ui_controls.record(laptop.ui(attendant).script)
    return ui_controls.record(script.data).fault
end
assert(fault() == "chamber", "the laptop says the program failed")
local guest: ui_files.FileRow? = nil
for _, row in ui_controls.rows(laptop.ui(attendant).files) do
    local uid = row.uid
    if row.store == "host" and row.name == "guest" and (type(uid) == "string" or type(uid) == "number") then
        guest = { store = "host", uid = uid }
    end
end
ui_files.press(attendant, assert(guest, "the program is a file on the chamber"), "open")
t.run_seconds(0.5) -- the pacing window on text acts
ui_files.save(attendant, 'return { lamp = "items", alert = false }')
t.run_seconds(8)
assert(fault() == nil, "and no longer does once it is fixed")
assert(#t.script_errors() == 0, "the chamber's handlers run cleanly")
