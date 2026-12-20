-- Staff choose the pack observer body, which streams its declared sprite to
-- its owner (`content/bodies/observer.luau`).
local ui_controls = require("@helpers/ui_controls")

local MAP = [==[(
    name: "observer bay",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn"), (2, 1, "player_spawn"), (3, 1, "player_spawn")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==]

local COUNTDOWN = 120

t.world(MAP, 7, "space_station")
local profile = string.format("%064x", 77)
local staff = t.connect(profile)
assert(t.staff_grant(staff, "control"), "control is a staff permission")
t.disconnect(staff)
staff = t.connect(profile)
assert(t.prepare(staff, { name = "Ada Lovelace", choices = { ranked = { "engineer" }, fallback = false } }))
assert(t.ready(staff))
t.preparation_steps(COUNTDOWN * t.tick_hz())
assert(t.round_status().phase == "playing", "the cohort is admitted")
assert(assert(t.body(staff)).plan == "human", "staff start in their own body")
assert(t.ui(staff, "observe") ~= nil, "staff have the observer action")

ui_controls.press(staff, "/action/0")
t.run_ticks(4)
local observer = assert(t.body(staff))
assert(observer.plan == "observer" and observer.animate, "staff explicitly enter the pack observer body")

local seen = t.seen(staff)
assert(seen.kind ~= "unseen", "the observer is streamed to its owner")
local has_pack_sprite = false
for _, layer in ipairs(seen.layers) do
    if layer.sprite == "ghost" then
        has_pack_sprite = true
        break
    end
end
assert(has_pack_sprite, "the owner's observer view contains the pack body's ghost sprite")
assert(#t.script_errors() == 0, "the observer handlers run clean")
