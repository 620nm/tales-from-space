-- Research Server Rack: ten independent bays with gaps, department colors,
-- click+drag move/swap via t.ui_drop and arrow fallback, physical-access
-- guards, linear elastic power draw with soft-share throttling, LED colors,
-- thermal dissipation into room air vs E/W pipes (never 4 K vacuum), safety
-- trip at 120 C, and manual restart.
local palette = t.content_module("colors/palette") :: any
local server_state = t.content_module("research/server_state") :: any

local function make_map(
    with_ew_pipes: boolean,
    with_ns_pipes: boolean,
    vacuum: boolean,
    solar_power: boolean,
    pipe_temp_k: number?
): string
    local p_temp = if pipe_temp_k ~= nil then pipe_temp_k else 273.15
    local env = if vacuum
        then '(kind: Exact(space), gravity_m_s2: Exact(0.0))'
        else '(kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15))'
    local floor = if vacuum
        then "'.': (composition: (components: [(component: \"station_base\")])),"
        else "'.': (composition: (components: [(component: \"station_base\"), (component: \"floor_tiles\")])),"
    local gen_proto = if solar_power then "solar" else "generator"
    local pipes: { string } = {}
    if with_ew_pipes then
        pipes[#pipes + 1] = '                (x: 2, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("pipe_gas")),'
        pipes[#pipes + 1] = '                (x: 4, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("pipe_gas")),'
    end
    if with_ns_pipes then
        pipes[#pipes + 1] = '                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),'
        pipes[#pipes + 1] = '                (x: 3, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),'
    end
    local pipe_block = table.concat(pipes, "\n")
    local painted = ""
    if vacuum then
        local vac_rows: { string } = {}
        for y = 1, 3 do
            for x = 1, 5 do
                vac_rows[#vac_rows + 1] = "(" .. tostring(x) .. ", " .. tostring(y) .. ', "airless")'
            end
        end
        painted = "painted: [" .. table.concat(vac_rows, ", ") .. "],\n            "
    else
        painted = 'painted: [(3, 2, "room")],\n            '
    end
    local blend_rows: { string } = {}
    if vacuum then
        blend_rows[#blend_rows + 1] = '"airless": (rows: [], temperature_k: 4.0, amount: per_m3)'
    else
        blend_rows[#blend_rows + 1] = '"room": (rows: [("o2", 26.19), ("n2", 98.53)], temperature_k: 293.15, amount: total)'
    end
    if with_ew_pipes then
        blend_rows[#blend_rows + 1] = '"pipe_gas": (rows: [("n2", 500.0)], temperature_k: ' .. tostring(p_temp) .. ', amount: per_m3)'
    end
    local blends = "blends: { " .. table.concat(blend_rows, ", ") .. " },\n"
    local roof = if vacuum
        then ""
        else "    roof: [\n        \".......\",\n        \".......\",\n        \".......\",\n        \".......\",\n        \".......\",\n    ],\n"
    return [==[(
    name: "research server rack bench",
    environment: ]==] .. env .. [==[,
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        ]==] .. floor .. [==[
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#.....#",
                "#######",
            ],
            ]==] .. painted .. [==[structures: [
                (1, 2, "]==] .. gen_proto .. [==["),
                (2, 2, "utility_outlet_port"),
                (3, 2, "research_server_rack"),
                (3, 3, "player_spawn"),
            ],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
]==] .. pipe_block .. [==[
            ],
        ),
    ],
]==] .. roof .. [==[    ]==] .. blends .. [==[
)]==]
end

local function doc_prefix(player: number): string
    local doc = assert(t.ui_document(player), "rack UI is open")
    return "doc/" .. tostring(doc.document) .. "/" .. tostring(doc.generation)
end

local function rack_data(player: number): any
    local ui_state = t.ui(player) :: any
    assert(ui_state ~= nil and ui_state.data ~= nil, "rack UI data present")
    return ui_state.data
end

local function open_rack(player: number): (number, string)
    local rack = assert(t.structure_at(3, 2), "rack stands at (3,2)")
    local target = assert(t.target_at(player, 3, 2, "research_server_rack"), "rack visible")
    t.click(player, 3, 2, target)
    t.run_ticks(2)
    return rack.entity, doc_prefix(player)
end

local function insert_server(player: number, prefix: string, bay: number): ()
    t.give(player, "research_server")
    t.run_ticks(1)
    t.ui_press(player, prefix .. "/bay/" .. tostring(bay) .. "/insert")
    t.run_seconds(0.6)
end

local function select_bay(player: number, prefix: string, bay: number): ()
    t.ui_press(player, prefix .. "/bay/" .. tostring(bay) .. "/slot")
    t.run_ticks(1)
end

-- ---------------------------------------------------------------
-- 1. Pure unit assertions: thermal cap, vacuum cooling, LED table
-- ---------------------------------------------------------------
assert(server_state.thermal_cap_pct(-50) == 150, "subzero has no upper throttle")
assert(server_state.thermal_cap_pct(89.9) == 150, "below 90 C allows overclock")
assert(math.abs(server_state.thermal_cap_pct(90) - 100) < 1e-6, "90 C starts throttle at 100%")
assert(math.abs(server_state.thermal_cap_pct(105) - 75) < 1e-6, "105 C throttles to 75%")
assert(math.abs(server_state.thermal_cap_pct(120) - 50) < 1e-6, "120 C caps at 50%")

assert(
    server_state.sink_transfer_j(
        360,
        { moles = 0, heat_capacity_j_per_k = 1e-6, temp_k = 4 } :: any,
        120,
        1
    ) == 0,
    "4 K vacuum provides zero cooling"
)
assert(
    server_state.sink_transfer_j(
        260,
        { moles = 100, heat_capacity_j_per_k = 2000, temp_k = 293 } :: any,
        60,
        1
    ) == 0,
    "no heat flows into warmer air"
)
local cold_pipe = server_state.choose_sink(
    340,
    nil,
    { moles = 100, heat_capacity_j_per_k = 2000, temp_k = 300 } :: any,
    nil,
    { moles = 100, heat_capacity_j_per_k = 2000, temp_k = 280 } :: any,
    1
)
assert(cold_pipe.kind == "none", "nil owners yield no sink")
local dummy_room = 1 :: any
local dummy_pipe = 2 :: any
local pick_pipe = server_state.choose_sink(
    340,
    dummy_room,
    { moles = 100, heat_capacity_j_per_k = 2000, temp_k = 300 } :: any,
    dummy_pipe,
    { moles = 100, heat_capacity_j_per_k = 2000, temp_k = 280 } :: any,
    1
)
assert(pick_pipe.kind == "pipe", "cooler pipe wins over warmer room")
local pick_room = server_state.choose_sink(
    340,
    dummy_room,
    { moles = 100, heat_capacity_j_per_k = 2000, temp_k = 280 } :: any,
    dummy_pipe,
    { moles = 100, heat_capacity_j_per_k = 2000, temp_k = 320 } :: any,
    1
)
assert(pick_room.kind == "room", "cooler room wins over hotter pipe")

-- LED states across every condition.
local nom = { dept = "science", clock = 100, on = true, temp_k = 293.15, tripped = false }
local off_srv = { dept = "science", clock = 100, on = false, temp_k = 293.15, tripped = false }
local under_srv = { dept = "science", clock = 50, on = true, temp_k = 293.15, tripped = false }
local over_srv = { dept = "science", clock = 150, on = true, temp_k = 293.15, tripped = false }
local cold_srv = { dept = "science", clock = 100, on = true, temp_k = 4.0, tripped = false }
local hot_warn = { dept = "science", clock = 100, on = true, temp_k = 273.15 + 112.0, tripped = false }
local hot_throt = { dept = "science", clock = 100, on = true, temp_k = 273.15 + 100.0, tripped = false }
local trip_srv = { dept = "science", clock = 100, on = false, temp_k = 273.15 + 90.0, tripped = true }

local ev_off = server_state.evaluate(off_srv, 1.0, true)
assert(ev_off.led == nil and ev_off.requested_w == 0, "off server is blank and draws 0 W")
assert(server_state.evaluate(nom, 1.0, false).led == nil, "unpowered rack is blank")
local ev_cold = server_state.evaluate(cold_srv, 1.0, true)
assert(ev_cold.led ~= nil and ev_cold.led.hex == palette.signals.green and not ev_cold.led.blink, "4 K server stays green and nominal")
local ev_under = server_state.evaluate(under_srv, 1.0, true)
assert(ev_under.requested_w == 1000 and ev_under.led ~= nil and ev_under.led.hex == palette.signals.yellow and not ev_under.led.blink, "50% underclock draws 1000 W and solid yellow")
local ev_nom = server_state.evaluate(nom, 1.0, true)
assert(ev_nom.requested_w == 2000 and ev_nom.led ~= nil and ev_nom.led.hex == palette.signals.green and not ev_nom.led.blink, "100% nominal draws 2000 W and solid green")
local ev_over = server_state.evaluate(over_srv, 1.0, true)
assert(ev_over.requested_w == 3000 and ev_over.led ~= nil and ev_over.led.hex == palette.signals.cyan and not ev_over.led.blink, "150% overclock draws 3000 W and solid cyan")
local ev_p_throt = server_state.evaluate(nom, 0.5, true)
assert(ev_p_throt.led ~= nil and ev_p_throt.led.hex == palette.signals.yellow and ev_p_throt.led.blink, "power throttle blinks yellow")
local ev_h_throt = server_state.evaluate(hot_throt, 1.0, true)
assert(ev_h_throt.led ~= nil and ev_h_throt.led.hex == palette.signals.yellow and ev_h_throt.led.blink, "heat throttle blinks yellow")
local ev_warn = server_state.evaluate(hot_warn, 1.0, true)
assert(ev_warn.led ~= nil and ev_warn.led.hex == palette.signals.red and not ev_warn.led.blink, "110-119 C shows solid red")
local ev_trip = server_state.evaluate(trip_srv, 1.0, true)
assert(ev_trip.requested_w == 0 and ev_trip.led ~= nil and ev_trip.led.hex == palette.signals.red and ev_trip.led.blink, "tripped server draws 0 W and blinks red")

-- ---------------------------------------------------------------
-- 2. Gaps, department repaint, ui_drop move/swap, arrows, eject/reinsert
-- ---------------------------------------------------------------
t.world(make_map(false, true, false, false), 0)
local p = t.join()
t.run_seconds(3)

local rack_id, prefix = open_rack(p)
local t_before = t.room_temperature(3, 2) or 293.15
-- Subfloor pipes under `floor_tiles` are concealed from `t.conduit_joined`;
-- section 4 asserts N/S non-join and E/W join on exposed `station_base`.

-- Insert servers into bays 3, 6, 9 preserving empty gaps.
insert_server(p, prefix, 3)
insert_server(p, prefix, 6)
insert_server(p, prefix, 9)
local data = rack_data(p)
assert(data.bays[3].occupied and data.bays[6].occupied and data.bays[9].occupied, "bays 3, 6, 9 occupied")
assert(not data.bays[1].occupied and not data.bays[5].occupied and not data.bays[10].occupied, "empty gaps preserved")

-- Paint bay 3 medical, bay 6 science, bay 9 engineering and verify exact hexes.
select_bay(p, prefix, 3)
t.ui_press(p, prefix .. "/bay/3/dept/medical")
t.run_seconds(0.6)
t.ui_press(p, prefix .. "/bay/3/clock/min")
t.run_seconds(0.6)
select_bay(p, prefix, 6)
t.ui_press(p, prefix .. "/bay/6/dept/science")
t.run_seconds(0.6)
select_bay(p, prefix, 9)
t.ui_press(p, prefix .. "/bay/9/dept/engineering")
t.run_seconds(0.6)
t.ui_press(p, prefix .. "/bay/9/clock/max")
t.run_seconds(0.6)

data = rack_data(p)
assert(data.bays[3].dept_hex == palette.department_hex("medical"), "medical hex matches palette")
assert(data.bays[6].dept_hex == palette.department_hex("science"), "science hex matches palette")
assert(data.bays[9].dept_hex == palette.department_hex("engineering"), "engineering hex matches palette")
assert(data.bays[3].requested_w == 1000, "50% server requests 1000 W")
assert(data.bays[6].requested_w == 2000, "100% server requests 2000 W")
assert(data.bays[9].requested_w == 3000, "150% server requests 3000 W")

-- Verify room air warms (exhaust radiation works).
t.run_seconds(4)
local t_after = t.room_temperature(3, 2) or 293.15
assert(t_after > t_before, "running servers radiate exhaust heat into room air")

-- ui_drop: move bay 3 (medical, 50%) into empty bay 2.
t.ui_drop(p, prefix .. "/bay/3/slot", prefix .. "/bay/2/slot")
t.run_seconds(0.6)
data = rack_data(p)
assert(data.bays[2].occupied and not data.bays[3].occupied, "ui_drop moved bay 3 into empty bay 2")
assert(data.bays[2].dept == "medical" and data.bays[2].clock == 50, "state followed blade on move")

-- ui_drop: swap bay 2 (medical) and bay 6 (science).
t.ui_drop(p, prefix .. "/bay/2/slot", prefix .. "/bay/6/slot")
t.run_seconds(0.6)
data = rack_data(p)
assert(data.bays[2].dept == "science" and data.bays[6].dept == "medical", "ui_drop swapped occupied bays")

-- Keyboard arrow fallback: move bay 2 up to bay 1.
t.ui_press(p, prefix .. "/bay/2/up")
t.run_seconds(0.6)
data = rack_data(p)
assert(data.bays[1].dept == "science" and not data.bays[2].occupied, "arrow fallback moved bay 2 to bay 1")

-- Eject bay 1 and reinsert into bay 10, preserving dept and clock.
select_bay(p, prefix, 1)
t.ui_press(p, prefix .. "/bay/1/eject")
t.run_seconds(0.6)
data = rack_data(p)
assert(not data.bays[1].occupied, "bay 1 ejected")
t.ui_press(p, prefix .. "/bay/10/insert")
t.run_seconds(0.6)
data = rack_data(p)
assert(data.bays[10].occupied and data.bays[10].dept == "science", "reinsert preserved department")

-- Toggle off bay 10 -> blank LED.
select_bay(p, prefix, 10)
t.ui_press(p, prefix .. "/bay/10/toggle")
t.run_seconds(0.6)
data = rack_data(p)
assert(not data.bays[10].on and data.bays[10].led_hex == nil, "switched-off server shows blank LED")

-- Rack overlays include face and handles for occupied bays.
local active_layers = t.layers(p, rack_id)
assert(table.find(active_layers, "server_rack_face_06") ~= nil, "occupied bay 6 wears face layer")
assert(table.find(active_layers, "server_rack_handles_06") ~= nil, "occupied bay 6 wears handles layer")

-- ---------------------------------------------------------------
-- 3. Elastic power throttling (8000 W solar vs 16000 W demand -> 50%)
-- ---------------------------------------------------------------
t.world(make_map(false, false, false, true), 0)
local p2 = t.join()
t.run_seconds(3)
local _r2, pre2 = open_rack(p2)
for bay = 1, 8 do
    insert_server(p2, pre2, bay)
end
t.run_seconds(6)
local d2 = rack_data(p2)
assert(d2.powered, "bus stays energized under elastic overload")
assert(math.abs(d2.demand_w - 16000) < 1, "8 nominal servers request 16000 W")
assert(math.abs(d2.satisfaction - 0.5) < 0.02, "8000 W solar delivers ~50% soft share: " .. tostring(d2.satisfaction))
assert(d2.bays[1].power_throttled == true, "bay 1 reports power throttling")
assert(d2.bays[1].led_hex == palette.signals.yellow and d2.bays[1].led_blink == true, "power-throttled bay blinks yellow")
assert(table.find(t.layers(p2, _r2), "server_rack_led_01_blink") ~= nil, "power-throttled bay uses blink LED layer")

-- ---------------------------------------------------------------
-- 4. Vacuum overheat -> throttle -> red warn -> trip -> manual reset
--    and E/W-only piping (N/S ignored; pipe cools in vacuum)
-- ---------------------------------------------------------------
t.world(make_map(false, true, true, false), 0)
local p3 = t.join()
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(3)
assert(bit32.band(assert(t.conduit_joined(3, 1, "pipe", "l3")), 2) == 0, "north pipe does not join rack")
assert(bit32.band(assert(t.conduit_joined(3, 3, "pipe", "l3")), 1) == 0, "south pipe does not join rack")
local _r3, pre3 = open_rack(p3)
insert_server(p3, pre3, 1)
select_bay(p3, pre3, 1)
t.ui_press(p3, pre3 .. "/bay/1/clock/max")
t.run_seconds(0.6)

local saw_throttle = false
local saw_red_warn = false
local saw_trip = false
for _ = 1, 220 do
    t.run_seconds(1)
    local bay = rack_data(p3).bays[1]
    if bay.heat_throttled and bay.led_hex == palette.signals.yellow and bay.led_blink then
        saw_throttle = true
    end
    if bay.temp_c >= 110 and not bay.tripped and bay.led_hex == palette.signals.red and not bay.led_blink then
        saw_red_warn = true
    end
    if bay.tripped then
        saw_trip = true
        assert(bay.requested_w == 0, "tripped server draws 0 W")
        assert(bay.led_hex == palette.signals.red and bay.led_blink == true, "tripped server blinks red")
        assert(table.find(t.layers(p3, _r3), "server_rack_led_01_blink") ~= nil, "tripped bay uses blink LED layer")
        break
    end
end
assert(saw_throttle, "vacuum overheat auto-throttled with blinking yellow LED")
assert(saw_red_warn, "110-119 C showed solid red LED before tripping")
assert(saw_trip, "server tripped safety at >= 120 C in vacuum")

-- Stays tripped until manually restarted; manual reset clears trip.
t.run_seconds(3)
assert(rack_data(p3).bays[1].tripped, "server remains tripped until manual reset")
t.ui_press(p3, pre3 .. "/bay/1/reset")
t.run_ticks(2)
assert(not rack_data(p3).bays[1].tripped and rack_data(p3).bays[1].on, "manual reset restarts server")

-- E/W pipe cools in vacuum when N/S alone could not.
t.world(make_map(true, false, true, false, 273.15), 0)
local p4 = t.join()
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(3)
assert(bit32.band(assert(t.conduit_joined(2, 2, "pipe", "l3")), 4) ~= 0, "west pipe joins rack")
assert(bit32.band(assert(t.conduit_joined(4, 2, "pipe", "l3")), 8) ~= 0, "east pipe joins rack")
local _r4, pre4 = open_rack(p4)
insert_server(p4, pre4, 1)
t.run_seconds(6)
local d4 = rack_data(p4)
assert(d4.heat_sink == "pipe", "E/W piped rack in vacuum reports pipe heat sink")
assert(d4.bays[1].temp_c < 25, "E/W pipe keeps server cooled in vacuum")

-- Hot pipe (360 K) + cooler room (293.15 K): exhaust prefers room air.
t.world(make_map(true, false, false, false, 360.0), 0)
local p4b = t.join()
t.run_seconds(3)
local room_t0 = t.room_temperature(3, 2) or 293.15
local _r4b, pre4b = open_rack(p4b)
insert_server(p4b, pre4b, 1)
t.run_seconds(6)
local d4b = rack_data(p4b)
local room_t1 = t.room_temperature(3, 2) or 293.15
assert(d4b.heat_sink == "room", "cooler room wins over hotter pipe")
assert(room_t1 > room_t0, "exhaust warms cooler room instead of hotter pipe")

-- ---------------------------------------------------------------
-- 5. Physical access refusal for out-of-reach actor
-- ---------------------------------------------------------------
t.world(make_map(false, false, false, false), 0)
local p5 = t.join()
t.run_seconds(3)
local _r5, pre5 = open_rack(p5)
insert_server(p5, pre5, 1)
select_bay(p5, pre5, 1)
-- Step east twice (3,3 -> 4,3 -> 5,3) so the actor is out of physical reach of (3,2).
t.move(p5, "east")
t.run_seconds(0.6)
t.move(p5, "east")
t.run_seconds(0.6)
local px = t.pos(p5)
assert(px == 5, "actor stepped out of reach: x=" .. tostring(px))
assert(t.ui_document(p5) == nil, "rack UI closes when actor leaves physical reach")
-- Clicking from out of reach while holding a server cannot socket it.
t.give(p5, "research_server")
t.run_ticks(1)
t.click(p5, 3, 2, assert(t.target_at(p5, 3, 2, "research_server_rack")))
t.run_ticks(2)
assert(t.ui_document(p5) == nil, "out-of-reach click does not open rack UI")
t.move(p5, "west")
t.run_seconds(0.6)
t.move(p5, "west")
t.run_seconds(0.6)
t.drop(p5)
t.run_ticks(2)
open_rack(p5)
local d5 = rack_data(p5)
assert(d5.bays[1].dept == "generic" and not d5.bays[2].occupied, "out-of-reach actor could neither repaint nor socket")
