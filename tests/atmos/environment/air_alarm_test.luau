local power = require("@helpers/power")
local ui_controls = require("@helpers/ui_controls")

-- THE AIR ALARM: one wall box that minds a room's air.
--
-- It is an endpoint on the room's hub, and the room is its siblings: it reads
-- the air under them, and sets the vents and scrubbers among them. Asserted
-- here:
--
--   * shut, its window shows its own reading and nobody's controls; only the
--     word it is keyed with opens it;
--   * open, every machine beside it has its settings there, and a dial turned
--     on the alarm is the machine's dial;
--   * its modes, limits, lamp and voice.
--
-- Whose air counts and what the network hears are air_alarm_network_test.luau's;
-- what a vent does with a setpoint is vent_panel_test.luau's.

local ONE_ATM = 101.325
local TUNED = 150.0

local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. tostring(a) .. " vs " .. tostring(b))
end

local function dial(ui: ui_controls.Record, field: string): ui_controls.Record?
    local address, prop = field:match("^([^/]+)/(.+)$")
    if address == nil or prop == nil then
        return nil
    end
    for _, panel in ipairs(ui_controls.linked(ui)) do
        if panel.address == address and type(panel.live) == "table" then
            local live_prop = ui_controls.record(panel.live)[prop]
            if type(live_prop) == "table" then
                return ui_controls.record(live_prop)
            end
        end
    end
    return nil
end

-- The address of the machine called `name` among those the alarm shows.
local function beside(ui: ui_controls.Record, name: string): string?
    for _, panel in ipairs(ui_controls.linked(ui)) do
        if ui_controls.text(panel.name) == name then
            return ui_controls.text(panel.address)
        end
    end
    return nil
end

-- What the alarm's own script put in its window, whichever document holds it.
local function shown(ui: ui_controls.Record): ui_controls.Record
    local data = ui.data
    if type(ui.script) == "table" then
        data = ui_controls.record(ui.script).data
    end
    return ui_controls.record(data)
end

local function heard(player: number, needle: string): boolean
    for _, line in t.messages(player) do
        if string.find(line, needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

-- Right-click the alarm: its lock.
local function throw_lock(player: number, x: number, y: number): ()
    t.use_item(player, assert(t.target_at(player, x, y, "air_alarm")), "secondary")
    t.run_ticks(3)
end

local function open_alarm(player: number, x: number, y: number): ui_controls.Record
    t.click(player, x, y, assert(t.target_at(player, x, y, "air_alarm")))
    t.run_ticks(2)
    return ui_controls.state(player)
end

-- ---------------------------------------------------------------
-- THE BENCH. A plated room with the plumbing on show: a vent fed by a
-- pump off a canister, a scrubber on a waste main and the alarm, all on
-- the one box that feeds them. Nobody joined anything.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "air alarm bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            // One socket in the middle of the room, because three of the five
            // devices here hang on a CORD rather than on the cable under them
            // and a mount out of cord range is a mount with no address
            // (docs/POWER.md).
            rows: [
                "################",
                "#..............#",
                "#.......o......#",
                "#............ag#",
                "################",
            ],
            items: [(7, 2, "id_engineering")],
            // The waste main runs out under the west wall, so the scrubber has
            // somewhere to put what it takes (tests/room_devices_test.luau).
            conduits: [
                (x: 0, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 1, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 13, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 14, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 13, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (7, 2, "player_spawn"),
                (2, 1, "vent", { "channel": "l3" }),
                (3, 1, "pump", "running", { "dir": "west", "target_kpa": 900.0 }),
                (4, 1, "connector_port", { "pipe": "west" }),
                (4, 1, "canister", { "blend": "canister_air" }),
                (2, 2, "air_scrubber"),
                // The card is spelled out rather than left to the socket's
                // default, because this box is nothing at all without one and a
                // bench should say so (docs/map-properties/placements.md,
                // "Sockets").
                (6, 1, "air_alarm", { "lock_access": "station.engineering", "device_link_1": "network_card", "mount": "north" }),
                (13, 3, "apn"),
            ],
        ),
    ],
    roof: [
        "................",
        "................",
        "................",
        "................",
        "................",
    ],
    blends: {
        "canister_air": (rows: [("o2", 392.86967015394526), ("n2", 1477.93828296008)], temperature_k: 293.15, amount: per_m3),
    },

)]==],
    7
)

t.set_environment({ sink_k = 293.15, insolation = 0 })
local p = t.join()
t.tick()
t.run_seconds(1)

