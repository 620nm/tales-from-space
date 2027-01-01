-- The program in a ceiling light (reference/scripts/light.luau,
-- content/lib/light_program.luau): lights asking the same share one run, one
-- whose program faults still lights its room, one may ask for beats, an alarm
-- that is gone stops coloring the room, and a laptop sets a color and a
-- brightness the light then pays for. However many different lights a box feeds,
-- the box keeps working; however fast one light is set, it does not flicker.
local laptop = require("@helpers/laptop")
local power = require("@helpers/power")
local ui_controls = require("@helpers/ui_controls")

local WARM, GREEN = "#FFD6AA", "#80FF80"
local TUBE_W = 40.0
local LOW = 0.45

local function near(got: number, want: number, why: string)
    assert(math.abs(got - want) < 1e-3, why .. ": " .. got .. " for " .. want)
end
local function light(x: number): SpecLight
    return assert(t.light_at(x, 1), "a light at " .. x)
end

-- Two alike, one of another color, and one whose program faults.
local TWIN_A, TWIN_B, OTHER, BROKEN = 4, 5, 7, 8
t.world(
    [==[(
    name: "light programs",
    files: {
        "broken": (name: "broken", ext: "disl", body: r#"error("no")"#),
    },
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "##########",
                "#........#",
                "#G....o..#",
                "##########",
            ],
            structures: [
                (5, 2, "player_spawn"),
                (3, 2, "apn", { "l1_reserve": true }),
                (4, 1, "light", { "mount": "north", "color": "#FFD6AA" }),
                (5, 1, "light", { "mount": "north", "color": "#FFD6AA" }),
                (7, 1, "light", { "mount": "north", "color": "#80FF80" }),
                (8, 1, "light", { "mount": "north", "color": "#FFD6AA", "file.broken": true, "program.look": "broken" }),
            ],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
)]==],
    0
)
t.join()
t.run_seconds(6)

-- ---------------------------------------------------------------
-- 1. ON THE MAINS every one burns its own color in full, the one whose program
--    only ever faults among them.
-- ---------------------------------------------------------------
for x, color in { [TWIN_A] = WARM, [TWIN_B] = WARM, [OTHER] = GREEN, [BROKEN] = WARM } do
    local lamp = light(x)
    assert(lamp.emits and lamp.color == color, x .. " burns its own color: " .. lamp.color)
    near(assert(lamp.watts), TUBE_W, x .. " at full price")
