local ui_controls = require("@helpers/ui_controls")

-- End-to-end coverage of tg `catwalk_plating.dm` and `rods.dm:12`:
-- 1. Crafting 1 metal rod yields a 4-tile `catwalk_tile` stack.
-- 2. Selecting kinds and paints in `catwalk_tile`'s tiling menu places closed
--    catwalk floors over `station_base` (0.5 s), seals atmosphere over space,
--    and refuses to stack over existing covers.
-- 3. Closed catwalk floor discloses conduits for examination while refusing
--    tooling and crowbar prying ("Remove the cover first!").
-- 4. Screwdriver toggles closed <-> open preserving runtime color tint; open
--    exposes conduits to tooling and allows crowbar pry returning `catwalk_tile`.
-- 5. Space `catwalk` remains independent without `station_base`.

local function has_item(list: { string }, want: string): boolean
    for _, v in list do
        if v == want then
            return true
        end
    end
    return false
end

local function component_row(x: number, y: number, name: string): SpecCompositionComponent?
    local tile = t.composition(x, y)
    if tile == nil then
        return nil
    end
    for _, row in tile.components do
        if row.component == name then
            return row
        end
    end
    return nil
end

local function seen_color(player: number, x: number, y: number, sprite: string): string?
    for _, row in t.seen_composition(player, x, y) do
        if row.sprite == sprite then
            return row.color
        end
    end
    error("sprite not seen at (" .. x .. "," .. y .. "): " .. sprite)
end

local function walk(player: number, dir: "east" | "north" | "south" | "west"): ()
    t.move(player, dir)
    t.run_ticks(5)
end

local function take(player: number, x: number, y: number, id: string): ()
    t.click(player, x, y, assert(t.target_at(player, x, y, id), id .. " on floor"))
    t.run_ticks(2)
    assert(t.hands(player).held == id, "picked up " .. id)
end

local function drop_here(player: number): ()
    t.drop(player)
    t.run_ticks(2)
end

local function press_suffix(player: number, suffix: string): ()
    ui_controls.press(player, suffix)
    t.run_ticks(2)
end

