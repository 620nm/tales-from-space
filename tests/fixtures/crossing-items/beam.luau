local ui_controls = require("@helpers/ui_controls")

-- The copied spec pack's fixture emitter fires the `beam` crossing through
-- glazed glass; the SMG's shot crossing does not.
t.world(
    [==[(
    name: "beam crossings",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'w': (composition: (components: [(component: "station_base"), (component: "floor_tiles"), (component: "grille"), (component: "window_pane")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["#########", "#...w...#", "#########"],
            structures: [
                (1, 1, "player_spawn", { "jobs": "assistant" }),
                (6, 1, "player_spawn", { "jobs": "medic" }),
            ],
            items: [(1, 1, "laser_emitter"), (1, 1, "smg")],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
    ],
)]==],
    0,
    "space_station"
)

local shooter = t.join("assistant")
local target = t.join("medic")
t.tick()

local function burn(): number
    return ui_controls.number(t.health(target).burn)
end

local function brute(): number
    return ui_controls.number(t.health(target).brute)
end

local function consumed(proto: string): number
    local count = 0
    for _, row in ipairs(t.ledger_rows("item_consumed")) do
        if row.proto == proto then
            count += 1
        end
    end
    return count
end

assert(
    t.seen(shooter, t.body_id(target)).kind ~= "unseen",
    "the target behind glass is visible"
)

t.click(shooter, 1, 1, assert(t.target_at(shooter, 1, 1, "laser_emitter")))
t.run_ticks(2)
assert(t.hands(shooter).held == "laser_emitter", "the laser emitter is in hand")

local target_body = t.body_target(shooter, target)
local laser_ready = false
for _, hint in ipairs(t.action_hints(shooter, target_body)) do
    if hint.id == "fire_laser" and hint.gesture == "primary" then
        laser_ready = hint.available and hint.group == "action"
            and ui_controls.label_reference(hint.label) == "lunatic/tfs:ui.affordance.fire_laser"
        break
    end
end
assert(laser_ready, "the held emitter offers Fire laser through the pane")
t.click(shooter, 6, 1, target_body)
t.run_ticks(6)
assert(burn() > 0, "the beam crosses glazed glass")
assert(consumed("laser_emitter") == 1, "one beam charge is spent")

t.drop(shooter)
t.run_ticks(2)
t.click(shooter, 1, 1, assert(t.target_at(shooter, 1, 1, "smg")))
t.run_ticks(2)
assert(t.hands(shooter).held == "smg", "the SMG is in hand")

t.click(shooter, 6, 1, t.body_target(shooter, target))
t.run_ticks(6)
assert(brute() == 0, "the SMG shot does not cross the same glass")
assert(consumed("smg") == 0, "the refused shot spends no charge")
assert(#t.script_errors() == 0, "no handler raised")