end
assert(#t.ledger_rows("disl_fault") > 0, "the broken program did run")

-- ---------------------------------------------------------------
-- 2. THE BOX GOES LOW. All four dim. The twins ask the same question, so one
--    run answers both and the odd one gets its own; the broken one dims with
--    them on the stock look.
-- ---------------------------------------------------------------
local mark = #t.ledger_rows("disl_run")
power.remove({ { 1, 2 } }, {})
t.run_seconds(5)
for _, x in { TWIN_A, TWIN_B, OTHER, BROKEN } do
    near(light(x).power, LOW, x .. " is dimmed")
    near(assert(light(x).watts), TUBE_W * LOW, x .. " pays less for it")
end
local runs: { [number]: number } = {}
for index, row in t.ledger_rows("disl_run") do
    if index > mark and row.slot == "look" then
        runs[row.tick] = (runs[row.tick] or 0) + 1
    end
end
assert(next(runs) ~= nil, "the lights asked their programs")
for tick, count in runs do
    assert(count == 2, "one run for the twins and one for the other at " .. tick .. ": " .. count)
end

-- ---------------------------------------------------------------
-- 3. ANOTHER WORLD: an alarm that calls the air toxic whatever it reads, a
--    stock light, and a light that ignores alarms and changes color on its beat.
-- ---------------------------------------------------------------
local STOCK, DISCO = 3, 5
local ALARM_X = 4
local HARMFUL = "#FF2828"
t.world(
    [==[(
    name: "an alarm and a party",
    files: {
        "shout": (name: "shout", ext: "disl", body: r#"return { toxic = "hazard" }"#),
        "party": (name: "party", ext: "disl", body: r##"local COLORS = { "#FF00FF", "#00FFFF" }
return { color = COLORS[(beat or 0) % #COLORS + 1], brightness = 0.5, again_s = 1 }"##),
    },
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "#G..o..#",
                "########",
            ],
            structures: [
                (3, 2, "player_spawn"),
                (2, 2, "apn"),
                (3, 1, "light", { "mount": "north", "color": "#FFD6AA" }),
                (4, 1, "air_alarm", { "mount": "north", "device_link_1": "network_card", "file.shout": true, "program.alarm": "shout" }),
                (5, 1, "light", { "mount": "north", "file.party": true, "program.look": "party" }),
            ],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
)]==],
    0
)
t.join()
t.run_seconds(10)

local lamp = light(STOCK)
assert(lamp.color == HARMFUL and lamp.pulse_period_s ~= nil, "the alarm has the light red: " .. lamp.color)
near(assert(lamp.watts), TUBE_W, "and red is paid for in full")

local seen: { [string]: number } = {}
for _ = 1, 8 do
    t.run_seconds(0.5)
    local party = light(DISCO)
    seen[party.color] = (seen[party.color] or 0) + 1
    near(assert(party.watts), TUBE_W / 2, "half as bright for half the price")
end
assert(
    (seen["#FF00FF"] or 0) >= 3 and (seen["#00FFFF"] or 0) >= 3,
    "each color a second at a time: " .. (seen["#FF00FF"] or 0) .. " and " .. (seen["#00FFFF"] or 0)
)

-- The alarm is gone without a word. Its warning outlives a lost repeat or two,
-- and then the room is itself again.
assert(t.destroy(assert(t.structure_at(ALARM_X, 1)).entity) == nil, "the alarm is off the wall")
t.run_seconds(4)
assert(light(STOCK).color == HARMFUL, "one silence is not good air: " .. light(STOCK).color)
t.run_seconds(12)
lamp = light(STOCK)
assert(lamp.color == WARM and lamp.pulse_period_s == nil, "an alarm nobody hears lets go: " .. lamp.color)
near(assert(lamp.watts), TUBE_W, "back to its own tube")
assert(#t.script_errors() == 0, "the lights' handlers run cleanly")

-- ---------------------------------------------------------------
-- 4. A LAPTOP HELD TO A LIGHT is a way in and never a blow at the glass. The
--    light takes the color and half the brightness, and bills half.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "a laptop and a light",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#G.o.#",
                "######",
            ],
            structures: [
                (3, 2, "player_spawn"),
                (2, 2, "apn"),
                (3, 1, "light", { "mount": "north", "color": "#FFD6AA" }),
            ],
            items: [(3, 2, "laptop")],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
)]==],
    0
)
local p = t.join()
t.run_seconds(3)
laptop.take(p, 3, 2)
assert(laptop.connect(p, 3, 1, "light") == nil, "a closed laptop opens nothing")
assert(light(3).enabled, "and breaks nothing")
t.drop(p)
t.run_ticks(2)
laptop.ready(p, 3, 2)
assert(laptop.connect(p, 3, 1, "light") ~= nil, "a running one opens the light's workspace")
assert(light(3).enabled, "and breaks nothing")

