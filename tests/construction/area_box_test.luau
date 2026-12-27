local power_window = require("@helpers/power_window")
local ui_controls = require("@helpers/ui_controls")

-- One open box on a wall, and what its fitted parts make of it.
--
-- | card | battery | closes into |
-- |---|---|---|
-- | yes | no | access point |
-- | no | yes | area power control |
-- | yes | yes | area power and network |
-- | no | no | mains-only area power control |
--
-- Prying a finished box open puts its own parts back in the engineer's
-- reach, so swapping one and closing the cover asks the table again
-- (content/lib/power/area_box.luau). The battery is a thing with charge in
-- it: what goes in is what the box runs on, and what is left is what comes
-- out.
t.world(
    [==[(
    name: "area box bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#...#",
                "#####",
            ],
            structures: [
                (2, 2, "player_spawn"),
                (2, 1, "area_box", { "mount": "north" }),
                (3, 1, "apn", { "mount": "north", "access": "station.engineering", "l1": "input", "l2": "output", "l1_reserve": true }),
                (1, 1, "apc", { "mount": "north" }),
            ],
            items: [
                (1, 2, "crowbar"),
                (3, 2, "network_card"),
                (3, 2, "power_cell.tier_2"),
                (2, 2, "id_engineering"),
                (2, 2, "screwdriver"),
            ],
            conduits: [
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            labels: [(3, 1, "The Commons")],
        ),
    ],
)]==],
    0
)

local p = t.join()
t.run_ticks(10)

local TIER_2_J = 100000

local function heard(): string
    return table.concat(t.messages(p), " | ")
end

local function use(x: number, y: number, id: string): string
    local _ = t.messages(p)
    t.click(p, x, y, assert(t.target_at(p, x, y, id)))
    t.run_ticks(5)
    return heard()
end

local function standing(x: number): string
    return assert(t.structure_at(x, 1)).id
end

local function has(list: { string }, want: string): boolean
    return table.find(list, want) ~= nil
end

local function charge(x: number): number
    return assert(t.store_at(x, 1)).charge_j
end

local function hold(x: number, y: number, id: string)
    use(x, y, id)
    assert(t.hands(p).held == id, "expected " .. id .. " in hand, got " .. tostring(t.hands(p).held))
end

local function drop()
    t.drop(p)
    t.run_ticks(2)
end

-- ---------------------------------------------------------------
-- 1. NOTHING FITTED: it closes into the mains-only controller, with no
--    backup cell. Its lock still controls the cover.
-- ---------------------------------------------------------------
hold(1, 2, "crowbar")
local said = use(2, 1, "area_box")
assert(standing(2) == "apc_no_cell", "no fitted parts make the mains-only controller")
assert(t.count_items("battery") == 0, "and it has no backup cell")
said = use(2, 1, "apc_no_cell")
assert(standing(2) == "apc_no_cell" and said:find("The cover is locked.", 1, true), "its cover stays locked: " .. said)
t.use_item(p, assert(t.target_at(p, 2, 1, "apc_no_cell")), "secondary")
t.run_ticks(5)
use(2, 1, "apc_no_cell")
assert(standing(2) == "area_box", "after unlocking, the empty cover opens")
drop()

-- ---------------------------------------------------------------
-- 2. A CARD ALONE is an access point.
-- ---------------------------------------------------------------
hold(3, 2, "network_card")
use(2, 1, "area_box")
assert(t.hands(p).held == nil, "the card is in the box")
hold(2, 2, "crowbar")
use(2, 1, "area_box")
assert(standing(2) == "access_point", "a card alone: " .. standing(2))
assert(t.count_items("network_card") == 0, "and no card is left over")

-- A fresh box is locked, and a locked cover does not open.
said = use(2, 1, "access_point")
assert(standing(2) == "access_point" and said:find("The cover is locked.", 1, true), "locked: " .. said)

-- ---------------------------------------------------------------
-- 3. THE LOCK LIGHT FOLLOWS THE LOCK: red shut, green open (tg's
--    apcox-1 and apcox-0). A right-click throws the power box's lock.
-- ---------------------------------------------------------------
local function overlays(x: number): { string }
    return t.layers(p, assert(t.target_at(p, x, 1, standing(x))))
end
local function toggle_lock(x: number, id: string)
    t.use_item(p, assert(t.target_at(p, x, 1, id)), "secondary")
    t.run_ticks(5)
