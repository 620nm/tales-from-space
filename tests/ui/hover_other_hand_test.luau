-- The hover card of the ACTIVE-hand item names what the use-other-hand key
-- (`use_other`) would do with the item in the other hand: one `other` row
-- whose second line reads "In other hand". Either way round, a floppy and a
-- laptop offer the laptop's `insert_disk` (items/laptop.luau, a receiver row
-- judged with the floppy as `held`).
local ui_controls = require("@helpers/ui_controls")

t.world(
    [==[(
    name: "other hand desk",
    legend: {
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
            structures: [(1, 1, "player_spawn")],
            // Both within reach of the spawn: `t.target_at` picks by prototype.
            items: [(2, 1, "laptop"), (2, 1, "floppy_disk")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    0
)

local p = t.join()
t.tick()

local function take(x: number, id: string)
    t.click(p, x, 1, assert(t.target_at(p, x, 1, id)))
    t.run_ticks(2)
    assert(t.hands(p).held == id, "picked up " .. id .. "; hands=" .. tostring(t.hands(p).held))
end

-- The `other` rows on a held item's card, by hand role.
local function other_rows(role: string)
    local hands = t.hands(p)
    local hand: number = if role == "active" then hands.active - 1 else 2 - hands.active
    local rows: { SpecActionDescriptor } = {}
    local inventory: SpecItemSite = {
        Seat = {
            owner = { root = "Body", path = {} },
            seat = if hand == 0 then "left_grasper" else "right_grasper",
            at = { Index = 0 },
        },
    }
    local target: SpecActionTarget = { Inventory = inventory }
    for _, action in ipairs(t.action_hints(p, target)) do
        if action.gesture == "other" then
            table.insert(rows, action)
        end
    end
    return rows
end

-- `partner` names the OTHER hand's item, pictured whichever way round the
-- pair resolved (a sprite fragment: the floppy's variants vary its name).
local function assert_insert(rows: { SpecActionDescriptor }, partner: string, why: string)
    assert(#rows == 1, why .. ": one other-hand row, got " .. #rows)
    local row = rows[1]
    assert(row.id == "other/insert_disk", why .. ": id " .. tostring(row.id))
    assert(
        ui_controls.label_reference(row.label, "pack") == "lunatic/tfs:ui.affordance.insert_disk",
        why .. ": label"
    )
    assert(row.available, why .. ": available")
    assert(
        ui_controls.label_reference(row.detail, "engine") == "engine.action.other_hand",
        why .. ": detail line"
    )
    assert(row.implement ~= nil, why .. ": the partner is pictured")
    local sprite = tostring(row.implement.sprite)
    assert(
        string.find(sprite, partner, 1, true) ~= nil,
        why .. ": pictures the other hand's " .. partner .. ", got " .. sprite
    )
end

take(2, "floppy_disk")
assert(#other_rows("active") == 0, "an empty other hand offers no other-hand row")

t.swap_hands(p)
t.run_ticks(2)
take(2, "laptop")
assert_insert(other_rows("active"), "floppy", "laptop active, floppy other")
assert(#other_rows("other") == 0, "the other-hand item's card shows ordinary rows only")

t.swap_hands(p)
t.run_ticks(2)
assert(t.hands(p).held == "floppy_disk", "the floppy is active again")
assert_insert(other_rows("active"), "laptop", "floppy active, laptop other")
