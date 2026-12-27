local ui_controls = require("@helpers/ui_controls")

-- Pack-driven build menu (`lib/material_build.luau`): arming/toggling recipes,
-- live `have` refresh when a timed build completes without reopening, and
-- disarming + closing the possession-bound window when the stack is dropped.
t.world(
    [==[(
    name: "build menu workshop",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#....#",
                "######",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [(2, 1, "metal"), (3, 1, "metal"), (1, 2, "metal")],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==],
    7
)

local function build_data(p: number): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(p), "build window is open"))
    assert(panel.document == "script", "pack script build document")
    local data = ui_controls.record(panel.data)
    assert(data.kind == "build", "pack build view")
    return data
end

local function recipe_index(data: ui_controls.Record, recipe: string): (number, ui_controls.Record)
    for index, row in ipairs(ui_controls.rows(data.recipes)) do
        if row.recipe == recipe then
            return index, row
        end
    end
    error("missing recipe in build window: " .. recipe)
end

local p = t.join()
t.tick()
t.click(p, 2, 1, assert(t.target_at(p, 2, 1, "metal")))
t.run_ticks(2)
assert(t.hands(p).held == "metal", "holding metal sheets")

-- Open the build window and check initial count and unarmed state.
t.use_self(p)
t.tick()
local data = build_data(p)
assert(data.armed == "", "build window starts unarmed")
local girder_idx, girder_row = recipe_index(data, "girder")
assert(girder_row.have == 30, "initial stack count is 30")

-- Arm girder, toggle it off, then re-arm it.
local girder_arm = "/recipe/" .. (girder_idx - 1) .. "/arm"
ui_controls.press(p, girder_arm)
t.tick()
assert(build_data(p).armed == "girder", "pressing girder arms it")

ui_controls.press(p, girder_arm)
t.tick()
assert(build_data(p).armed == "", "pressing armed recipe disarms it")

ui_controls.press(p, girder_arm)
t.tick()
assert(build_data(p).armed == "girder", "re-arming girder succeeds")

-- Keep a second build menu watched while an unopened stack moves. The
-- unrelated stack must not disturb either menu, and the first stack remains
-- armed for its placement below.
local q = t.join()
t.move(q, "east")
t.run_ticks(2)
t.click(q, 3, 1, assert(t.target_at(q, 3, 1, "metal")))
t.run_ticks(2)
t.use_self(q)
t.tick()
assert(build_data(q).armed == "", "second watched stack starts unarmed")

t.swap_hands(q)
t.tick()
t.click(q, 1, 2, assert(t.target_at(q, 1, 2, "metal")))
t.run_ticks(2)
assert(t.hands(q).held == "metal", "picked up the unopened stack")
t.drop(q)
t.run_ticks(2)
t.swap_hands(q)
t.run_ticks(2)
assert(
    build_data(p).armed == "girder",
    "unopened stack movement preserves the armed recipe"
)
assert(
    build_data(q).armed == "",
    "unopened stack movement leaves the other menu unarmed"
)

-- Place a timed girder (4s) while leaving the build window open: once the
-- timed build finishes and spends 2 sheets, the open window refreshes `have`
-- from 30 to 28 without reopening.
t.click_tile(p, 2, 2)
t.run_seconds(4.5)
assert(t.ledger_has("StructureStep", "girder", "built"), "timed girder completed")
local refreshed = build_data(p)
local _, refreshed_row = recipe_index(refreshed, "girder")
assert(
    refreshed_row.have == 28,
    "open build window refreshed have to 28 after timed build, got " .. tostring(refreshed_row.have)
)

-- Dropping the stack closes the possession-bound window and clears ARMED.
t.drop(p)
t.run_seconds(1.1)
assert(t.ui(p) == nil, "dropping material closes possession-bound build window")

t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "metal")))
t.run_ticks(2)
t.use_self(p)
t.tick()
local reopened = build_data(p)
assert(reopened.armed == "", "location change cleared armed state")
local _, reopened_row = recipe_index(reopened, "girder")
assert(reopened_row.have == 28, "reopened window reflects 28 remaining sheets")
