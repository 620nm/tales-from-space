-- A suit storage unit in reach of a live outlet charges the cells of the gear
-- put away in it, door shut; with the grid gone it charges nothing.
local power = require("@helpers/power")

local HEA = "suit_storage_unit.hea"
t.world(
    [==[(
    name: "storage charge bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: ["#####", "#...#", "#G.o#", "#####"],
            structures: [(1, 1, "player_spawn"), (2, 1, "suit_storage_unit.hea"), (2, 2, "apn")],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [".....", ".....", ".....", "....."],
)]==],
    7
)
local p = t.join()
t.run_ticks(3)

local HEAD: SpecItemSite =
    { Seat = { owner = { root = "Body", path = {} }, seat = "headwear", at = { Index = 0 } } }

local function click()
    t.click(p, 2, 1, assert(t.target_at(p, 2, 1, HEA)))
    t.run_ticks(3)
end

local function swing()
    t.use_item(p, assert(t.target_at(p, 2, 1, HEA)), "secondary")
    t.run_ticks(3)
end

local function lamp()
    t.use_item_site(p, HEAD, "ctrl_secondary")
    t.run_ticks(3)
end

-- What the worn gear's sheet says its cell holds.
local function percent(slot: string?): number
    for _, line in assert(t.examine_worn(p, slot or "headwear"), "a sheet").lines do
        local text = tostring(line)
        if string.find(text, "runs off", 1, true) then
            return assert(tonumber(string.match(text, "(%d+)%s*%%")), text)
        end
    end
    error("no cell line")
end

-- Takes the helmet out and wears it.
local function wear()
    swing()
    click()
    assert(t.hands(p).held == "hea_helmet", "the helmet is out")
    t.equip(p)
    t.run_ticks(3)
end

-- Puts the worn helmet away and shuts the door on it.
local function put_away()
    t.unequip(p, "headwear")
    t.run_ticks(3)
    click()
    assert(t.hands(p).held == nil, "the helmet is in")
    swing()
end

wear()
lamp()
t.run_seconds(250)
lamp()
local worn_down = percent()
assert(worn_down > 40 and worn_down < 60, "half spent: " .. worn_down)

put_away()
t.run_seconds(12)
wear()
assert(percent() == 100, "charged behind the shut door: " .. percent())

lamp()
t.run_seconds(250)
lamp()
power.cut({ { 1, 2 } }, { { 2, 2 } })
local before = percent()
put_away()
t.run_seconds(30)
wear()
assert(percent() == before, `a dead outlet charges nothing: {before} to {percent()}`)
assert(#t.script_errors() == 0, "no handler failed")

-- Two worn cells with room share one storage pass.
local COLD_POWER_MAP = [==[(
    name: "cold storage charge bench",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(259.15), atmosphere: Exact(true), atmosphere_blend: Some("air")),
    legend: {
        'e': (composition: (substrate: Named("ground"))),
        '_': (composition: ()),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: ["#####", "#e..#", "#G.o#", "#####"],
            structures: [(1, 1, "player_spawn"), (2, 1, "suit_storage_unit.hea"), (2, 2, "apn")],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [".....", "._...", ".....", "....."],
    blends: { "air": (rows: [("o2", %.3f), ("n2", %.3f)], temperature_k: %.2f, amount: per_m3) },
)]==]

local kelvin = 210
local mol_per_m3 = 101325 / (8.314 * kelvin)
t.world(string.format(COLD_POWER_MAP, 0.21 * mol_per_m3, 0.79 * mol_per_m3, kelvin), 7, "free_build")
p = t.join()
t.run_ticks(3)
wear()
lamp()
click()
assert(t.hands(p).held == "hea_suit", "the suit comes out after the helmet")
t.equip(p)
t.run_ticks(3)
t.run_seconds(120)
lamp()
local helmet_before = percent()
local suit_before = percent("suit")
assert(helmet_before < 98 and suit_before < 98, `both cells need charge: {helmet_before}, {suit_before}`)

t.unequip(p, "suit")
t.run_ticks(3)
click()
assert(t.hands(p).held == nil, "the suit is put away")
put_away()
-- Inspect before a second pulse can hide a missed share.
t.run_seconds(2)
wear()
assert(percent() > helmet_before, "the helmet receives its share")
click()
assert(t.hands(p).held == "hea_suit", "the suit comes out next")
t.equip(p)
t.run_ticks(3)
local suit_after = percent("suit")
assert(suit_after > suit_before and suit_after < 100, `the suit receives only its share: {suit_after}`)
assert(#t.script_errors() == 0, "no handler failed")