end
assert(has(overlays(1), "apcov_locked") and not has(overlays(1), "apcov_unlocked"), "red while locked: " .. table.concat(overlays(1), " "))
assert(has(overlays(3), "apcov_locked"), "on the networked box too")
said = use(1, 1, "apc")
assert(standing(1) == "apc" and said:find("The cover is locked.", 1, true), "it does not open: " .. said)
drop()
toggle_lock(1, "apc")
assert(has(overlays(1), "apcov_unlocked") and not has(overlays(1), "apcov_locked"), "green while open")

-- ---------------------------------------------------------------
-- 4. A SPENT BATTERY COMES OUT SPENT, and a box runs on what it is given:
--    the mapped box's battery is worth a megajoule, the cell a tenth.
-- ---------------------------------------------------------------
assert(charge(1) == 1000000, "a mapped box is full: " .. charge(1))
t.set_store_charge(1, 1, 0.25)
hold(2, 2, "crowbar")
use(1, 1, "apc")
assert(standing(1) == "area_box", "it opens")
assert(assert(t.structure_at(1, 1)).state == "powered", "showing the battery in it")
drop()
use(1, 1, "area_box")
assert(t.hands(p).held == "battery", "an empty hand takes the battery")
assert(assert(t.structure_at(1, 1)).state == "open", "and the bay shows empty")
use(1, 1, "area_box")
hold(2, 2, "crowbar")
use(1, 1, "area_box")
assert(standing(1) == "apc", "a battery alone: " .. standing(1))
assert(math.abs(charge(1) - 250000) < 1, "with the charge it had: " .. charge(1))
assert(has(overlays(1), "apcov_locked"), "and shut, as every fresh box is")

-- ---------------------------------------------------------------
-- 5. SWAP A PART, GET ANOTHER BOX. The tier-two cell in place of the
--    battery, and then a card beside it.
-- ---------------------------------------------------------------
drop()
toggle_lock(1, "apc")
hold(2, 2, "crowbar")
use(1, 1, "apc")
drop()
use(1, 1, "area_box")
drop()
hold(3, 2, "power_cell.tier_2")
use(1, 1, "area_box")
hold(2, 2, "crowbar")
use(1, 1, "area_box")
assert(assert(t.store_at(1, 1)).capacity_j == TIER_2_J, "the box holds what the cell holds")
assert(t.count_items("battery") == 1, "and the battery is back on the deck")

-- ---------------------------------------------------------------
-- 6. A CARD BESIDE THE CELL makes the networked box. It is opened and
--    shut again with nothing changed and keeps what it was told: its name,
--    its lines, its reserve and the key its lock wants.
-- ---------------------------------------------------------------
drop()
assert(standing(3) == "apn", "a card and a battery: " .. standing(3))
local function lines(): string
    local out = {}
    for _, port in power_window.ports(p) do
        out[#out + 1] = port.channel .. "=" .. port.mode .. (if port.reserve then "!" else "")
    end
    return table.concat(out, " ")
end
use(3, 1, "apn")
local before = lines()
assert(before ~= "", "the box shows its lines")
ui_controls.toggle(p, "link_lock")
t.tick()
assert(has(overlays(3), "apcov_locked"), "it wants engineering access")
ui_controls.press(p, "/refusal/ok", nil, t.ui_document(p))
hold(2, 2, "id_engineering")
t.swap_hands(p)
t.run_ticks(2)
use(3, 1, "apn")
ui_controls.toggle(p, "link_lock")
t.tick()
assert(has(overlays(3), "apcov_unlocked"), "which opens it: green")
hold(2, 2, "crowbar")
t.set_store_charge(3, 1, 0.5)
use(3, 1, "apn")
assert(standing(3) == "area_box", "the unlocked box opens")
use(3, 1, "area_box")
assert(standing(3) == "apn", "and closes into the same box: " .. standing(3))
assert(math.abs(charge(3) - 500000) < 1, "on the charge it had: " .. charge(3))
drop()
use(3, 1, "apn")
assert(lines() == before, "its lines stand: " .. lines() .. " for " .. before)
assert(assert(t.examine(p, 3, 1, t.target_at(p, 3, 1, "apn"))).title == "The Commons", "and its name")

-- ---------------------------------------------------------------
-- 7. AN OPEN BOX A MAP SAVED closes into the box it was: its parts, what
--    was left in the cell, and what it kept of its old self.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "saved open box",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["####", "#..#", "####"],
            structures: [
                (2, 1, "player_spawn"),
                (1, 1, "area_box", {
                    "mount": "north",
                    "card": "network_card",
                    "cell": "power_cell.tier_2",
                    "charge.cell": 0.25,
                    "kept_name": "The Commons",
                    "kept_key": "station.engineering",
                    "kept_l1": "input",
                    "kept_l1_reserve": true,
                }),
            ],
            items: [(2, 1, "crowbar")],
            conduits: [(x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15)],
        ),
    ],
)]==],
    0
)
p = t.join()
t.run_ticks(10)
hold(2, 1, "crowbar")
use(1, 1, "area_box")
assert(standing(1) == "apn", "both parts: " .. standing(1))
assert(math.abs(charge(1) - TIER_2_J / 4) < 1, "a quarter full, as saved: " .. charge(1))
assert(assert(t.examine(p, 1, 1, t.target_at(p, 1, 1, "apn"))).title == "The Commons", "by its name")
drop()
use(1, 1, "apn")
local line = assert(power_window.ports(p)[1])
assert(line.mode == "input" and line.reserve, "with its line set: " .. line.mode)
ui_controls.toggle(p, "link_lock")
t.tick()
assert(has(overlays(1), "apcov_locked"), "and keyed as it was")

