-- The program in an area power box: one that is no use leaves the box on the
-- stock ladder, step for step beside a box running stock, and one somebody
-- changed by laptop is still what the box runs after its cover has been opened,
-- its battery pulled and put back, and the cover closed
-- (content/lib/power/area_power_program.luau, content/lib/power/area_box.luau).
local laptop = require("@helpers/laptop")
local power = require("@helpers/power")
local ui_controls = require("@helpers/ui_controls")
local ui_files = require("@helpers/ui_files")

local ALARM = "lunatic/tfs:power_alarm"
local CLASSES = { "equipment", "lighting", "environment" }

-- Four boxes along one wall: stock, a program that stops, a program whose
-- answer leaves two classes out, and one an engineer edits. The outlet is on a
-- circuit of its own, for the card-only box the last one passes through.
local STOCK, STOPS, SHORT, EDITED = 1, 2, 3, 4
t.world(
    [==[(
    name: "power programs",
    files: {
        "stops": (name: "stops", ext: "disl", body: r#"local nothing = nil
return nothing.gates"#),
        "short": (name: "short", ext: "disl", body: r#"return { gates = { equipment = true }, alarm = false, say = false }"#),
    },
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: ["######", "#....#", "#Go..#", "######"],
            structures: [
                (3, 2, "player_spawn"),
                (1, 1, "apc", { "mount": "north" }),
                (2, 1, "apc", { "mount": "north", "file.stops": true, "program.power": "stops" }),
                (3, 1, "apc", { "mount": "north", "file.short": true, "program.power": "short" }),
                (4, 1, "apn", { "mount": "north" }),
            ],
            items: [(4, 2, "crowbar"), (2, 2, "laptop")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l3", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l3", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: ["......", "......", "......", "......"],
)]==],
    0
)

local p = t.join()
t.tick()
power.pass()

-- A box's gates by class and its alarm, as one line.
local function standing(x: number): string
    local gates = assert(assert(t.store_at(x, 1)).gates)
    local words: { string } = {}
    for _, class in CLASSES do
        words[#words + 1] = class .. "=" .. tostring(gates[class])
    end
    words[#words + 1] = "alarm=" .. tostring(assert(t.structure_at(x, 1)).fields[ALARM] == true)
    return table.concat(words, " ")
end

-- ---------------------------------------------------------------
-- 1. NO USE, NO DIFFERENCE. The same cell in all three boxes, down past every
--    step and back up through the alarm's middle.
-- ---------------------------------------------------------------
for _, level in { 1.0, 0.76, 0.75, 0.30, 0.29, 0.15, 0.14, 0, 0.5, 0.75, 0.8 } do
    for x = STOCK, SHORT do
        t.set_store_charge(x, 1, level)
    end
    power.pass()
    local want = standing(STOCK)
    assert(standing(STOPS) == want, "at " .. level .. " a stopped program: " .. standing(STOPS) .. " for " .. want)
    assert(standing(SHORT) == want, "at " .. level .. " a short answer: " .. standing(SHORT) .. " for " .. want)
end
assert(#t.ledger_rows("disl_fault") > 0, "and the program did stop")

-- ---------------------------------------------------------------
-- 2. AN EDITED PROGRAM outlives the cover. Lights off on a full cell is
--    nothing the stock ladder says.
-- ---------------------------------------------------------------
local OWN = "equipment=true lighting=false environment=true alarm=false"
local PROGRAM = "return { gates = { equipment = true, lighting = false, environment = true }, "
    .. "alarm = false, say = false }"

local function use(x: number, y: number, id: string)
    local target = assert(t.target_at(p, x, y, id), "no " .. id .. " to use at " .. x .. "," .. y)
    t.click(p, x, y, target)
    t.run_ticks(5)
end
local function hold(x: number, y: number, id: string)
    use(x, y, id)
    assert(t.hands(p).held == id, "expected " .. id .. " in hand, got " .. tostring(t.hands(p).held))
end
local function drop()
    t.drop(p)
    t.run_ticks(2)
end
local function standing_box(): string
    return assert(t.structure_at(EDITED, 1)).id
end
-- Opens the box's lock with the held laptop and leaves its window up.
local function unlock(id: string)
    assert(laptop.connect(p, EDITED, 1, id), "the laptop opens a window on the " .. id)
    laptop.unlock(p)
    t.run_seconds(1.0) -- the pane republishes on the window cadence
end
-- The row of the box's own power program.
local function program(): ui_controls.Record
    for _, row in ui_controls.rows(laptop.ui(p).program_slots) do
        if row.id == "power" then
            return row
        end
    end
    error("the box has no power program slot")
end

-- A bare hand gets the power window and none of the box's files.
use(EDITED, 1, "apn")
local by_hand = ui_controls.state(p)
assert(by_hand.link ~= nil, "a bare hand sees the box's network")
assert(by_hand.stores == nil and by_hand.program_slots == nil, "and no file or program")
t.ui_close(p)
t.run_ticks(2)

-- The engineer edits the stock file in place.
laptop.ready(p, 2, 2)
unlock("apn")
assert(program().altered == false, "a box opens on its stock program")
local stock: ui_files.FileRow? = nil
for _, row in ui_controls.rows(laptop.ui(p).files) do
    local uid = row.uid
    if row.store == "host" and row.name == "area_power" and (type(uid) == "string" or type(uid) == "number") then
        stock = { store = "host", uid = uid }
    end
end
ui_files.press(p, assert(stock, "the stock program is a file on the box"), "open")
t.run_seconds(0.5) -- the pacing window on text acts
ui_files.save(p, PROGRAM)
t.run_seconds(3)
assert(standing(EDITED) == OWN, "the box runs the edit: " .. standing(EDITED))
assert(program().altered == true, "and the laptop says it is not stock")
laptop.close(p)
drop()

-- The cover comes off and the battery comes out: closed on its card alone, it
-- is an access point, which has no use for the program.
hold(4, 2, "crowbar")
use(EDITED, 1, "apn")
assert(standing_box() == "area_box", "the cover opens")
drop()
use(EDITED, 1, "area_box")
assert(t.hands(p).held == "battery", "the battery comes out")
drop()
hold(3, 2, "crowbar")
use(EDITED, 1, "area_box")
assert(standing_box() == "access_point", "and it closes on the card: " .. standing_box())
drop()
t.run_seconds(3) -- its cord finds the outlet

-- And back: the lock, the cover, the battery, the cover.
laptop.take(p, 3, 2)
unlock("access_point")
laptop.close(p)
drop()
hold(3, 2, "crowbar")
use(EDITED, 1, "access_point")
drop()
hold(3, 2, "battery")
use(EDITED, 1, "area_box")
hold(3, 2, "crowbar")
use(EDITED, 1, "area_box")
assert(standing_box() == "apn", "with its battery it is the box it was: " .. standing_box())
t.run_seconds(5)
assert(standing(EDITED) == OWN, "running the edit still: " .. standing(EDITED))

-- What stock was is remembered too, so the edit still shows as one.
drop()
laptop.take(p, 3, 2)
unlock("apn")
assert(program().altered == true, "the box still knows it is not running stock")
laptop.close(p)

-- What no program is asked: an empty cell feeds nothing and calls for help.
t.set_store_charge(EDITED, 1, 0)
power.pass()
assert(
    standing(EDITED) == "equipment=false lighting=false environment=false alarm=true",
    "an empty cell: " .. standing(EDITED)
)
assert(#t.script_errors() == 0, "the boxes' handlers run cleanly")
