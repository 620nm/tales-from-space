-- Two stock alarm files, one powered leaf on a separate breaker. Change
-- real alarm limits through the panel while the door's power comes and goes.
local power = require("@helpers/power")
local ui = require("@helpers/ui_controls")

local function bench(program: string?): ()
    local slot = if program then ', "file.override": true, "program.alarm": "override"' else ""
    t.world(string.format([==[(
    name: "Firelock orders",
    files: {
        "override": (name: "override", ext: "disl", body: r#"
%s
"#),
    },
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [(
        rows: [
            "##########",
            "#........#",
            "#g..o#..g#",
            "##########",
        ],
        structures: [
            (2, 2, "apc"),
            (3, 2, "access_point", { "device_link_1": "network_card", "mount": "south" }),
            (2, 1, "air_alarm", { "device_link_1": "network_card", "locked": false, "mount": "north"%s }),
            (4, 1, "air_alarm", { "device_link_1": "network_card", "locked": false, "mount": "north" }),
            (6, 1, "firelock"),
            (7, 2, "apc"),
            (3, 1, "player_spawn", { "jobs": "engineer" }),
            (5, 1, "player_spawn", { "jobs": "assistant" }),
        ],
        items: [(5, 1, "crowbar")],
        links: [
            (3, 2, 2, 1),
            (3, 2, 4, 1),
            (3, 2, 6, 1, (child: Some((kind: Structure, index: 0, interface: 0)))),
        ],
        conduits: [
            (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 7, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 8, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
        ],
    )],
    roof: ["..........", "..........", "..........", ".........."],
)]==], program or "return {}", slot), 0)
    t.set_environment({ sink_k = 293.15, insolation = 0 })
    t.set_round_flag("lunatic/tfs:breathing", false)
end

bench(nil)
local engineer = t.join("engineer")
local assistant = t.join("assistant")
t.run_seconds(5)

-- Each alarm requests the leaf recheck before it records its own order. The
-- later alarm's request must remain between the two order writes.
local alarm_orders: { number } = {}
for _, row in t.ledger_rows("entity_field_set") do
    if row.key == "lunatic/tfs:air_alarm_firelocks" then
        alarm_orders[#alarm_orders + 1] = row.seq
    end
end
local requeued_between = false
for _, row in t.ledger_rows("timer_scheduled") do
    if
        row.timer == "lunatic/tfs:firelock_recheck"
        and #alarm_orders >= 2
        and alarm_orders[1] < row.seq
        and row.seq < alarm_orders[2]
    then
        requeued_between = true
    end
end
assert(#alarm_orders >= 2 and requeued_between, "each alarm requeues the leaf before recording its order")

local function door(): SpecDoorState
    return assert(t.door_at(6, 1))
end
local function click(): ()
    t.click(assistant, 6, 1, assert(t.target_at(assistant, 6, 1, "firelock")))
    t.run_seconds(2)
end
local function panel(x: number): ()
    t.click(engineer, x, 1, assert(t.target_at(engineer, x, 1, "air_alarm")))
    t.run_ticks(2)
    ui.details(engineer)
end
local function pressure(input: string): ()
    ui.script_input(engineer, "set_threshold", "pressure " .. input)
    t.run_seconds(4)
end
local function level(x: number): unknown
    return ui.record(assert(t.structure_at(x, 1)).fields["lunatic/tfs:air_alarm_status"]).danger
end
local function charge(amount: number): ()
    t.set_store_charge(7, 2, amount)
    power.pass()
    power.pass()
    t.run_seconds(5)
end

assert(door().powered and door().open and not door().latches.alarm, "starts clear and open")
panel(2)
pressure("warning_min 110")
assert(level(2) == "warning" and door().open and not door().latches.alarm, "yellow does not shutter")
power.cut({ { 8, 2 } }, { { 7, 2 } })
pressure("hazard_min 105")
assert(level(2) == "hazard" and level(4) == "none", "only the first alarm detects danger")
assert(not door().powered and door().open, "a live alarm cannot force a dark motor")
charge(1)
assert(door().powered and not door().open and door().latches.alarm, "the standing hazard reaches a reconnected motor")
assert(#t.ledger_rows("DoorOperation") == 1, "the other alarm's clear does not fight the closure")

-- A bump and a hand cannot override the alarm. A crowbar holds it until
-- the user steps away, whereupon the next sweep enforces the same order.
click()
t.move(assistant, "east")
t.run_seconds(2)
assert(t.pos(assistant) == 5 and not door().open, "the firelock refuses hands and bumps")
t.click(assistant, 5, 1, assert(t.target_at(assistant, 5, 1, "crowbar")))
t.run_ticks(2)
assert(t.hands(assistant).held == "crowbar")
t.use_item(assistant, assert(t.target_at(assistant, 6, 1, "firelock")), "secondary")
t.run_seconds(2)
assert(door().open, "a secondary pry gives time to cross")
t.run_seconds(5)
assert(not door().open and not door().moving, "a secondary pry lets go even while the user stays nearby")
assert(t.hands(assistant).held == "crowbar", "the user retains the tool")
click()
assert(door().open, "a primary pry raises the firelock again")
t.run_seconds(4)
assert(door().open and door().latches.alarm, "an adjacent crowbar user holds the live firelock open")
t.move(assistant, "west")
t.run_seconds(5)
assert(t.pos(assistant) == 4 and not door().open, "the alarm shuts it again when released")

-- Transfer the hazard to the other alarm. Losing one cause must never
-- initiate even a brief opening while another alarm requests closure.
t.ui_close(engineer)
t.tick()
panel(4)
pressure("warning_min 110")
pressure("hazard_min 105")
assert(level(4) == "hazard")
local orders = #t.ledger_rows("DoorOperation")
t.ui_close(engineer)
t.tick()
panel(2)
ui.script_input(engineer, "reset_threshold", "pressure")
t.run_seconds(5)
assert(level(2) == "none" and level(4) == "hazard")
assert(not door().open and #t.ledger_rows("DoorOperation") == orders, "the second hazard keeps the seal")

charge(0)
assert(not door().powered)
t.ui_close(engineer)
t.tick()
panel(4)
pressure("hazard_min 95")
assert(level(4) == "warning" and not door().open, "the last hazard clears while the door is dark")
charge(1)
assert(door().powered and door().open and not door().latches.alarm, "a clear survives the outage")
t.move(assistant, "east")
t.run_seconds(1)
click()
t.run_seconds(5)
assert(not door().open and not door().latches.alarm, "clear air leaves a manual closure alone")
local manual = #t.ledger_rows("DoorOperation")
pressure("hazard_min 105")
assert(door().latches.alarm, "a manual closure still displays the alarm")
pressure("hazard_min 95")
assert(not door().open and not door().latches.alarm and #t.ledger_rows("DoorOperation") == manual,
    "a manual closure survives a complete hazard and recovery")
assert(#t.script_errors() == 0, "no script errors")

-- A replacement file can order a closure without reporting a hazard,
-- and release it even while the box's own manual alert is lit.
bench('return { firelocks = if event.manual then "open" else "close" }')
engineer = t.join("engineer")
t.run_seconds(6)
assert(level(2) == "none" and not door().open, "the replacement file controls the door independently")
panel(2)
ui.script_action(engineer, "alarm_trigger")
t.run_seconds(5)
assert(level(2) == "hazard" and door().open, "the custom open wins over the local lamp")
assert(#t.script_errors() == 0, "the custom program runs cleanly")

bench('return { firelocks = "close", toxic = true }')
engineer = t.join("engineer")
t.run_seconds(6)
panel(2)
local window = ui.state(engineer)
local view = if type(window.script) == "table" then ui.record(window.script) else window
assert(ui.record(view.data).program_faulted == true, "the panel reports the malformed answer")
assert(door().open and not door().latches.alarm, "a malformed reply cannot issue even a valid motor order")