t.world([==[(
    name: "catwalk floor mechanics",
    environment: (kind: Exact(space), gravity_m_s2: Exact(9.80665)),
    legend: {
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "floor_tiles")])),
        '_': (composition: (substrate: Named("space"), components: [(component: "station_base")])),
        'c': (composition: (substrate: Named("space"), components: [(component: "catwalk")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#..___#",
                "#..___#",
                "#..__c#",
                "#######",
            ],
            structures: [(2, 2, "player_spawn")],
            items: [
                (1, 1, "rod"),
                (2, 1, "screwdriver"),
                (1, 2, "crowbar"),
                (1, 3, "wirecutters"),
                (2, 3, "floor_tile"),
            ],
            conduits: [
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==], 7, "free_build")

local p = t.join()
t.tick()

-- 5. Independent space catwalk keeps no station_base.
assert(t.component_instance(5, 3, "catwalk") ~= nil, "space catwalk exists")
assert(t.component_instance(5, 3, "station_base") == nil, "space catwalk has no station_base")

-- 1. Craft 1 rod -> 4 catwalk_tile via the rod build menu.
take(p, 1, 1, "rod")
t.use_self(p)
t.tick()
local rod_panel = ui_controls.record(assert(t.ui(p), "rod build menu open"))
local rod_data = ui_controls.record(rod_panel.data)
local rod_recipes = ui_controls.array(rod_data.recipes)
local catwalk_idx: number? = nil
for i, raw in rod_recipes do
    local row = ui_controls.record(raw)
    if row.recipe == "catwalk_tile" then
        assert(ui_controls.number(row.craft_yield) == 4, "catwalk_tile yields 4 per rod")
        catwalk_idx = i - 1
        break
    end
end
assert(catwalk_idx ~= nil, "rod build menu lists catwalk_tile recipe")
press_suffix(p, "/recipe/" .. tostring(catwalk_idx) .. "/arm")
t.ui_close(p)
drop_here(p)
assert(has_item(t.items_at(2, 2), "catwalk_tile"), "crafting spawned catwalk_tile stack")

-- 2. Select Iron + Dark (#414246) and lay onto (3, 2) over station_base + conduits.
take(p, 2, 2, "catwalk_tile")
t.use_self(p)
t.tick()
local cw_panel = ui_controls.record(assert(t.ui(p), "catwalk_tile menu open"))
local cw_data = ui_controls.record(cw_panel.data)
assert(cw_data.kind == "tiling" and cw_data.mode == "catwalk", "catwalk_tile opens catwalk tiling view")
press_suffix(p, "/kind/0") -- Iron
press_suffix(p, "/paint/2") -- Dark (#414246)
t.click_tile(p, 3, 2)
t.run_seconds(0.8)
local dark_iron = assert(component_row(3, 2, "catwalk_floor_iron"), "Iron catwalk floor placed on (3, 2)")
assert(seen_color(p, 3, 2, "catwalk_floor_iron") == "#414246", "dark paint applied")
assert(not t.is_breached(3, 2), "catwalk floor over station_base stays sealed")

-- Verify Smooth Iron, Maintenance, and Titanium White / Blue options place cleanly.
press_suffix(p, "/kind/1") -- Smooth Iron
press_suffix(p, "/paint/0") -- Gray default
t.click_tile(p, 3, 1)
t.run_seconds(0.8)
assert(component_row(3, 1, "catwalk_floor_smooth_iron") ~= nil, "Smooth Iron placed on (3, 1)")
assert(seen_color(p, 3, 1, "catwalk_floor_smooth_iron") == nil, "default paint leaves nil tint")

press_suffix(p, "/kind/2") -- Maintenance
t.click_tile(p, 3, 3)
t.run_seconds(0.8)
assert(component_row(3, 3, "catwalk_floor_maintenance") ~= nil, "Maintenance placed on (3, 3)")

-- Walk east to (3, 2) to place Titanium Blue & Titanium White at (4, 1) and (4, 2) (within reach).
walk(p, "east")
press_suffix(p, "/kind/3") -- Titanium
press_suffix(p, "/paint/4") -- Titanium Blue (#72BFE8)
t.click_tile(p, 4, 1)
t.run_seconds(0.8)
assert(component_row(4, 1, "catwalk_floor_titanium") ~= nil, "Titanium Blue placed on (4, 1)")
assert(seen_color(p, 4, 1, "catwalk_floor_titanium") == "#72BFE8", "Titanium Blue tint applied")
assert(t.hands(p).held == nil, "placing all 4 crafted tiles consumes the stack")

walk(p, "west")
t.ui_close(p)
drop_here(p)

-- 3. Closed catwalk floor discloses conduits but blocks tooling and crowbar.
local cable = assert(t.conduit_instance(3, 2, "power", "l1"))
take(p, 1, 3, "wirecutters")
assert(t.examine_conduit(p, 3, 2, cable) ~= nil, "conduit examinable through closed catwalk floor")
assert(not t.conduit_exposed(3, 2, "power"), "closed catwalk floor blocks cable tooling")
t.click_conduit(p, 3, 2, cable)
t.run_seconds(1.0)
assert(t.conduit_instance(3, 2, "power", "l1") == cable, "cable survives closed click")
drop_here(p)

take(p, 1, 2, "crowbar")
t.click_component(p, 3, 2, dark_iron.instance)
t.run_ticks(2)
assert(component_row(3, 2, "catwalk_floor_iron") ~= nil, "crowbar refuses closed catwalk floor")
assert(table.find(t.messages(p), "Remove the cover first!") ~= nil, "crowbar reports cover refusal")
drop_here(p)

-- 4. Screwdriver opens preserving #414246 color tint, exposing conduits.
take(p, 2, 1, "screwdriver")
t.click_component(p, 3, 2, dark_iron.instance)
t.run_ticks(2)
local open_dark = assert(component_row(3, 2, "catwalk_floor_iron_open"), "screwdriver opened catwalk floor")
assert(seen_color(p, 3, 2, "catwalk_floor_iron_open") == "#414246", "opening preserves dark tint")
assert(table.find(t.messages(p), "Cover removed.") ~= nil, "screwdriver reports cover removed")
assert(t.conduit_exposed(3, 2, "power"), "open catwalk floor exposes power cable")

-- Closing preserves tint and re-seals conduit access.
t.click_component(p, 3, 2, open_dark.instance)
t.run_ticks(2)
local reclosed_dark = assert(component_row(3, 2, "catwalk_floor_iron"), "screwdriver closed catwalk floor")
assert(seen_color(p, 3, 2, "catwalk_floor_iron") == "#414246", "closing preserves dark tint")
assert(table.find(t.messages(p), "Cover added.") ~= nil, "screwdriver reports cover added")
assert(not t.conduit_exposed(3, 2, "power"), "re-closed catwalk floor blocks cable tooling")

-- Re-open so wirecutters can cut cable, then crowbar pries returning catwalk_tile.
t.click_component(p, 3, 2, reclosed_dark.instance)
t.run_ticks(2)
local reopened_dark = assert(component_row(3, 2, "catwalk_floor_iron_open"), "screwdriver re-opened catwalk floor")
drop_here(p)

take(p, 2, 2, "wirecutters")
t.click_conduit(p, 3, 2, cable)
t.run_seconds(1.5)
assert(t.conduit_instance(3, 2, "power", "l1") == nil, "wirecutters cut cable through open catwalk floor")
drop_here(p)

take(p, 2, 2, "crowbar")
t.click_component(p, 3, 2, reopened_dark.instance)
t.run_ticks(2)
assert(component_row(3, 2, "catwalk_floor_iron_open") == nil, "crowbar pried open catwalk floor")
assert(t.component_instance(3, 2, "station_base") ~= nil, "station_base stays intact")
assert(has_item(t.items_at(3, 2), "catwalk_tile"), "crowbar refunded catwalk_tile")
drop_here(p)

-- Use refunded catwalk_tile to verify Titanium White (#F1EAEC) and stacking refusal.
take(p, 3, 2, "catwalk_tile")
t.use_self(p)
t.tick()
press_suffix(p, "/kind/3") -- Titanium
press_suffix(p, "/paint/3") -- Titanium White (#F1EAEC)
t.click_tile(p, 2, 2)
t.run_seconds(0.8)
assert(component_row(2, 2, "catwalk_floor_titanium") == nil, "catwalk_tile refuses stacking onto floor_tiles")
t.click_tile(p, 3, 2)
t.run_seconds(0.8)
assert(component_row(3, 2, "catwalk_floor_titanium") ~= nil, "Titanium White placed on (3, 2)")
assert(seen_color(p, 3, 2, "catwalk_floor_titanium") == "#F1EAEC", "Titanium White tint applied")
t.ui_close(p)
drop_here(p)

-- Floor tile also refuses stacking onto existing catwalk floor.
take(p, 2, 3, "floor_tile")
t.click_tile(p, 3, 2)
t.run_seconds(0.8)
assert(component_row(3, 2, "floor_tiles") == nil, "floor_tile refuses stacking onto catwalk floor")
