-- A wall sensor joins an access point and reads its own tile, and the air
-- alarm beside it on that hub reads that tile too.
local MAP = [==[
(
    name: "Sensor Shelf",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'A': (composition: (components: [(component: "station_base")])),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: ["#####","#..o#","#GA.#","#...#","#####"],
            painted: [],
            structures: [
                (1, 1, "player_spawn", { "jobs": "assistant" }),
                (2, 1, "access_point", { "device_link_1": "network_card", "file.airlock_controller": true, "program.controller": "airlock_controller", "mount": "north" }),
                (2, 3, "air_alarm", { "lock_access": "station.engineering", "device_link_1": "network_card", "mount": "south" }),
                (1, 1, "air_sensor", { "mount": "north" }),
                (2, 2, "apn"),
            ],
            links: [(2, 1, 1, 1), (2, 1, 2, 3)],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            items: [(1, 1, "laptop")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
        ".....",
    ],
    blends: {},
)
]==]
local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")
t.set_round_flag("lunatic/tfs:breathing", false)
t.world(MAP, 0)
local operator = t.join("assistant")
t.run_seconds(1.0)

-- The hub takes the instrument: at least one acceptance, no refusal.
-- (The lock's own program faults here on purpose: one sensor is not
-- two leaves, a fan and two buttons, so the count refuses it.)
local accepted = #t.ledger_rows("link_accepted")
assert(accepted >= 1, "the access point takes the sensor class")
assert(#t.ledger_rows("link_denied") == 0, "no refusal")

-- Self-sensing: the tile it hangs on, read live.
assert(t.hazard_level(1, 1) == "none", "the room reads calm")
assert((t.room_pressure(1, 1) or 0) >= 85, "the room holds pressure")

-- The hub holds two things, the instrument and the alarm: an alarm is one more
-- endpoint on it and holds nobody itself.
laptop.ready(operator, 1, 1)
laptop.connect(operator, 2, 1, "access_point")
laptop.unlock(operator)
t.run_ticks(2)
local held = 0
for _, row in ipairs(ui_controls.rows(laptop.ui(operator).toggles or {})) do
    local subject = row.subject
    local is_laptop = type(subject) == "table" and (subject :: { name: unknown }).name == "laptop"
    if row.field == "link_drop" and not is_laptop then
        held += 1
    end
end
assert(held == 2, "the hub holds the sensor and the alarm: " .. held)
laptop.close(operator)

-- A leak on the sensor's tile, two away from the alarm, is the alarm's news.
local function danger(): string
    local alarm = assert(t.structure_at(2, 3), "the alarm hangs there")
    local status = ui_controls.record(alarm.fields["lunatic/tfs:air_alarm_status"])
    return ui_controls.text(status.danger)
end
assert(danger() == "none", "the alarm reads well: " .. danger())
assert(t.foul_room(1, 1, "plasma", 1.0), "a leak by the sensor")
t.run_seconds(2.5)
assert(danger() == "hazard", "the alarm reads the sensor's tile: " .. danger())
