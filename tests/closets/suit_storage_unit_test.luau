-- The suit storage unit: the plain one starts empty, the HEA one holds the
-- suit and its helmet. Open, it shows what it holds, hands it over one thing
-- at a time, takes it back, and shuts.
t.world(
    [==[(
    name: "suit storage bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["#####", "#...#", "#####"],
            structures: [
                (2, 1, "player_spawn"),
                (1, 1, "suit_storage_unit"),
                (3, 1, "suit_storage_unit.hea"),
            ],
        ),
    ],
    roof: [".....", ".....", "....."],
)]==],
    7
)
local p = t.join()
t.run_ticks(3)

local function click(x: number, id: string)
    t.click(p, x, 1, assert(t.target_at(p, x, 1, id)))
    t.run_ticks(3)
end

local function shows(x: number): string
    return table.concat(assert(t.structure_at(x, 1)).overlays, ",")
end

local function state(x: number): string
    return tostring(assert(t.structure_at(x, 1)).state)
end

local EMPTY, HEA = "suit_storage_unit", "suit_storage_unit.hea"
local FULL_LOOK = "suit_storage_unit_suit_hea,suit_storage_unit_helmet_hea"

assert(shows(3) == "", "shut, it shows nothing")
t.move(p, "east")
t.run_seconds(1)
assert((t.pos(p)) == 2, "and stands in the way")

click(1, EMPTY)
assert(state(1) == "open_empty" and shows(1) == "", "the plain unit holds nothing")
click(1, EMPTY)
assert(state(1) == "closed", "an empty one shuts on the next click")

click(3, HEA)
assert(state(3) == "open" and shows(3) == FULL_LOOK, "the HEA unit holds both halves")
assert(#t.items_at(3, 1) == 0, "and spills neither")
click(3, HEA)
assert(t.hands(p).held == "hea_helmet", "the helmet comes out first")
assert(shows(3) == "suit_storage_unit_suit_hea", "and leaves its place bare")
t.equip(p)
t.run_ticks(3)
click(3, HEA)
assert(t.hands(p).held == "hea_suit", "then the suit")
assert(state(3) == "open_empty", "and it is empty")
t.equip(p)
t.run_ticks(3)
assert(t.worn(p).headwear == "hea_helmet" and t.worn(p).suit == "hea_suit", "both are on")

t.unequip(p, "suit")
t.run_ticks(3)
click(3, HEA)
assert(t.hands(p).held == nil and state(3) == "open", "the suit goes back")
t.use_item(p, assert(t.target_at(p, 3, 1, HEA)), "alt_primary")
t.run_ticks(3)
assert(state(3) == "closed" and shows(3) == "", "Alt+click shuts it")
assert(#t.script_errors() == 0, "no handler failed")