-- ---------------------------------------------------------------
-- 8. THE MAINS-ONLY FORM has no cell to remove, is fed from the generator,
--    and keeps its key and cable-line choices through an empty opening.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "mains-only area box",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: ["######", "#o...#", "#...G#", "######"],
            structures: [
                (2, 2, "player_spawn"),
                (2, 1, "apc_no_cell", {
                    "mount": "north",
                    "lock_access": "station.engineering",
                    "l1": "bidirectional",
                    "l2": "input",
                    "l3": "ignore",
                }),
            ],
            items: [(2, 2, "id_engineering"), (3, 2, "crowbar")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l3", kind: "cable", facing: 15),
            ],
        ),
    ],
)]==],
    0
)
p = t.join()
t.run_seconds(6)
assert(standing(2) == "apc_no_cell", "the no-cell form is a real APC")
local main_store = assert(t.store_at(2, 1))
assert(main_store.capacity_j == 0, "it has no local storage")
assert(main_store.fed, "it runs on the mains")
assert(assert(t.outlet_at(1, 1)).powered, "the APC supplies its room without a battery")
assert(t.count_items("battery") == 0, "it has no backup battery")
local function channel_modes(): string
    local channels = assert(t.ports_at(2, 1, "power")).channels
    return assert(channels["l1"]).mode .. "/" .. assert(channels["l2"]).mode .. "/" .. assert(channels["l3"]).mode
end
local saved_modes = channel_modes()
assert(saved_modes == "bidirectional/input/ignore", "map lines are applied: " .. saved_modes)
toggle_lock(2, "apc_no_cell")
assert(has(overlays(2), "apcov_locked"), "an unauthorized actor cannot throw its keyed lock")
hold(2, 2, "id_engineering")
toggle_lock(2, "apc_no_cell")
drop()
hold(3, 2, "crowbar")
use(2, 1, "apc_no_cell")
assert(standing(2) == "area_box", "the empty cover opens")
use(2, 1, "area_box")
assert(standing(2) == "apc_no_cell", "and closes with no parts fitted")
assert(t.hands(p).held == "crowbar", "the cover uses no parts")
t.run_seconds(6)
assert(assert(t.store_at(2, 1)).fed, "the reclosed form still runs on the mains")
assert(assert(t.outlet_at(1, 1)).powered, "the reclosed APC supplies its room outlet")
assert(channel_modes() == saved_modes, "its lines survive the opening")
drop()
toggle_lock(2, "apc_no_cell")
assert(has(overlays(2), "apcov_locked"), "its engineering key survives the opening")
hold(2, 2, "id_engineering")
toggle_lock(2, "apc_no_cell")
assert(has(overlays(2), "apcov_unlocked"), "the saved key still unlocks it")
local generator = assert(t.structure_at(4, 2))
assert(generator.id == "generator" and t.destroy(generator.entity) == nil, "the mains can be disconnected")
t.run_seconds(6)
main_store = assert(t.store_at(2, 1))
assert(not main_store.fed and main_store.charge_j == 0, "it has no backup when the mains stop")
assert(not assert(t.outlet_at(1, 1)).powered, "its room loses power with the mains")