ui_controls.script_input(p, "light_color", "#4080FF", "programming")
t.run_seconds(0.5)
ui_controls.script_input(p, "light_brightness", "50", "programming")
t.run_ticks(2)
lamp = light(3)
assert(lamp.color == "#4080FF", "the room is the color it was set: " .. lamp.color)
near(lamp.power, 0.5, "and half as bright")
near(assert(lamp.watts), TUBE_W / 2, "for half the power")
assert(#t.ledger_rows("lunatic/tfs:light_set") == 2, "both settings are on the record")

-- ---------------------------------------------------------------
-- 5. A HAND FASTER THAN THE EYE. A setting every tick, bright and dark by
--    turns, changes the light no more than three times a second, and the last
--    one is what it comes to.
-- ---------------------------------------------------------------
local ACTS, LAST = 24, 37
t.run_seconds(1)
local burning, changes = light(3).power, 0
local changed_at: number? = nil
local function watch()
    local now = light(3).power
    if math.abs(now - burning) > 1e-3 then
        if changed_at ~= nil then
            local gap = t.now() - changed_at
            assert(gap * 3 >= t.tick_hz(), "changed again after " .. gap .. " ticks")
        end
        burning, changed_at, changes = now, t.now(), changes + 1
    end
end
for act = 1, ACTS do
    local percent = if act == ACTS then LAST elseif act % 2 == 0 then 10 else 90
    ui_controls.script_input(p, "light_brightness", tostring(percent), "programming")
    t.tick()
    watch()
end
for _ = 1, t.tick_hz() do
    t.tick()
    watch()
end
assert(changes >= 2, "the light followed the hand: " .. changes)
near(light(3).power, LAST / 100, "and ends where the hand did")
assert(#t.ledger_rows("lunatic/tfs:light_set") == 2 + ACTS, "every setting is on the record")
assert(#t.script_errors() == 0, "the page's handlers run cleanly")

-- ---------------------------------------------------------------
-- 6. SIXTY-FIVE LIGHTS, NO TWO ALIKE. Both the five-second beat and the
--    box's dimming order span two query pages and several timer firings.
--    Every light changes color, dims by its own measure, then loses the grid
--    when the box sheds its lights.
-- ---------------------------------------------------------------
local FIRST, COUNT = 3, 65
local BOX_X = 2
local files: { string } = {}
local lights: { string } = {}
local cables: { string } = {}
for i = 1, COUNT do
    files[i] = `"dim{i}": (name: "dim{i}", ext: "disl", body: r##"return \{ again_s = 5, `
        .. `color = if (beat or 0) % 2 == 0 then "{WARM}" else "{GREEN}", `
        .. `brightness = {i} / {COUNT} * (if feed.low then {LOW} else 1) }"##),`
    lights[i] = `({FIRST + i - 1}, 1, "light", \{ "mount": "north", "file.dim{i}": true, "program.look": "dim{i}" }),`
end
for x = BOX_X, FIRST + COUNT do
    cables[#cables + 1] =
        `(x: {x}, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),`
end
t.world(
    [==[(
    name: "no two alike",
    files: { ]==] .. table.concat(files, "\n") .. [==[ },
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "######################################################################",
                "#....................................................................#",
                "#G...o.........o.........o.........o.........o.........o.........o...#",
                "######################################################################",
            ],
            structures: [
                (4, 2, "player_spawn"),
                (2, 2, "apn", { "l1_reserve": true }),
                ]==] .. table.concat(lights, "\n") .. [==[
            ],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                ]==] .. table.concat(cables, "\n") .. [==[
            ],
        ),
    ],
)]==],
    0
)
t.join()
t.run_seconds(6)
local function all_burn(share: number, when: string, count: number): ()
    for i = 1, count do
        near(light(FIRST + i - 1).power, i / COUNT * share, when .. ", light " .. i)
    end
end
all_burn(1, "on the mains", COUNT)
for i = 1, COUNT do
    assert(light(FIRST + i - 1).color == GREEN, "the first beat reached light " .. i)
end

power.remove({ { 1, 2 } }, {})
local brightest = FIRST + COUNT - 1
local first = false
for _ = 1, 6 * t.tick_hz() do
    t.tick()
    for x = FIRST, brightest do
        first = first or light(x).power < (x - FIRST + 1) / COUNT - 1e-3
    end
    if first then
        break
    end
end
assert(first, "the box told its lights")
t.run_ticks(3)
all_burn(LOW, "with the box low", 25)
t.run_ticks(3)
all_burn(LOW, "through the last page", COUNT)
assert(#t.script_errors() == 0, "no handler ran dry")

t.set_store_charge(BOX_X, 2, 0.10)
power.pass()
power.pass()
local gates = assert(assert(t.store_at(BOX_X, 2)).gates)
assert(gates.lighting == false and gates.environment == true, "the box still sheds its lights")
assert(assert(t.store_at(brightest, 1)).source == "store", "and they are on their own cells")
assert(#t.script_errors() == 0, "and still no handler ran dry")
