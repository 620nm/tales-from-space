-- The suit storage unit: the plain one starts empty, the HEA one holds the
-- suit and its helmet. Right-click swings the door; shut, it gives nothing up.
-- Open, it shows what it holds, hands it over one thing at a time and takes it
-- back.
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

local function swing(x: number, id: string)
    t.use_item(p, assert(t.target_at(p, x, 1, id)), "secondary")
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

swing(1, EMPTY)
assert(state(1) == "open_empty" and shows(1) == "", "the plain unit holds nothing")
t.move(p, "west")
t.run_seconds(1)
assert((t.pos(p)) == 2, "and stands in the way open as well")
click(1, EMPTY)
assert(state(1) == "open_empty", "a click does not move the door")
swing(1, EMPTY)
assert(state(1) == "closed", "a right-click does")

click(3, HEA)
assert(state(3) == "closed" and t.hands(p).held == nil, "a shut unit gives nothing up")
swing(3, HEA)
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
t.unequip(p, "headwear")
t.run_ticks(3)
swing(3, HEA)
assert(state(3) == "closed" and shows(3) == "", "it shuts with a hand full")
click(3, HEA)
assert(t.hands(p).held == "hea_helmet", "and takes nothing in while shut")
assert(#t.script_errors() == 0, "no handler failed")
