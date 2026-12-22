-- A fixture panel changes the seated observer's acting fact while a pump document is open.
local ui_controls = require("@helpers/ui_controls")

t.world(
    [==[(
    name: "observer machine UI bay",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["#####", "#...#", "#...#", "#...#", "#####"],
            conduits: [
                (x: 1, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [(1, 2, "player_spawn"), (1, 3, "pump"), (3, 3, "apn")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
)]==],
    7,
    "free_build"
)

local profile = string.format("%064x", 4184)
local staff = t.connect(profile)
assert(t.staff_grant(staff, "control"))
t.disconnect(staff)
staff = t.connect(profile)
t.tick()
ui_controls.press(staff, "/action/0", nil, assert(t.ui_document(staff, "observe")))
t.run_ticks(4)
assert(assert(t.body(staff)).plan == "observer", "staff now ride the observer")

local fixture = assert(t.ui_document(staff, "observer_gate"))
ui_controls.press(staff, "/action/0", nil, fixture)
t.click(staff, 1, 3, assert(t.target_at(staff, 1, 3, "pump")))
t.tick()
local machine = assert(t.ui_document(staff), "the acting observer opened the pump screen")
ui_controls.toggle(staff, "on")
t.run_ticks(2)
assert(assert(t.structure_at(1, 3)).state == "running", "the pump switch works from this body")

ui_controls.press(staff, "/action/1", nil, fixture)
local live = assert(t.ui_document(staff), "the machine document remains open when acting stops")
assert(live.document == machine.document and live.generation == machine.generation)
local before = #t.ledger_rows("ClaimRefused")
ui_controls.toggle(staff, "on")
local refusals = t.ledger_rows("ClaimRefused")
assert(#refusals == before + 1, "the live machine UiAct must record a refusal")
local refusal = refusals[before + 1]
assert(refusal.claim == "ui_act" and refusal.why == "body_does_not_act", "the native acting gate refused the press")
assert(assert(t.structure_at(1, 3)).state == "running", "the refused press leaves the pump running")
