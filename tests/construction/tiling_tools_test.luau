local ui_controls = require("@helpers/ui_controls")

-- End-to-end coverage of Wave 3B shared tiling menu (`lib/tiling_menu.luau`):
-- 1. RTD ranged Build (textured, edge, north, dark, show_subfloor) from distance 4.
-- 2. RTD Copy captures tile + decal; Build replays the decal onto another plating tile.
-- 3. RTD Deconstruct removes the tile and decals and deducts matter.
-- 4. RTD Refill consumes loose metal sheets up to 350 matter.
-- 5. In-hand floor_tile opens the shared `kind = "tiling"` menu, places the configured
--    component (consuming 1 tile), and crowbar pry returns `floor_tile`.

local function has_item(list: { string }, want: string): boolean
    for _, v in list do
        if v == want then
            return true
        end
    end
    return false
end

local function wait_and_tick(secs: number): ()
    t.run_seconds(secs)
    t.run_ticks(2)
end

local function walk(p: number, dir: "east" | "north" | "south" | "west"): ()
    t.move(p, dir)
    t.run_ticks(5)
end

local function press_suffix(p: number, suffix: string): ()
    ui_controls.press(p, suffix)
    t.run_ticks(2)
end

local function read_matter(p: number): number
    local panel = ui_controls.record(assert(t.ui(p), "RTD window open"))
    assert(panel.document == "script", "script document")
    local data = ui_controls.record(panel.data)
    assert(data.kind == "tiling", "shared tiling view")
    local rtd = ui_controls.record(data.rtd)
    return ui_controls.number(rtd.matter)
end

t.world([==[(
    name: "tiling tools",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '_': (composition: (components: [(component: "station_base")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#########",
                "#_______#",
                "#_o_____#",
                "#_______#",
                "#########",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [
                (1, 1, "rtd"),
                (2, 1, "decal_painter"),
                (1, 2, "floor_tile"),
                (1, 3, "crowbar"),
                (3, 1, "metal"),
            ],
        ),
    ],
)]==])

local p = t.join()
t.tick()

-- Pick up decal painter and paint a trim line onto (2, 2) for RTD Copy test.
local painter = assert(t.target_at(p, 2, 1, "decal_painter"), "decal painter on floor")
t.click(p, 2, 1, painter)
t.tick()
t.click_tile(p, 2, 2)
t.run_ticks(2)
assert(#t.decals_at(2, 2) == 1, "decal painted on (2, 2)")
t.drop(p)
t.run_ticks(2)

-- Pick up RTD and verify the shared tiling window opens.
local rtd_target = assert(t.target_at(p, 1, 1, "rtd"), "rtd on floor")
t.click(p, 1, 1, rtd_target)
t.tick()
t.use_self(p)
t.tick()
assert(read_matter(p) == 350, "RTD starts full at 350 matter")

-- 1. Ranged Build (distance 4): textured, edge, north, dark, show_subfloor on (5, 1).
press_suffix(p, "/mode/0")
press_suffix(p, "/set/1")
press_suffix(p, "/kind/3")
press_suffix(p, "/paint/2")
press_suffix(p, "/dir/1")
press_suffix(p, "/layer/1")
t.click_tile(p, 5, 1)
wait_and_tick(1.5)
assert(
    t.component_instance(5, 1, "textured_floor_edge_n") ~= nil,
    "RTD ranged Build placed textured_floor_edge_n"
)
local after_build = read_matter(p)
assert(after_build == 344, "textured edge costs 6 matter, got " .. tostring(after_build))

-- 2. RTD Copy captures (2, 2) floor_tiles + its decal, then replays onto (6, 1).
press_suffix(p, "/mode/2")
t.click_tile(p, 2, 2)
t.run_ticks(2)
press_suffix(p, "/mode/0")
t.click_tile(p, 6, 1)
wait_and_tick(1.0)
assert(t.component_instance(6, 1, "floor_tiles") ~= nil, "RTD Build replayed copied floor_tiles")
assert(#t.decals_at(6, 1) == 1, "RTD Build replayed copied decal")
local after_copy_build = read_matter(p)
assert(after_copy_build == 340, "smooth grid costs 4 matter, got " .. tostring(after_copy_build))

-- 3. RTD Deconstruct strips (6, 1) and sweeps its decal.
press_suffix(p, "/mode/1")
t.click_tile(p, 6, 1)
wait_and_tick(1.5)
assert(t.component_instance(6, 1, "floor_tiles") == nil, "RTD Deconstruct stripped floor_tiles")
assert(#t.decals_at(6, 1) == 0, "RTD Deconstruct cleared orphaned decal")
local after_decon = read_matter(p)
assert(after_decon == 338, "deconstruct costs floor(4*0.7)=2 matter, got " .. tostring(after_decon))

-- 4. Refill on metal stack tops RTD back up to 350.
walk(p, "east")
local metal_target = assert(t.target_at(p, 3, 1, "metal"), "metal on floor")
t.click(p, 3, 1, metal_target)
t.run_ticks(2)
assert(read_matter(p) <= 350 and read_matter(p) > after_decon, "RTD refilled from metal")
walk(p, "west")

t.ui_close(p)
t.drop(p)
t.run_ticks(2)

-- 5. In-hand floor_tile opens the shared `kind = "tiling"` menu and places configured tile.
local tile_target = assert(t.target_at(p, 1, 2, "floor_tile"), "floor_tile on floor")
t.click(p, 1, 2, tile_target)
t.tick()
t.use_self(p)
t.tick()
local tile_panel = ui_controls.record(assert(t.ui(p), "floor_tile tiling window open"))
assert(ui_controls.record(tile_panel.data).kind == "tiling", "floor_tile uses shared tiling menu")
press_suffix(p, "/set/1")
press_suffix(p, "/kind/3")
press_suffix(p, "/paint/2")
press_suffix(p, "/dir/1")
press_suffix(p, "/layer/1")
walk(p, "south")
t.click_tile(p, 2, 3)
wait_and_tick(1.0)
assert(t.component_instance(2, 3, "textured_floor_edge_n") ~= nil, "floor_tile placed textured_floor_edge_n")
t.ui_close(p)
t.drop(p)
t.run_ticks(2)

-- Crowbar pry removes textured_floor_edge_n and refunds floor_tile.
local crowbar_target = assert(t.target_at(p, 1, 3, "crowbar"), "crowbar on floor")
t.click(p, 1, 3, crowbar_target)
t.tick()
t.click_tile(p, 2, 3)
t.run_ticks(2)
assert(t.component_instance(2, 3, "textured_floor_edge_n") == nil, "crowbar pried textured_floor_edge_n")
assert(has_item(t.items_at(2, 3), "floor_tile"), "crowbar refunded floor_tile")