-- ---------------------------------------------------------------
-- 1. SHUT. The window opens for anybody and shows the air, and nobody's
--    controls: the alarm has no network lock to hide them for it.
-- ---------------------------------------------------------------
local panel = open_alarm(p, 6, 1)
assert(shown(panel).locked == true, "a fresh alarm is shut")
assert(#ui_controls.rows(shown(panel).readouts) >= 4, "it shows what it reads all the same")
assert(#ui_controls.linked(panel) == 0, "and nothing of the machines beside it")
assert(shown(panel).actions == nil and shown(panel).limits == nil, "nor a thing to press")
throw_lock(p, 6, 1)
assert(heard(p, "Access denied."), "a bare hand does not open it")

t.ui_close(p)
t.tick()
t.click(p, 7, 2, assert(t.target_at(p, 7, 2, "id_engineering")))
t.run_ticks(2)
assert(t.hands(p).held == "id_engineering", "the engineering ID is in hand")
throw_lock(p, 6, 1)

-- ---------------------------------------------------------------
-- 2. OPEN. The room is on it: one control panel a machine, by name and
--    address, because two vents in one room are told apart by that pair.
-- ---------------------------------------------------------------
panel = open_alarm(p, 6, 1)
assert(shown(panel).locked == false, "the engineering access opens it")
assert(panel.program_slots == nil and panel.files == nil, "its program is a laptop's business")
local vent = assert(beside(panel, "air vent"), "the vent is on it")
assert(#vent == 17, "by its address: " .. vent)
local scrubber = beside(panel, "air scrubber")
assert(scrubber ~= nil, "and the scrubber")
assert(beside(panel, "pump") ~= nil, "and the pump")

-- Four sliders a metric, from the low hazard to the high one.
local limit_rows = ui_controls.rows(shown(panel).limits)
local pressure = limit_rows[1]
assert(pressure.metric == "pressure" and pressure.unit == "kpa", "pressure comes first")
local bounds = ui_controls.rows(pressure.bounds)
assert(#bounds == 4, "four bounds")
for index, want in { 20, 50, 325, 550 } do
    assert(bounds[index].on == true and bounds[index].stock == nil, "each on, at stock")
    near(ui_controls.number(bounds[index].value), want, 1e-6, "in order")
end
assert(#ui_controls.rows(pressure.bookmarks) == 2, "with its bookmarks")

-- ---------------------------------------------------------------
-- 3. A DIAL ON THE ALARM IS THE VENT'S DIAL.
--
-- The whole point of the box, in one press. The row key is the
-- machine's address and the machine's own field name, so the alarm
-- invents no vocabulary: `target_kpa` here is `target_kpa` there.
-- ---------------------------------------------------------------
local key = vent .. "/target_kpa"
near(
    ui_controls.number(assert(dial(panel, key)).value),
    ONE_ATM,
    0.001,
    "the vent opens on tg's external_pressure_bound"
)

ui_controls.set(p, vent .. "/siphon_above_kpa", 200.0)
t.run_seconds(0.6)
ui_controls.set(p, key, TUNED)
t.run_ticks(2)
panel = ui_controls.state(p)
near(
    ui_controls.number(assert(dial(panel, key)).value),
    TUNED,
    0.001,
    "and the alarm moved it to a hundred and fifty"
)
-- The proxy reuses the vent module's own `apply`, so the row is the
-- one a hand on the casing would have left and names the MACHINE
-- rather than the console (sim/ui/settings/vent.rs).
local turned = t.ledger_rows("machine_setpoint")
local moved = false
for _, row in ipairs(turned) do
    if row.field == "target_kpa" and math.abs(ui_controls.number(row.value) - TUNED) < 0.001 then
        moved = true
    end
end
assert(
    moved,
    "a press through the proxy lands on the record like any other: " .. #turned .. " rows"
)

-- ---------------------------------------------------------------
-- 3b. REMOTE FILTER CAP (16) AND FORGED REMOTE PAYLOAD HARDENING.
-- ---------------------------------------------------------------
local errs_before = #t.script_errors()
local refused_before = #t.ledger_rows("script_effect_refused")
local scrubber_entry: ui_controls.Record? = nil
for _, entry in ipairs(ui_controls.linked(ui_controls.state(p))) do
    if entry.address == scrubber then
        scrubber_entry = entry
        break
    end
end
local sfilter = ui_controls.record(assert(ui_controls.record(assert(scrubber_entry).live).filter))
local soptions = sfilter.options :: { string }
local selected_map: { [string]: boolean } = {}
local selected_count = 0
for _, held in ipairs(sfilter.value :: { string }) do
    selected_map[held] = true
    selected_count += 1
end
local extra_gas: string? = nil
for _, opt in ipairs(soptions) do
    if not selected_map[opt] then
        if selected_count < 16 then
            ui_controls.toggle(p, assert(scrubber) .. "/filter", opt)
            t.run_seconds(0.6)
            selected_map[opt] = true
            selected_count += 1
        elseif extra_gas == nil then
            extra_gas = opt
        end
    end
end
assert(extra_gas ~= nil, "scrubber has a 17th gas option beyond cap")
ui_controls.toggle(p, assert(scrubber) .. "/filter", extra_gas)
t.run_seconds(0.6)
local latest_scrubber: ui_controls.Record? = nil
for _, entry in ipairs(ui_controls.linked(ui_controls.state(p))) do
    if entry.address == scrubber then
        latest_scrubber = entry
        break
    end
end
local final_filter = ui_controls.record(assert(ui_controls.record(assert(latest_scrubber).live).filter)).value :: { string }
assert(#final_filter == 16, "remote 17th filter click stays capped at 16: " .. #final_filter)
assert(#t.script_errors() == errs_before, "remote 17th filter click raises zero script errors")
assert(#t.ledger_rows("script_effect_refused") == refused_before, "remote 17th filter click emits zero refusals")

-- Pure resolver checks for forged keys, non-remote properties, unknown options,
-- 17th filter cap, and non-finite numeric strings.
local pipe_panel = t.content_module("pipe_panel") :: any
local sixteen: { string } = {}
local seventeen_opts: { string } = {}
for i = 1, 17 do
    local g = "g" .. tostring(i)
    table.insert(seventeen_opts, g)
    if i <= 16 then
        table.insert(sixteen, g)
    end
end
local sample_now = {
    on = { value = false },
    overclocked = { value = false },
    powered = { value = true },
    line_kpa = { value = 101.3, min = 0, max = 5000 },
    controller = { value = nil },
    service = { value = "1", options = { "1", "5", "9" } },
    filter = { value = sixteen, options = seventeen_opts },
    rate_lps = { value = 50, min = 0, max = 200 },
}
for _, bad_key in ipairs({ "overclocked", "powered", "line_kpa", "controller", "rate_lps", "bogus" }) do
    assert(pipe_panel.resolve_remote_write("remote_toggle", bad_key, nil, sample_now) == nil, `remote_toggle rejects {bad_key}`)
end
for _, bad_key in ipairs({ "overclocked", "powered", "line_kpa", "on", "bogus" }) do
    assert(pipe_panel.resolve_remote_write("remote_set", bad_key, "10", sample_now) == nil, `remote_set rejects {bad_key}`)
end
assert(pipe_panel.resolve_remote_write("remote_choice", "filter", "not_a_gas", sample_now) == nil, "unknown remote filter option rejected")
assert(pipe_panel.resolve_remote_write("remote_choice", "filter", "g17", sample_now) == nil, "17th remote filter substance rejected")
local shrunk = assert(pipe_panel.resolve_remote_write("remote_choice", "filter", "g1", sample_now))
assert(#shrunk.filter == 15, "deselecting from 16 succeeds with 15")
assert(pipe_panel.resolve_remote_write("remote_choice", "service", "99", sample_now) == nil, "unknown remote service rejected")
assert(pipe_panel.resolve_remote_write("remote_choice", "service", "1", sample_now) == nil, "unchanged remote service skipped")
assert(pipe_panel.resolve_local_write("filter", "not_a_gas", sample_now) == nil, "unknown local filter option rejected")
assert(pipe_panel.resolve_local_write("filter", "g17", sample_now) == nil, "17th local filter substance rejected")
for _, bad_num in ipairs({ "nan", "inf", "-inf", "1e400", "abc" }) do
    assert(pipe_panel.resolve_remote_write("remote_set", "rate_lps", bad_num, sample_now) == nil, `remote_set rejects {bad_num}`)
    assert(pipe_panel.resolve_local_write("rate_lps", bad_num, sample_now) == nil, `local_write rejects {bad_num}`)
end

-- ---------------------------------------------------------------
-- 4. SHUT IT AGAIN and every window on it closes, so no reader keeps the
--    controls it was opened with.
-- ---------------------------------------------------------------
throw_lock(p, 6, 1)
assert(t.ui(p) == nil, "the window closes with the lock")
panel = open_alarm(p, 6, 1)
assert(shown(panel).locked == true and #ui_controls.linked(panel) == 0, "and opens shut")
t.ui_close(p)
t.tick()

-- ---------------------------------------------------------------
-- 5. AND THE BOX SAYS SO FROM ACROSS THE ROOM. tg draws this panel with a
--    teal lamp and draws no lamp at all while it is unpowered
--    (_air_alarm.dm:557, :526-527).
-- ---------------------------------------------------------------
assert(
    assert(t.structure_at(6, 1)).sprite == "air_alarm_lit_n",
    "fed, so the lamp is on: " .. tostring(assert(t.structure_at(6, 1)).sprite)
)
power.cut({ { 14, 3 } }, { { 13, 3 } })
t.run_seconds(2)
assert(
    assert(t.structure_at(6, 1)).sprite == "air_alarm_n",
    "a dead cord is tg's no-lamp face: " .. tostring(assert(t.structure_at(6, 1)).sprite)
)

-- ---------------------------------------------------------------
-- 6. THE LIMITS: presets, edits and what a tile earns
--    (content/lib/atmos/air_alarm_{limits,readings}.luau).
-- ---------------------------------------------------------------
local limits = t.content_module("atmos/air_alarm_limits") :: any
local readings = t.content_module("atmos/air_alarm_readings") :: any
local OFF = limits.NO_LIMIT

local function limit_is(metric: string, preset: string, want: { number }): ()
    local row = limits.stock(metric, preset)
    for index, bound in limits.BOUNDS do
        near(limits.bound_of(row, bound), want[index], 1e-3, `{preset} {metric} {bound}`)
    end
end
-- tg's rows (`air_alarm_thresholds.dm:66-117`), and the gases that hurt a body
-- of this pack sooner than tg would say so.
limit_is("pressure", "standard", { 20, 50, 325, 550 })
limit_is("temperature", "standard", { 270.15, 280.15, 313.15, 340.15 })
limit_is("o2", "standard", { 16, 19, OFF, OFF })
limit_is("co2", "standard", { OFF, OFF, 5, 10 })
limit_is("ammonia", "standard", { OFF, OFF, 0.2, 0.5 })
limit_is("plasma", "standard", { OFF, OFF, 0.025, 0.05 })
limit_is("chlorine", "standard", { OFF, OFF, 0.2, 0.4 })
limit_is("hcn", "standard", { OFF, OFF, 0.005, 0.01 })
limit_is("water", "standard", { OFF, OFF, OFF, OFF })
limit_is("temperature", "cold_room", { 219.15, 239.15, 279.15, 299.15 })
limit_is("pressure", "cold_room", { ONE_ATM * 0.8, ONE_ATM * 0.9, ONE_ATM * 1.1, ONE_ATM * 1.2 })
limit_is("temperature", "kitchen", { 219.15, 239.15, 313.15, 340.15 })
limit_is("pressure", "no_checks", { OFF, OFF, OFF, OFF })
-- Every stock row is in the order an edit is held to.
for _, metric in limits.metrics({}) do
    assert(limits.ordered(limits.stock(metric, "standard")), metric .. " is in order")
end

-- Bounds are inclusive (`air_alarm_thresholds.dm:22-32`).
local std = limits.stock("pressure", "standard")
for _, case in {
    { 20.0, "hazard" },
    { 20.1, "warning" },
    { 50.0, "warning" },
    { 50.1, "none" },
    { 325.0, "warning" },
    { 550.0, "hazard" },
} do
    local value, want = case[1] :: number, case[2] :: string
    assert(limits.check(std, value) == want, `{value} kPa is {want}`)
end
assert(limits.check(limits.stock("pressure", "no_checks"), 0) == "none", "no limit, no word")

-- What one tile's air earns, a cause at a time.
local STANDARD = limits.set_of({}, "standard")
local function judged(gases: { [string]: number }, pressure_kpa: number, temp_k: number): any
    local contents = {}
    for key, moles in gases do
        contents[key] = { gas = moles }
    end
    contents.lube = { liquid = 4900 }
    return readings.judge(
        STANDARD,
        { pressure_kpa = pressure_kpa, temp_k = temp_k, moles = 5000, contents = contents }
    )
end
local function causes_are(judgment: any, want: { [string]: string }, what: string): ()
    for _, cause in readings.CAUSES do
        assert(
            judgment.causes[cause] == want[cause],
            `{what}: {cause} is {judgment.causes[cause]}, not {want[cause]}`
        )
    end
end
causes_are(judged({ o2 = 21, n2 = 79 }, ONE_ATM, 293.15), {}, "air over a puddle")
causes_are(judged({ n2 = 100 }, ONE_ATM, 293.15), { oxygen = "hazard" }, "nitrogen")
causes_are(judged({ o2 = 22, n2 = 72, co2 = 6 }, 100, 293.15), { toxic = "warning" }, "stale air")
causes_are(judged({ o2 = 22, n2 = 77.96, plasma = 0.04 }, 100, 293.15), { toxic = "warning" }, "a trace")
causes_are(judged({ o2 = 22, n2 = 77.4, plasma = 0.6 }, 100, 293.15), { toxic = "hazard" }, "plasma")
causes_are(judged({ o2 = 22, n2 = 78 }, 100, 400), { temperature = "hazard" }, "an oven")
causes_are(judged({}, 0, 2.7), { pressure = "hazard", oxygen = "hazard" }, "nothing at all")

-- The line it speaks (`_air_alarm.dm:602-624`), and this pack's two for gas.
local speech = readings.WARNING_KEYS
local BREATHABLE = { o2 = 21, n2 = 79 }
for _, case in {
    { 10, 250, "low_pressure_low_temp" },
    { 10, 360, "low_pressure_high_temp" },
    { 600, 360, "high_pressure_high_temp" },
    { 600, 250, "high_pressure_low_temp" },
    { 10, 293, "low_pressure" },
    { 600, 293, "high_pressure" },
    { ONE_ATM, 250, "low_temp" },
    { ONE_ATM, 360, "high_temp" },
} do
    local judgment = judged(BREATHABLE, case[1] :: number, case[2] :: number)
    assert(readings.warning_key(judgment) == speech[case[3]], tostring(case[3]))
end
assert(readings.warning_key(judged({ n2 = 100 }, ONE_ATM, 293)) == speech.oxygen, "no oxygen")
assert(
    readings.warning_key(judged({ o2 = 60, n2 = 39, plasma = 1 }, 10, 293)) == speech.toxic,
    "gas before pressure"
)
assert(readings.warning_key(judged(BREATHABLE, ONE_ATM, 293)) == nil, "good air, no word")

-- A crowded room is cut short, but its program can still find every cause at
-- its worst in the first row that names it: the stock answer.
local crowd, truth = {}, readings.calm()
for index = 1, 60 do
    local judgment = if index == 60
        then judged({ o2 = 22, n2 = 78 }, 100, 320)
        elseif index > 40 then judged({ n2 = 100 }, ONE_ATM, 293)
        else judged({ o2 = 60, n2 = 39, plasma = 1 }, 100, 293)
    readings.merge(truth, judgment)
    crowd[index] =
        { mac = tostring(index), class = "atmos", pressure_kpa = 100, temp_k = 293, judgment = judgment }
end
local rows = readings.rows(crowd)
assert(#rows == readings.MAX_READINGS, "the list is bounded: " .. #rows)
local say = {}
for _, reading in rows do
    if reading.cause ~= nil and say[reading.cause] == nil then
        say[reading.cause] = reading.level
    end
end
causes_are({ causes = say }, truth.causes, "what the program finds")
assert(say.temperature == "warning" and say.oxygen == "hazard", "the rare ones included")

-- What a program may answer.
assert(next(readings.read_answer(nil).causes) == nil, "nothing is nothing to say")
assert(readings.read_answer({ toxic = "hazard" }).causes.toxic == "hazard", "a cause at a level")
for _, bad in { "toxic", { toxic = "clear" }, { fire = "hazard" }, { "toxic" }, { firelocks = "toggle" } } :: { any } do
    assert(readings.read_answer(bad) == nil, "anything else is no answer")
end

-- Edits, in the words the panel sends.
local set = assert(limits.parse_set("pressure warning_min 80"))
assert(set.metric == "pressure" and set.bound == "warning_min" and set.value == 80, "set parses")
assert(assert(limits.parse_set("o2 hazard_min off")).value == OFF, "off is no limit")
for _, bad in {
    "pressure warning_min -99",
    "pressure warning_min -1",
    "pressure warning_min 1001",
    "pressure warning_min nan",
    "pressure bogus 10",
    "vibes warning_min 10",
} do
    assert(limits.parse_set(bad) == nil, "refused: " .. bad)
end
local edited = assert(limits.apply({}, set, "standard"))
near(edited.pressure.warning_min, 80, 1e-6, "the change is kept")
local back = assert(limits.parse_reset("pressure warning_min"))
assert(assert(limits.apply(edited, back, "standard")).pressure == nil, "and dropped at stock")
assert(next(limits.apply(edited, assert(limits.parse_reset("all")), "standard")) == nil, "all of them")
for _, crossed in { "pressure hazard_min 60", "pressure warning_max 560", "pressure warning_min 400" } do
    local made, why = limits.apply({}, assert(limits.parse_set(crossed)), "standard")
    assert(made == nil and why == "order", "out of order: " .. crossed)
end

-- THE FULLEST WINDOW. `ui.open` takes a view of 1024 values at most, each table
-- and each scalar one, and a window over it never opens. Everything at once:
-- open and emagged, every metric changed, more gases than there is room for,
-- none of them with a name, and more bad fixtures than it lists.
local function values(value: unknown): number
    local count = 1
    if type(value) == "table" then
        for _, child in value :: { [unknown]: unknown } do
            count += values(child)
        end
    end
    return count
end
local METRICS = { "pressure", "temperature", "o2", "n2", "co2", "ammonia", "bromine", "chlorine",
    "ethane", "ethanol", "fluorine", "hcn", "hydrogen", "iodine", "methane", "n2o", "plasma",
    "tritium", "uf6", "water" }
local VALUE_BUDGET = 900
local alarm_panel = t.content_module("atmos/air_alarm_panel") :: any
local everything: any = {}
for _, metric in METRICS do
    everything = assert(
        limits.apply(everything, assert(limits.parse_set(metric .. " all 0")), "standard")
    )
end
assert(#limits.metrics(everything) == #METRICS, "every metric has its row")
local stray = { key = "vibes", hazard_min = 1, warning_min = 1, warning_max = 1, hazard_max = 1 }
assert(next(limits.from_entries({ stray })) == nil, "and nothing else ever has")
local air, bad = {}, {}
for index = 1, 30 do
    air[index] = { key = "unnamed_" .. index, partial_kpa = index, share = index / 465, alert = "none" }
    bad[index] = {
        entity = { name = "air sensor" },
        mac = tostring(index),
        class = "sensor",
        pressure_kpa = 0,
        temp_k = 400,
        judgment = {
            causes = { toxic = "hazard", temperature = "hazard", pressure = "hazard", oxygen = "hazard" },
        },
    }
end
air[1].alert, air[2].alert = "warning", "hazard"
local fullest, fullest_acts = alarm_panel.build({
    locked = false,
    online = true,
    mode = "vent_siphon",
    danger = "hazard",
    preset = "standard",
    manual_alarm = true,
    emagged = true,
    program_faulted = true,
    overrides = everything,
    detail = {
        pressure_kpa = 0,
        temp_k = 400,
        pressure_alert = "hazard",
        temp_alert = "hazard",
        gases = air,
    },
    samples = bad,
})
assert(values(fullest) <= VALUE_BUDGET, "the fullest window fits: " .. values(fullest))
local act_count = 0
for _ in fullest_acts do
    act_count += 1
end
assert(act_count <= 32, "with no more acts than a window may have: " .. act_count)
assert(#fullest.sources == 8 and #fullest.gases == 8 and fullest.more_gases == 22, "lists are cut")
assert(
    fullest.gases[1].kpa == 2 and fullest.gases[2].kpa == 1 and fullest.gases[3].kpa == 30,
    "a hazard, a warning, then the most of it"
)

local alarm_modes = t.content_module("atmos/air_alarm_modes") :: any
-- Vent & scrubber mode property mapping, including unclipped rank-2 max_kpa
-- and skipping liquid-only sumps (`floor_kpa == nil`).
local vent_now_clipped = {
    on = { value = true },
    release_below_kpa = { value = ONE_ATM, min = 0, max = ONE_ATM },
    target_kpa = { value = ONE_ATM, min = ONE_ATM, max = 109.431 },
    siphon_above_kpa = { value = 109.431, min = ONE_ATM, max = 4500.0 },
}
local vent_draft = assert(alarm_modes.vent_values_for_mode("draft", vent_now_clipped))
near(vent_draft.target_kpa, ONE_ATM * 2, 1e-4, "draft uses unclipped rank-2 ceiling")
near(vent_draft.release_below_kpa, ONE_ATM * 2, 1e-4, "draft release_below_kpa = 2 atm")
near(vent_draft.siphon_above_kpa, ONE_ATM * 2 * 1.08, 1e-3, "draft dead band scales")
local vent_refill = assert(alarm_modes.vent_values_for_mode("refill", vent_now_clipped))
near(vent_refill.target_kpa, ONE_ATM * 3, 1e-4, "refill targets 3 atm")
local vent_flood = assert(alarm_modes.vent_values_for_mode("flood", vent_now_clipped))
near(vent_flood.target_kpa, 4500.0, 1e-4, "flood opens to full ceiling")
local vent_vsiphon = assert(alarm_modes.vent_values_for_mode("vent_siphon", vent_now_clipped))
assert(vent_vsiphon.on == true and vent_vsiphon.siphon_above_kpa == 0.0, "vent_siphon empties via vent")
for _, off_mode in { "cycle", "siphon", "panic_siphon", "off" } do
    local vw = assert(alarm_modes.vent_values_for_mode(off_mode, vent_now_clipped))
    assert(vw.on == false, off_mode .. " shuts vents off")
end

local all_gases = {
    "o2", "n2", "co2", "ammonia", "chlorine", "fluorine", "hcn", "hydrogen",
    "n2o", "plasma", "tritium", "uf6", "bromine", "ethane", "ethanol", "iodine",
    "methane", "water", "extra_19",
}
local scrub_now = {
    on = { value = true },
    whole_air = { value = true },
    floor_kpa = { value = 100.0, min = 0, max = 4500.0 },
    rate_lps = { value = 5.0, min = 0, max = 200.0 },
    service = { value = "1", options = { "1", "5", "9" } },
    filter = { value = { "co2" }, options = all_gases },
}
local sc_contam = assert(alarm_modes.scrubber_values_for_mode("contaminated", scrub_now))
assert(sc_contam.whole_air == false and sc_contam.service == "9", "contaminated widens sieve")
assert(#sc_contam.filter == 16, "contaminated caps filter at MAX_FILTER_SUBSTANCES (16)")
assert(table.find(sc_contam.filter, "o2") == nil and table.find(sc_contam.filter, "n2") == nil, "contaminated spares o2/n2")
assert(table.find(sc_contam.filter, "co2") ~= nil and table.find(sc_contam.filter, "plasma") ~= nil, "contaminated prioritizes co2 & poisons")
local sump_now = { on = { value = true }, whole_air = { value = true }, rate_lps = { value = 5.0, min = 0, max = 50.0 } }
assert(alarm_modes.scrubber_values_for_mode("panic_siphon", sump_now) == nil, "liquid sump pump skipped")
assert(alarm_modes.should_cycle_replace("cycle", 5.066) == true, "cycle auto-replaces below 0.05 atm")
assert(alarm_modes.should_cycle_replace("cycle", 5.067) == false, "cycle waits at or above 0.05 atm")
assert(alarm_modes.should_cycle_replace("siphon", 0.5) == false, "siphon does not auto-refill")

-- ---------------------------------------------------------------
-- 7. MODES drive the vents and scrubbers beside the alarm and no others,
--    behind its lock; and Cycle turns to Filtering by itself.
-- ---------------------------------------------------------------
local function status_of(player: number, x: number, y: number): ui_controls.Record
    local target = assert(t.target_at(player, x, y, "air_alarm"), "air_alarm target visible")
    return ui_controls.record(t.field(target, "lunatic/tfs:air_alarm_status"))
end

local function linked_live(ui_state: ui_controls.Record, name: string): ui_controls.Record
    for _, panel_entry in ui_controls.linked(ui_state) do
        if ui_controls.text(panel_entry.name) == name then
            return ui_controls.record(panel_entry.live)
        end
    end
    error("missing linked panel for " .. name)
end

local function live_val(live_table: ui_controls.Record, prop: string): unknown
    return ui_controls.record(live_table[prop]).value
end

local function step_x(player: number, target_x: number)
    for _ = 1, 16 do
        local at_x = t.pos(player)
        if at_x == target_x then
            return
        end
        local dir: "east" | "west" = if at_x < target_x then "east" else "west"
        t.move(player, dir)
        t.run_ticks(4)
    end
    error("could not step to x=" .. target_x)
end

t.world(
    [==[(
    name: "air alarm modes bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "##########",
                "#...#....#",
                "#.o.#..ag#",
                "##########",
            ],
            items: [(1, 2, "id_engineering")],
            conduits: [
                // Waste main (l2, 9 lengths = 0.83 m3 with port); scrubber claims (2, 1).
                (x: 0, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 0, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 1, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 2, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 4, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 5, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 6, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                // Supply main (l4) from canister in utility room into the vent at (3, 1).
                (x: 4, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                // Power backbone (l2) and room circuit (l1).
                (x: 7, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "player_spawn"),
                (1, 1, "air_alarm", { "lock_access": "station.engineering", "device_link_1": "network_card", "mount": "north" }),
                (2, 1, "air_scrubber", "scrubbing"),
                (3, 1, "vent"),
                // On a hub of its own under the same box: a niece, not a sibling.
                // Unpiped on l3, so it moves no air during Cycle.
                (2, 2, "access_point", { "mount": "south" }),
                (3, 2, "vent", { "channel": "l3" }),
                (6, 1, "connector_port", { "channel": "l4", "pipe": "west" }),
                (6, 1, "canister", { "blend": "canister_air", "open": true }),
                (7, 2, "apn"),
            ],
            links: [(7, 2, 1, 1), (7, 2, 2, 1), (7, 2, 3, 1), (2, 2, 3, 2)],
        ),
    ],
    roof: [
        "..........",
        "..........",
        "..........",
        "..........",
    ],
    blends: {
        "canister_air": (rows: [("o2", 392.86967015394526), ("n2", 1477.93828296008)], temperature_k: 293.15, amount: per_m3),
    },
)]==],
    7
)

t.set_round_flag("lunatic/tfs:breathing", false)
t.set_environment({ sink_k = 293.15, insolation = 0 })
local mp = t.join()
t.tick()
t.run_seconds(1)

-- Boot settled to normal lamp and teal indicator light.
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_lit_n", "boot sprite is lit north mount")
local boot_light = assert(t.light_at(1, 1), "alarm indicator light exists")
assert(boot_light.lit and boot_light.color == "#00FFCC", "boot glow is normal teal")
local boot_status = status_of(mp, 1, 1)
assert(boot_status.mode == "filtering" and boot_status.danger == "none" and boot_status.preset == "standard", "boot status defaults")

-- Shut, the alarm offers no mode at all; its ID opens it.
t.click(mp, 1, 2, assert(t.target_at(mp, 1, 2, "id_engineering")))
t.run_ticks(2)
assert(shown(open_alarm(mp, 1, 1)).actions == nil, "a shut alarm offers no mode")
throw_lock(mp, 1, 1)
open_alarm(mp, 1, 1)
ui_controls.details(mp)

local function ledger_int(raw: unknown): number?
    if type(raw) == "number" then
        return raw
    end
    if type(raw) == "string" then
        return tonumber(raw)
    end
    return nil
end

local mode_ledger_before = #t.ledger_rows("lunatic/tfs:air_alarm_mode")
ui_controls.script_action(mp, "mode_off")
t.run_ticks(2)
local mstate = ui_controls.state(mp)
assert(status_of(mp, 1, 1).mode == "off", "mode switched to off")
assert(live_val(linked_live(mstate, "air vent"), "on") == false, "off shuts the vent beside it")
assert(live_val(linked_live(mstate, "air scrubber"), "on") == false, "off shuts the scrubber beside it")
local mode_rows = t.ledger_rows("lunatic/tfs:air_alarm_mode")
assert(#mode_rows == mode_ledger_before + 1, "mode switch recorded on ledger")
local last_mode_fields = ui_controls.record(mode_rows[#mode_rows].fields)
assert(last_mode_fields.mode == "off" and ledger_int(last_mode_fields.members) == 2, "ledger records mode and 2 machines")

ui_controls.script_action(mp, "mode_draft")
t.run_ticks(2)
mstate = ui_controls.state(mp)
local vl = linked_live(mstate, "air vent")
local sl = linked_live(mstate, "air scrubber")
assert(status_of(mp, 1, 1).mode == "draft", "mode switched to draft")
assert(live_val(vl, "on") == true, "draft enables vent")
near(ui_controls.number(live_val(vl, "target_kpa")), ONE_ATM * 2, 0.01, "draft vent target = 2 atm")
near(ui_controls.number(live_val(vl, "release_below_kpa")), ONE_ATM * 2, 0.01, "draft vent release = 2 atm")
assert(live_val(sl, "on") == true and live_val(sl, "whole_air") == true, "draft sets scrubber to whole-air siphon")
near(ui_controls.number(live_val(sl, "floor_kpa")), 0.0, 0.01, "draft drops scrubber floor to 0")
near(ui_controls.number(live_val(sl, "rate_lps")), 200.0, 0.01, "draft sets scrubber rate to 200 L/s")
assert(live_val(sl, "service") == "1", "draft keeps scrubber single-tile")

ui_controls.script_action(mp, "mode_refill")
t.run_ticks(2)
mstate = ui_controls.state(mp)
vl = linked_live(mstate, "air vent")
sl = linked_live(mstate, "air scrubber")
assert(status_of(mp, 1, 1).mode == "refill", "mode switched to refill")
near(ui_controls.number(live_val(vl, "target_kpa")), ONE_ATM * 3, 0.01, "refill vent target = 3 atm")
assert(live_val(sl, "whole_air") == false and live_val(sl, "service") == "1", "refill returns scrubber to CO2 sieve")
near(ui_controls.number(live_val(sl, "floor_kpa")), 100.0, 0.01, "refill restores scrubber floor")

ui_controls.script_action(mp, "mode_contaminated")
t.run_ticks(2)
mstate = ui_controls.state(mp)
vl = linked_live(mstate, "air vent")
sl = linked_live(mstate, "air scrubber")
assert(status_of(mp, 1, 1).mode == "contaminated", "mode switched to contaminated")
near(ui_controls.number(live_val(vl, "target_kpa")), ONE_ATM, 0.01, "contaminated vent target = 1 atm")
assert(live_val(sl, "whole_air") == false and live_val(sl, "service") == "9", "contaminated widens scrubber")
near(ui_controls.number(live_val(sl, "rate_lps")), 200.0, 0.01, "contaminated scrubber runs at 200 L/s")
local contam_filter = live_val(sl, "filter") :: { string }
assert(#contam_filter == 16, "contaminated selects all 16 non-o2/n2 gases: " .. #contam_filter)
assert(table.find(contam_filter, "o2") == nil and table.find(contam_filter, "n2") == nil, "contaminated spares o2/n2")
assert(table.find(contam_filter, "co2") ~= nil and table.find(contam_filter, "plasma") ~= nil, "contaminated scrubs co2 and plasma")

ui_controls.script_action(mp, "mode_siphon")
t.run_ticks(2)
mstate = ui_controls.state(mp)
assert(live_val(linked_live(mstate, "air vent"), "on") == false, "siphon shuts vent")
assert(live_val(linked_live(mstate, "air scrubber"), "whole_air") == true, "siphon runs whole-air")
assert(live_val(linked_live(mstate, "air scrubber"), "service") == "1", "siphon keeps service = 1")

ui_controls.script_action(mp, "mode_panic_siphon")
t.run_ticks(2)
mstate = ui_controls.state(mp)
assert(live_val(linked_live(mstate, "air vent"), "on") == false, "panic_siphon shuts vent")
assert(live_val(linked_live(mstate, "air scrubber"), "whole_air") == true, "panic_siphon runs whole-air")
assert(live_val(linked_live(mstate, "air scrubber"), "service") == "9", "panic_siphon enables widenet")

ui_controls.script_action(mp, "mode_filtering")
t.run_ticks(2)
mstate = ui_controls.state(mp)
vl = linked_live(mstate, "air vent")
sl = linked_live(mstate, "air scrubber")
assert(status_of(mp, 1, 1).mode == "filtering", "mode returned to filtering")
assert(live_val(vl, "on") == true, "filtering enables vent")
near(ui_controls.number(live_val(vl, "target_kpa")), ONE_ATM, 0.01, "filtering vent target = 1 atm")
assert(live_val(sl, "whole_air") == false and live_val(sl, "service") == "1", "filtering sets normal sieve")
local filt_list = live_val(sl, "filter") :: { string }
assert(#filt_list == 1 and filt_list[1] == "co2", "filtering scrubs co2 only")

-- The vent on the other hub took no mode from it.
t.ui_close(mp)
t.tick()
step_x(mp, 2)
t.click(mp, 3, 2, assert(t.target_at(mp, 3, 2, "vent")))
t.run_ticks(2)
local niece_live = ui_controls.live(ui_controls.state(mp))
assert(live_val(niece_live, "on") == true, "the niece vent stayed on")
near(ui_controls.number(live_val(niece_live, "target_kpa")), ONE_ATM, 0.01, "the niece vent stayed at 1 atm")

-- Cycle mode: depressurize below 0.05 atm while locked and closed, then verify
-- automatic switch back to Filtering and room refill.
t.ui_close(mp)
t.tick()
step_x(mp, 1)
open_alarm(mp, 1, 1)
ui_controls.details(mp)
ui_controls.script_action(mp, "mode_cycle")
t.run_ticks(2)
assert(status_of(mp, 1, 1).mode == "cycle", "mode entered cycle")
throw_lock(mp, 1, 1)

local cycled = false
local min_pressure = 999.0
for _ = 1, 120 do
    t.run_seconds(1)
    t.set_health(mp, { brute = 0, burn = 0, oxy = 0, tox = 0 })
    local p_now = t.room_pressure(1, 1) or 0
    if p_now < min_pressure then
        min_pressure = p_now
    end
    if status_of(mp, 1, 1).mode == "filtering" then
        cycled = true
        break
    end
end
assert(cycled, "cycle auto-replaced to filtering below 0.05 atm (min p=" .. tostring(min_pressure) .. ")")
assert(min_pressure < 20.0, "room depressurized before cycle auto-refill: " .. tostring(min_pressure))
for _ = 1, 10 do
    t.run_seconds(2)
    t.set_health(mp, { brute = 0, burn = 0, oxy = 0, tox = 0 })
end
local refilled_pressure = t.room_pressure(1, 1) or 0
assert(
    refilled_pressure > 60.0 and refilled_pressure > min_pressure + 30.0,
    "vent resumed refilling room after cycle: " .. tostring(min_pressure) .. " -> " .. tostring(refilled_pressure)
)
throw_lock(mp, 1, 1)
mstate = open_alarm(mp, 1, 1)
assert(live_val(linked_live(mstate, "air vent"), "on") == true, "cycle auto-refill re-enabled vent")
assert(live_val(linked_live(mstate, "air scrubber"), "whole_air") == false, "cycle auto-refill returned scrubber to filtering")
assert(live_val(linked_live(mstate, "air scrubber"), "service") == "1", "cycle auto-refill cleared widenet")
assert(#t.script_errors() == 0, "zero script errors during mode bench")

-- ---------------------------------------------------------------
-- 8. LIVE LIMITS, SPOKEN WARNINGS AND PRESETS, on no network at all: the
--    box feeding these rooms has no card, and none of this needs one.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "air alarm thresholds bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#.oag#",
                "######",
            ],
            items: [(1, 2, "id_engineering")],
            conduits: [
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "player_spawn"),
                (1, 1, "air_alarm", { "lock_access": "station.engineering", "mount": "north" }),
                (3, 2, "apc"),
            ],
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

t.set_round_flag("lunatic/tfs:breathing", false)
t.set_environment({ sink_k = 293.15, insolation = 0 })
local tp = t.join()
t.tick()
t.run_seconds(1)

assert(status_of(tp, 1, 1).danger == "none", "starts normal")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_lit_n", "starts teal lit")

t.click(tp, 1, 2, assert(t.target_at(tp, 1, 2, "id_engineering")))
t.run_ticks(2)
throw_lock(tp, 1, 1)
open_alarm(tp, 1, 1)
ui_controls.details(tp)

-- Manual alarm trigger and reset.
ui_controls.script_action(tp, "alarm_trigger")
t.run_ticks(2)
assert(status_of(tp, 1, 1).danger == "hazard", "manual trigger raises hazard")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_hazard_n", "hazard lamp face")
assert(assert(t.light_at(1, 1)).color == "#FF0022", "hazard red glow")

ui_controls.script_action(tp, "alarm_reset")
t.run_ticks(2)
assert(status_of(tp, 1, 1).danger == "none", "manual reset clears hazard")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_lit_n", "normal lamp restored")

-- Changed limits: a warning, a hazard spoken aloud, two refusals and a reset.
local limit_rows_before = #t.ledger_rows("lunatic/tfs:air_alarm_threshold")
ui_controls.script_input(tp, "set_threshold", "pressure warning_min 110")
t.run_ticks(2)
assert(status_of(tp, 1, 1).danger == "warning", "pressure <= 110 custom warning_min triggers minor warning")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_warning_n", "warning lamp face")
assert(assert(t.light_at(1, 1)).color == "#FFAA00", "warning yellow glow")

t.run_seconds(0.6)
ui_controls.script_input(tp, "set_threshold", "pressure hazard_min 105")
t.run_ticks(2)
assert(status_of(tp, 1, 1).danger == "hazard", "pressure <= 105 custom hazard_min triggers major hazard")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_hazard_n", "major hazard lamp face")
assert(#t.ledger_rows("lunatic/tfs:air_alarm_threshold") == limit_rows_before + 2, "both edits recorded")
t.run_seconds(0.6)
ui_controls.script_input(tp, "set_threshold", "pressure hazard_min 200")
t.run_ticks(2)
assert(#t.ledger_rows("lunatic/tfs:air_alarm_threshold") == limit_rows_before + 2, "a hazard past its warning is refused")
assert(heard(tp, "must stay in order"), "and says why")

t.run_seconds(2.5)
assert(heard(tp, "Danger! Low pressure detected."), "sweep broadcasts spoken low-pressure hazard")

ui_controls.script_input(tp, "reset_threshold", "pressure")
t.run_ticks(2)
assert(status_of(tp, 1, 1).danger == "none", "resetting the pressure limits restores calm")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_lit_n", "normal lamp after the reset")

t.run_seconds(0.6)
ui_controls.script_input(tp, "set_threshold", "pressure warning_min -99")
t.run_ticks(2)
assert(status_of(tp, 1, 1).danger == "none", "a negative limit is refused")

-- Gas threshold escalation (CO2 minor -> major) and presets (`no_checks` / `standard`).
for _, tile_xy in { { 1, 1 }, { 2, 1 }, { 3, 1 }, { 4, 1 }, { 1, 2 }, { 2, 2 }, { 3, 2 } } do
    assert(t.foul_room(tile_xy[1], tile_xy[2], "co2", 10.0), "inject minor CO2")
end
t.run_seconds(4)
assert(status_of(tp, 1, 1).danger == "warning", "7.1 kPa CO2 triggers minor warning")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_warning_n", "CO2 warning face")

for _, tile_xy in { { 1, 1 }, { 2, 1 }, { 3, 1 }, { 4, 1 }, { 1, 2 }, { 2, 2 } } do
    assert(t.foul_room(tile_xy[1], tile_xy[2], "co2", 10.0), "inject major CO2")
end
t.run_seconds(4)
assert(status_of(tp, 1, 1).danger == "hazard", "13.2 kPa CO2 triggers major hazard")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_hazard_n", "CO2 hazard face")

ui_controls.script_action(tp, "preset_no_checks")
t.run_ticks(2)
assert(status_of(tp, 1, 1).preset == "no_checks" and status_of(tp, 1, 1).danger == "none", "no_checks silences gas hazard")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_lit_n", "no_checks restores normal lamp")

ui_controls.script_action(tp, "preset_standard")
t.run_ticks(2)
assert(status_of(tp, 1, 1).preset == "standard" and status_of(tp, 1, 1).danger == "hazard", "standard restores hazard")

-- Cold room preset (`259.15 K` at `101.325 kPa`).
t.world(
    [==[(
    name: "air alarm cold room bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#.oag#",
                "######",
            ],
            items: [(1, 2, "id_engineering")],
            painted: [
                (1, 1, "cold_air"), (2, 1, "cold_air"), (3, 1, "cold_air"), (4, 1, "cold_air"),
                (1, 2, "cold_air"), (2, 2, "cold_air"), (3, 2, "cold_air"), (4, 2, "cold_air"),
            ],
            conduits: [
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "player_spawn"),
                (1, 1, "air_alarm", { "lock_access": "station.engineering", "mount": "north" }),
                (3, 2, "apc"),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
    blends: {
        "cold_air": (rows: [("o2", 9.876), ("n2", 37.152)], temperature_k: 259.15, amount: per_m3),
    },
)]==],
    7
)

t.set_round_flag("lunatic/tfs:breathing", false)
t.set_environment({ sink_k = 259.15, insolation = 0 })
local cp = t.join()
t.tick()
t.run_seconds(2.5)

assert(status_of(cp, 1, 1).danger == "hazard", "259.15 K cold room trips standard temperature hazard")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_hazard_n", "cold room starts on hazard face")
assert(heard(cp, "Danger! Low temperature detected."), "cold room broadcasts low-temperature warning")

t.click(cp, 1, 2, assert(t.target_at(cp, 1, 2, "id_engineering")))
t.run_ticks(2)
throw_lock(cp, 1, 1)
open_alarm(cp, 1, 1)
ui_controls.details(cp)
ui_controls.script_action(cp, "preset_cold_room")
t.run_ticks(2)
assert(status_of(cp, 1, 1).preset == "cold_room" and status_of(cp, 1, 1).danger == "none", "cold_room preset clears 259.15 K alarm")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_lit_n", "cold_room preset restores teal lamp")
assert(assert(t.light_at(1, 1)).color == "#00FFCC", "cold_room preset restores teal glow")

-- ---------------------------------------------------------------
-- 9. A FULL WINDOW OPENS. Limits of nothing put every cause at fault on
--    every tile and every gas there is on the list; eight sensors beside the
--    alarm make more bad fixtures than the window has rows for.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "air alarm full window bench",
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "############",
                "#..........#",
                "#.o.......g#",
                "############",
            ],
            structures: [
                (1, 2, "player_spawn"),
                (1, 1, "air_alarm", { "device_link_1": "network_card", "mount": "north" }),
                (2, 1, "air_sensor", { "mount": "north" }),
                (3, 1, "air_sensor", { "mount": "north" }),
                (4, 1, "air_sensor", { "mount": "north" }),
                (5, 1, "air_sensor", { "mount": "north" }),
                (6, 1, "air_sensor", { "mount": "north" }),
                (7, 1, "air_sensor", { "mount": "north" }),
                (8, 1, "air_sensor", { "mount": "north" }),
                (9, 1, "air_sensor", { "mount": "north" }),
                (9, 2, "apn"),
            ],
            links: [(9, 2, 1, 1), (9, 2, 2, 1), (9, 2, 3, 1), (9, 2, 4, 1), (9, 2, 5, 1), (9, 2, 6, 1), (9, 2, 7, 1), (9, 2, 8, 1), (9, 2, 9, 1)],
            conduits: [
                (x: 10, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "............",
        "............",
        "............",
        "............",
    ],
)]==],
    7
)

t.set_round_flag("lunatic/tfs:breathing", false)
t.set_environment({ sink_k = 293.15, insolation = 0 })
local fp = t.join()
t.run_seconds(2)
throw_lock(fp, 1, 1)
local full = open_alarm(fp, 1, 1)
assert(shown(full).limits ~= nil, "it opens on ordinary air")
ui_controls.details(fp)
for _, metric in METRICS do
    ui_controls.script_input(fp, "set_threshold", metric .. " all 0")
    t.run_seconds(0.6)
end
t.ui_close(fp)
t.tick()
full = open_alarm(fp, 1, 1)
local seen = shown(full)
assert(#ui_controls.rows(seen.limits) == #METRICS, "the full window opens, with every metric")
assert(#ui_controls.rows(seen.sources) == 8, "eight fixtures")
assert(#ui_controls.rows(seen.gases) == 8 and seen.more_gases == 10, "eight gases and ten more")
assert(values(seen) <= VALUE_BUDGET, "inside its budget: " .. values(seen))
assert(#t.script_errors() == 0, "zero script errors across all air alarm tests")
