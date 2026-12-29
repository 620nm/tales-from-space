-- Research Server Rack point generation, specialization boost, fractional
-- carry, batched core deposits, AI share / last_changer handling, thermal
-- throttling / trip pause, and elastic power satisfaction across 1/4/8/10
-- nominal blades against an 8000 W area supply.
local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")

local PTS_GENERAL = "lunatic/tfs:research.pts.general"
local PTS_ENGINEERING = "lunatic/tfs:research.pts.engineering"
local PTS_MEDICAL = "lunatic/tfs:research.pts.medical"
local PTS_SECURITY = "lunatic/tfs:research.pts.security"
local PTS_SUPPLY = "lunatic/tfs:research.pts.supply"
local PTS_SCIENCE = "lunatic/tfs:research.pts.science"

type LabMapOpts = {
    rack_powered: boolean,
    solar_power: boolean,
    vacuum: boolean,
    ew_pipes: boolean,
}

type PointStepResult = {
    station_whole: number,
    ai_whole: number,
    station_fraction: number,
    ai_fraction: number,
}

local function make_lab_map(opts: LabMapOpts): string
    local env = if opts.vacuum
        then "(kind: Exact(space), gravity_m_s2: Exact(0.0))"
        else "(kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15))"
    local floor = if opts.vacuum
        then "'.': (composition: (components: [(component: \"station_base\")])),"
        else "'.': (composition: (components: [(component: \"station_base\"), (component: \"floor_tiles\")])),"

    local structures: { string } = {}
    if opts.rack_powered then
        local gen = if opts.solar_power then "solar" else "generator"
        structures[#structures + 1] = '                (1, 2, "' .. gen .. '"),'
        structures[#structures + 1] = '                (2, 2, "utility_outlet_port"),'
    end
    structures[#structures + 1] = '                (3, 2, "research_server_rack"),'
    structures[#structures + 1] = '                (3, 3, "player_spawn"),'
    structures[#structures + 1] = '                (7, 1, "generator"),'
    structures[#structures + 1] = '                (7, 2, "utility_outlet_port"),'
    structures[#structures + 1] = '                (8, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),'

    local conduits: { string } = {}
    if opts.rack_powered then
        conduits[#conduits + 1] = '                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),'
        conduits[#conduits + 1] = '                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),'
        conduits[#conduits + 1] = '                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),'
    end
    conduits[#conduits + 1] = '                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),'
    conduits[#conduits + 1] = '                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),'
    conduits[#conduits + 1] = '                (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),'
    conduits[#conduits + 1] = '                (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),'
    conduits[#conduits + 1] = '                (x: 9, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),'
    if opts.ew_pipes then
        conduits[#conduits + 1] = '                (x: 2, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("pipe_gas")),'
        conduits[#conduits + 1] = '                (x: 4, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("pipe_gas")),'
    end

    local painted = ""
    if opts.vacuum then
        local vac_rows: { string } = {}
        for y = 1, 3 do
            for x = 1, 5 do
                vac_rows[#vac_rows + 1] = "(" .. tostring(x) .. ", " .. tostring(y) .. ', "airless")'
            end
            for x = 7, 9 do
                vac_rows[#vac_rows + 1] = "(" .. tostring(x) .. ", " .. tostring(y) .. ', "airless")'
            end
        end
        painted = "painted: [" .. table.concat(vac_rows, ", ") .. "],\n            "
    else
        painted = 'painted: [(3, 2, "room")],\n            '
    end

    local blend_rows: { string } = {}
    if opts.vacuum then
        blend_rows[#blend_rows + 1] = '"airless": (rows: [], temperature_k: 4.0, amount: per_m3)'
    else
        blend_rows[#blend_rows + 1] = '"room": (rows: [("o2", 26.19), ("n2", 98.53)], temperature_k: 293.15, amount: total)'
    end
    if opts.ew_pipes then
        blend_rows[#blend_rows + 1] = '"pipe_gas": (rows: [("n2", 500.0)], temperature_k: 273.15, amount: per_m3)'
    end
    local blends = "blends: { " .. table.concat(blend_rows, ", ") .. " },\n"
    local roof = if opts.vacuum
        then ""
        else "    roof: [\n"
            .. '        "...........",\n'
            .. '        "...........",\n'
            .. '        "...........",\n'
            .. '        "...........",\n'
            .. '        "...........",\n'
            .. "    ],\n"

    return [==[(
    name: "research server points bench",
    environment: ]==] .. env .. [==[,
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        ]==] .. floor .. [==[
    },
    levels: [
        (
            rows: [
                "###########",
                "#.....#...#",
                "#.....#...#",
                "#.....#...#",
                "###########",
            ],
            ]==] .. painted .. [==[structures: [
]==] .. table.concat(structures, "\n") .. [==[
            ],
            machines: [
                (9, 2, "research_core"),
            ],
            conduits: [
]==] .. table.concat(conduits, "\n") .. [==[
            ],
            links: [(8, 1, 9, 2), (8, 1, 3, 2)],
        ),
    ],
]==] .. roof .. [==[    ]==] .. blends .. [==[
)]==]
end

local function doc_prefix(player: number): string
    local doc = assert(t.ui_document(player), "rack UI is open")
    return "doc/" .. tostring(doc.document) .. "/" .. tostring(doc.generation)
end

local function rack_data(player: number, label: string): ui_controls.Record
    local ui_raw = t.ui(player)
    if ui_raw == nil then
        local doc = t.ui_document(player)
        local errs = t.script_errors()
        error(
            "rack UI open failed ["
                .. label
                .. "]: doc="
                .. tostring(doc ~= nil)
                .. " errors="
                .. tostring(#errs)
                .. " first="
                .. tostring(errs[1])
        )
    end
    local ui_state = ui_controls.record(ui_raw)
    return ui_controls.record(assert(ui_state.data, "rack UI data present [" .. label .. "]"))
end

local function bay_at(data: ui_controls.Record, bay: number): ui_controls.Record
    local bays = ui_controls.rows(data.bays)
    return assert(bays[bay], "bay " .. tostring(bay) .. " present")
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

local function currency_total(currency_id: string, after_index: number?): number
    local rows = t.ledger_rows("unlock_deposited")
    local start_idx = if after_index ~= nil then after_index + 1 else 1
    local sum = 0
    for idx = start_idx, #rows do
        local row = ui_controls.record(rows[idx])
        if row.currency == currency_id then
            sum += ui_controls.number(row.total_amount)
        end
    end
    return sum
end

-- ---------------------------------------------------------------
-- 1. Pure server_state checks: department mapping, specialization
--    multiplier, AI share split, fractional carry, changer bounds
-- ---------------------------------------------------------------
local server_state = ui_controls.record(t.content_module("research/server_state"))
local palette_mod = ui_controls.record(t.content_module("colors/palette"))
local palette_resolve_dept = palette_mod.resolve_department :: (string) -> string
local palette_dept_hex = palette_mod.department_hex :: (string) -> string
local research_department = server_state.research_department :: (string) -> string
local currency_id_for_dept = server_state.currency_id_for_dept :: (string) -> string
local is_specialized = server_state.is_specialized :: (string) -> boolean
local dept_multiplier = server_state.dept_multiplier :: (string) -> number
local points_per_second = server_state.points_per_second :: (string, number) -> number
local base_points_per_second = server_state.base_points_per_second :: (number) -> number
local clamp_clock = server_state.clamp_clock :: (number) -> number
local step_elapsed_seconds = server_state.step_elapsed_seconds :: (number, number, number, number) -> number
local sanitize_changer = server_state.sanitize_changer :: (string?) -> string
local accumulate_points = server_state.accumulate_points :: (
    number,
    number,
    number,
    number,
    boolean,
    boolean,
    number?
) -> PointStepResult

assert(research_department("generic") == "general", "generic maps to general")
assert(research_department("general") == "general", "general alias maps to general")
assert(research_department("cargo") == "supply", "cargo maps to supply")
assert(research_department("supply") == "supply", "supply alias maps to supply")
assert(research_department("engineering") == "engineering", "engineering stays engineering")
assert(research_department("medical") == "medical", "medical stays medical")
assert(research_department("security") == "security", "security stays security")
assert(research_department("science") == "science", "science stays science")
assert(research_department("service") == "general", "service falls back to general")
assert(research_department("ai") == "general", "ai falls back to general")
assert(palette_resolve_dept("general") == "generic", "palette resolves general -> generic")
assert(palette_resolve_dept("supply") == "cargo", "palette resolves supply -> cargo")
assert(palette_dept_hex("supply") == palette_dept_hex("cargo"), "palette hex reconciles supply -> cargo")
assert(palette_dept_hex("general") == palette_dept_hex("generic"), "palette hex reconciles general -> generic")

assert(currency_id_for_dept("generic") == PTS_GENERAL, "generic currency id matches general")
assert(currency_id_for_dept("cargo") == PTS_SUPPLY, "cargo currency id matches supply")
assert(currency_id_for_dept("engineering") == PTS_ENGINEERING, "engineering currency id matches")
assert(currency_id_for_dept("medical") == PTS_MEDICAL, "medical currency id matches")
assert(currency_id_for_dept("security") == PTS_SECURITY, "security currency id matches")
assert(currency_id_for_dept("science") == PTS_SCIENCE, "science currency id matches")

assert(not is_specialized("generic") and dept_multiplier("generic") == 1.0, "generic uses 1.0x rate")
assert(not is_specialized("service") and dept_multiplier("service") == 1.0, "service fallback uses 1.0x rate")
assert(is_specialized("engineering") and dept_multiplier("engineering") == 1.5, "specialized uses 1.5x rate")
assert(is_specialized("cargo") and dept_multiplier("cargo") == 1.5, "cargo/supply uses 1.5x rate")

assert(points_per_second("generic", 0) == 0.0, "0% effective earns 0 pts/s")
assert(points_per_second("generic", 100) == 0.25, "nominal generic earns 0.25 pts/s")
assert(points_per_second("science", 100) == 0.375, "nominal specialized earns 0.375 pts/s")
assert(points_per_second("science", 50) == 0.1875, "50% specialized scales linearly")
assert(base_points_per_second(100) == 0.25, "base rate at 100% is 0.25 pts/s")
assert(base_points_per_second(50) == 0.125, "base rate scales linearly")
assert(base_points_per_second(0) == 0.0, "base rate at 0% is 0")

-- NaN / inf clock inputs fall back to nominal default clock cleanly.
assert(clamp_clock(0 / 0) == 100, "clamp_clock guards NaN")
assert(clamp_clock(math.huge) == 100, "clamp_clock guards +inf")
assert(clamp_clock(-math.huge) == 100, "clamp_clock guards -inf")

-- Per-blade step elapsed bounds block cross-rack blade hopping rate multiplication.
assert(step_elapsed_seconds(0, 20, 20, 1.0) == 0.0, "unstamped blade returns 0 dt")
assert(step_elapsed_seconds(20, 20, 20, 1.0) == 0.0, "same-tick step returns 0 dt")
assert(step_elapsed_seconds(25, 20, 20, 1.0) == 0.0, "backward tick returns 0 dt")
assert(step_elapsed_seconds(0 / 0, 20, 20, 1.0) == 0.0, "NaN tick returns 0 dt")
assert(step_elapsed_seconds(10, 20, 20, 1.0) == 0.5, "partial tick window scales proportionally")
assert(step_elapsed_seconds(10, 50, 20, 1.0) == 1.0, "elapsed dt clamps to max_dt")

-- With ai_earned passed, specialized blades cap AI share to 1.0x base rate.
local ai_cap_100 = accumulate_points(0.0, 0.0, 0.375, 100, true, false, 0.25)
assert(ai_cap_100.station_fraction == 0.0 and ai_cap_100.ai_fraction == 0.25, "100% AI share on specialized blade earns 1.0x base rate")
local ai_cap_50 = accumulate_points(0.0, 0.0, 0.375, 50, true, false, 0.25)
assert(
    math.abs(ai_cap_50.station_fraction - 0.1875) < 1e-9 and math.abs(ai_cap_50.ai_fraction - 0.125) < 1e-9,
    "50% AI share on specialized blade splits 1.5x station and 1.0x AI"
)

-- With no AI on the network, 100% of AI share routes to station.
local no_ai_step = accumulate_points(0.5, 0.0, 0.5, 100, false, true)
assert(no_ai_step.station_whole == 1 and no_ai_step.ai_whole == 0, "no AI routes 100% of ai_share to station")
assert(no_ai_step.station_fraction == 0.0 and no_ai_step.ai_fraction == 0.0, "exact whole clears carry")

-- With an AI on the network at 50% share, 4 rounds of 0.5 pts/round split 1 station + 1 AI.
local s_frac = 0.0
local a_frac = 0.0
local s_total = 0
local a_total = 0
for _ = 1, 4 do
    local st = accumulate_points(s_frac, a_frac, 0.5, 50, true, true)
    s_total += st.station_whole
    a_total += st.ai_whole
    s_frac = st.station_fraction
    a_frac = st.ai_fraction
end
assert(s_total == 1 and a_total == 1, "50% AI share splits 2.0 pts into 1 station and 1 AI")
assert(s_frac == 0.0 and a_frac == 0.0, "exact split leaves zero remainder")

-- Changer label truncation stays within the 64-byte entity_field ceiling.
local long_label = string.rep("A", 96)
assert(#sanitize_changer(long_label) == 64, "last_changer clamps to 64 bytes")
assert(sanitize_changer(nil) == "", "nil changer defaults to empty string")

-- ---------------------------------------------------------------
-- 2. Unpowered rack earns 0 points across multiple rounds
-- ---------------------------------------------------------------
t.world(make_lab_map({ rack_powered = false, solar_power = false, vacuum = false, ew_pipes = false }), 0)
local p_unpow = t.join()
t.run_seconds(2)
-- Socket physically via interaction.use: UI acts on an unpowered corded
-- fixture close the panel (`act_dispatch.rs`).
t.give(p_unpow, "research_server")
t.run_ticks(1)
local unpow_target = assert(t.target_at(p_unpow, 3, 2, "research_server_rack"), "rack visible")
t.click(p_unpow, 3, 2, unpow_target)
t.run_seconds(0.6)
local _rack_unpow, pre_unpow = open_rack(p_unpow)
local _unused_pre_unpow = pre_unpow

local d_unpow = rack_data(p_unpow, "unpow_init")
local b_unpow = bay_at(d_unpow, 1)
assert(d_unpow.powered == false, "isolated rack without generator is unpowered")
assert(ui_controls.number(b_unpow.efficiency_pct) == 0, "unpowered bay reports 0% efficiency")
assert(ui_controls.number(b_unpow.fraction) == 0, "unpowered bay starts at 0 fraction")

t.run_seconds(8)
d_unpow = rack_data(p_unpow, "unpow_after_8s")
b_unpow = bay_at(d_unpow, 1)
assert(#t.ledger_rows("unlock_deposited") == 0, "unpowered rack deposits 0 points across multiple rounds")
assert(ui_controls.number(b_unpow.fraction) == 0, "unpowered rack accrues 0 fractional carry")
assert(#t.script_errors() == 0, "no script errors in unpowered rack spec")

-- ---------------------------------------------------------------
-- 3. Fractional carry persistence, ai_share / last_changer UI,
--    and no-AI station routing
-- ---------------------------------------------------------------
t.world(make_lab_map({ rack_powered = true, solar_power = false, vacuum = false, ew_pipes = false }), 0)
local p_carry = t.join()
t.run_seconds(2)
local _rack_carry, pre_carry = open_rack(p_carry)
local d_carry = rack_data(p_carry, "carry_init")
assert(d_carry.powered == true, "powered rack is energized")
assert(
    type(d_carry.linked_core_mac) == "string" and #(d_carry.linked_core_mac :: string) > 0,
    "linked rack exposes connected research core MAC"
)

insert_server(p_carry, pre_carry, 1)
local saw_partial_carry = false
local pts_when_partial = 0
for _ = 1, 6 do
    t.run_seconds(1)
    local b1 = bay_at(rack_data(p_carry, "carry_poll"), 1)
    local frac = ui_controls.number(b1.fraction)
    if frac > 0.0 and frac < 1.0 then
        saw_partial_carry = true
        pts_when_partial = currency_total(PTS_GENERAL)
        break
    end
end
assert(saw_partial_carry, "blade retains partial fractional carry between whole deposits")

-- Advance 5 s (>2 full deposit rounds): partial carry converts into whole deposit(s).
t.run_seconds(5)
assert(
    currency_total(PTS_GENERAL) >= pts_when_partial + 1,
    "fractional carry converts into whole general point deposit without losing fractions"
)

-- Adjust ai_share via rack UI: updates ai_share and records last_changer.
select_bay(p_carry, pre_carry, 1)
local b1_before_share = bay_at(rack_data(p_carry, "carry_before_share"), 1)
assert(ui_controls.number(b1_before_share.ai_share) == 0, "ai_share defaults to 0%")
assert(ui_controls.text(b1_before_share.last_changer) == "", "last_changer starts empty")

t.ui_press(p_carry, pre_carry .. "/bay/1/share/max")
t.run_seconds(0.6)
local b1_after_max = bay_at(rack_data(p_carry, "carry_after_max"), 1)
assert(ui_controls.number(b1_after_max.ai_share) == 100, "share/max sets ai_share to 100%")
local changer_after = ui_controls.text(b1_after_max.last_changer)
assert(#changer_after > 0 and #changer_after <= 64, "changing ai_share records non-empty last_changer")

t.ui_press(p_carry, pre_carry .. "/bay/1/share/lower")
t.run_seconds(0.6)
assert(
    ui_controls.number(bay_at(rack_data(p_carry, "carry_after_lower"), 1).ai_share) == 95,
    "share/lower steps ai_share down by 5%"
)

-- Set back to 100% AI share and prove station still receives 100% when no AI is on network.
t.ui_press(p_carry, pre_carry .. "/bay/1/share/max")
t.run_seconds(0.6)
local pts_before_no_ai = currency_total(PTS_GENERAL)
t.run_seconds(6)
assert(
    currency_total(PTS_GENERAL) >= pts_before_no_ai + 1,
    "with no AI on the network, 100% ai_share still deposits into station general points"
)
assert(#t.script_errors() == 0, "no script errors in fractional carry & ai_share spec")

-- ---------------------------------------------------------------
-- 4. Specialized > general rate, cargo -> supply mapping, and
--    single batched deposit per currency per round
-- ---------------------------------------------------------------
t.world(make_lab_map({ rack_powered = true, solar_power = false, vacuum = false, ew_pipes = true }), 0)
local p_spec = t.join()
t.run_seconds(2)
local _rack_spec, pre_spec = open_rack(p_spec)

-- Bay 1: generic (general), Bay 2: science (specialized),
-- Bays 3-5: three engineering blades sharing one department,
-- Bay 6: cargo (mapped to supply).
for bay = 1, 6 do
    insert_server(p_spec, pre_spec, bay)
end
select_bay(p_spec, pre_spec, 2)
t.ui_press(p_spec, pre_spec .. "/bay/2/dept/science")
t.run_seconds(0.6)
for bay = 3, 5 do
    select_bay(p_spec, pre_spec, bay)
    t.ui_press(p_spec, pre_spec .. "/bay/" .. tostring(bay) .. "/dept/engineering")
    t.run_seconds(0.6)
end
select_bay(p_spec, pre_spec, 6)
t.ui_press(p_spec, pre_spec .. "/bay/6/dept/cargo")
t.run_seconds(0.6)

local window_start = #t.ledger_rows("unlock_deposited")
t.run_seconds(8)

local all_rows = t.ledger_rows("unlock_deposited")
local general_pts = 0
local science_pts = 0
local eng_pts = 0
local supply_pts = 0
local eng_rows = 0
local max_eng_batch = 0
local seen_currency_tick: { [string]: boolean } = {}

for idx = window_start + 1, #all_rows do
    local row = ui_controls.record(all_rows[idx])
    local currency = ui_controls.text(row.currency)
    local amount = ui_controls.number(row.total_amount)
    local tick = ui_controls.number(row.tick)
    local key = currency .. ":" .. tostring(tick)
    assert(not seen_currency_tick[key], "at most one batched deposit per currency per tick: " .. key)
    seen_currency_tick[key] = true
    if currency == PTS_GENERAL then
        general_pts += amount
    elseif currency == PTS_SCIENCE then
        science_pts += amount
    elseif currency == PTS_ENGINEERING then
        eng_pts += amount
        eng_rows += 1
        if amount > max_eng_batch then
            max_eng_batch = amount
        end
    elseif currency == PTS_SUPPLY then
        supply_pts += amount
    end
end

assert(general_pts >= 1, "generic blade deposited general points: " .. tostring(general_pts))
assert(
    science_pts > general_pts,
    "specialized science blade (" .. tostring(science_pts) .. ") outpaces generic (" .. tostring(general_pts) .. ")"
)
assert(supply_pts >= 2, "cargo blade deposited specialized supply points: " .. tostring(supply_pts))
assert(eng_pts >= 7, "three engineering blades earned batched points: " .. tostring(eng_pts))
assert(eng_rows <= 5, "engineering deposited at most once per 2 s round: rows=" .. tostring(eng_rows))
assert(
    max_eng_batch >= 2,
    "multiple engineering blades batched into one deposit row (max batch=" .. tostring(max_eng_batch) .. ")"
)
assert(#t.script_errors() == 0, "no script errors in specialization & batching spec")

-- ---------------------------------------------------------------
-- 5. Vacuum overheat -> thermal throttle drops output -> trips at
--    120 C and earns 0; E/W pipe cooling restores full output
-- ---------------------------------------------------------------
t.world(make_lab_map({ rack_powered = true, solar_power = false, vacuum = true, ew_pipes = false }), 0)
local p_vac = t.join()
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)
local _rack_vac, pre_vac = open_rack(p_vac)
insert_server(p_vac, pre_vac, 1)
select_bay(p_vac, pre_vac, 1)
t.ui_press(p_vac, pre_vac .. "/bay/1/dept/science")
t.run_seconds(0.6)
t.ui_press(p_vac, pre_vac .. "/bay/1/clock/max")
t.run_seconds(2.0)

local d_vac_init = rack_data(p_vac, "vac_init")
local b_vac_init = bay_at(d_vac_init, 1)
local initial_eff = ui_controls.number(b_vac_init.efficiency_pct)
assert(
    initial_eff >= 149.0,
    "overclocked cool blade starts near 150% efficiency; got eff="
        .. tostring(initial_eff)
        .. " temp_c="
        .. tostring(b_vac_init.temp_c)
        .. " sat="
        .. tostring(d_vac_init.satisfaction)
        .. " del="
        .. tostring(d_vac_init.delivered_w)
        .. " dem="
        .. tostring(d_vac_init.demand_w)
        .. " p_throt="
        .. tostring(b_vac_init.power_throttled)
        .. " h_throt="
        .. tostring(b_vac_init.heat_throttled)
)

local saw_throttled = false
local min_throttled_eff = initial_eff
local saw_tripped = false
for _ = 1, 220 do
    t.run_seconds(1)
    local b1 = bay_at(rack_data(p_vac, "vac_loop"), 1)
    local eff = ui_controls.number(b1.efficiency_pct)
    if b1.heat_throttled == true and b1.tripped ~= true then
        saw_throttled = true
        if eff < min_throttled_eff then
            min_throttled_eff = eff
        end
    end
    if b1.tripped == true then
        saw_tripped = true
        assert(eff == 0, "tripped blade reports 0% efficiency")
        break
    end
end
assert(saw_throttled and min_throttled_eff < initial_eff, "vacuum overheat throttled blade output before trip")
assert(saw_tripped, "uncooled vacuum blade tripped at >= 120 C")

local pts_at_trip = currency_total(PTS_SCIENCE)
local frac_at_trip = ui_controls.number(bay_at(rack_data(p_vac, "vac_trip"), 1).fraction)
assert(pts_at_trip > 0, "blade earned science points prior to thermal trip")

t.run_seconds(6)
assert(currency_total(PTS_SCIENCE) == pts_at_trip, "tripped blade earns 0 points across 6 s")
assert(
    ui_controls.number(bay_at(rack_data(p_vac, "vac_after_6s"), 1).fraction) == frac_at_trip,
    "tripped blade accrues 0 fractional carry"
)
-- Manual reset clears trip state.
t.ui_press(p_vac, pre_vac .. "/bay/1/reset")
t.run_ticks(2)
assert(bay_at(rack_data(p_vac, "vac_reset"), 1).tripped == false, "manual reset clears safety trip")
assert(#t.script_errors() == 0, "no script errors in vacuum overheat spec")

-- E/W piped cooling in vacuum maintains full output and steady deposits.
t.world(make_lab_map({ rack_powered = true, solar_power = false, vacuum = true, ew_pipes = true }), 0)
local p_pipe = t.join()
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)
local _rack_pipe, pre_pipe = open_rack(p_pipe)
insert_server(p_pipe, pre_pipe, 1)
select_bay(p_pipe, pre_pipe, 1)
t.ui_press(p_pipe, pre_pipe .. "/bay/1/dept/science")
t.run_seconds(0.6)
t.ui_press(p_pipe, pre_pipe .. "/bay/1/clock/max")
t.run_seconds(4)

local d_pipe = rack_data(p_pipe, "pipe_init")
local b_pipe = bay_at(d_pipe, 1)
assert(d_pipe.heat_sink == "pipe", "piped rack in vacuum uses pipe heat sink")
assert(ui_controls.number(b_pipe.temp_c) < 40.0, "cold E/W pipe keeps overclocked blade cool")
assert(ui_controls.number(b_pipe.efficiency_pct) >= 149.0, "cooled blade sustains full 150% efficiency")
local pts_pipe_before = currency_total(PTS_SCIENCE)
t.run_seconds(6)
assert(
    currency_total(PTS_SCIENCE) >= pts_pipe_before + 2,
    "piped cooling sustains steady science deposits in vacuum"
)
assert(#t.script_errors() == 0, "no script errors in piped cooling spec")

-- ---------------------------------------------------------------
-- 6. Elastic draw & power satisfaction measurement:
--    1, 4, 8, and 10 nominal blades on an 8000 W solar area bus
--    (cold E/W pipes isolate pure elastic power throttling):
--      1 blade  -> demand 2000 W, delivered 2000 W, sat 1.00, eff 100%
--      4 blades -> demand 8000 W, delivered 8000 W, sat 1.00, eff 100%
--      8 blades -> demand 16000 W, delivered 8000 W, sat 0.50, eff 50%
--     10 blades -> demand 20000 W, delivered 8000 W, sat 0.40, eff 40%
-- ---------------------------------------------------------------
t.world(make_lab_map({ rack_powered = true, solar_power = true, vacuum = false, ew_pipes = true }), 0)
local p_pow = t.join()
t.run_seconds(2)
local rack_pow_id, pre_pow = open_rack(p_pow)
local supply_w = assert(t.bus_supply(rack_pow_id), "rack bus_supply readable")
assert(math.abs(supply_w - 8000.0) < 1.0, "solar area supply is 8000 W: got " .. tostring(supply_w))

local function check_load_step(
    target_blades: number,
    expected_demand: number,
    expected_delivered: number,
    expected_sat: number,
    expect_throttled: boolean
): ()
    t.run_seconds(4)
    local d = rack_data(p_pow, "pow_" .. tostring(target_blades))
    local b1 = bay_at(d, 1)
    local dem = ui_controls.number(d.demand_w)
    local del = ui_controls.number(d.delivered_w)
    local sat = ui_controls.number(d.satisfaction)
    local eff = ui_controls.number(b1.efficiency_pct)
    local bus = assert(t.bus_supply(rack_pow_id), "bus_supply present at " .. tostring(target_blades) .. " blades")
    local summary = "blades=" .. tostring(target_blades)
        .. " bus_supply=" .. tostring(bus)
        .. " demand_w=" .. tostring(dem)
        .. " delivered_w=" .. tostring(del)
        .. " satisfaction=" .. tostring(sat)
        .. " efficiency_pct=" .. tostring(eff)
    assert(d.powered == true, "bus stays energized: " .. summary)
    assert(math.abs(dem - expected_demand) < 1.0, "demand mismatch: " .. summary)
    assert(math.abs(del - expected_delivered) < 150.0, "delivered mismatch: " .. summary)
    assert(math.abs(sat - expected_sat) < 0.02, "satisfaction mismatch: " .. summary)
    assert(math.abs(eff - expected_sat * 100.0) < 2.0, "efficiency mismatch: " .. summary)
    assert(b1.power_throttled == expect_throttled, "power_throttled mismatch: " .. summary)
    assert(b1.heat_throttled == false, "no heat throttle during power bench: " .. summary)
end

-- 1 nominal blade
insert_server(p_pow, pre_pow, 1)
check_load_step(1, 2000.0, 2000.0, 1.0, false)

-- 4 nominal blades
for bay = 2, 4 do
    insert_server(p_pow, pre_pow, bay)
end
check_load_step(4, 8000.0, 8000.0, 1.0, false)

-- 8 nominal blades
for bay = 5, 8 do
    insert_server(p_pow, pre_pow, bay)
end
check_load_step(8, 16000.0, 8000.0, 0.5, true)

-- 10 nominal blades
for bay = 9, 10 do
    insert_server(p_pow, pre_pow, bay)
end
check_load_step(10, 20000.0, 8000.0, 0.4, true)

-- Even at 10-blade 40% elastic throttle, rack keeps depositing points cleanly
-- (10 * 0.25 pts/s * 0.40 = 1.0 pts/s -> ~10 pts across 10 s).
local pts_throttled_before = currency_total(PTS_GENERAL)
t.run_seconds(10)
assert(
    currency_total(PTS_GENERAL) >= pts_throttled_before + 6,
    "10 power-throttled blades keep depositing general points smoothly"
)
assert(#t.script_errors() == 0, "no script errors in elastic power bench spec")

-- ---------------------------------------------------------------
-- 7. `t.ui_drop` drag-and-drop on `research_server_rack`:
--    - non-insert `dragSource` / `dropTarget` metadata on occupied/empty bays
--    - moving a blade into an empty bay preserves dept, dept_hex (matching
--      palette.luau), ai_share, last_changer, and exact fractional carry
--    - swapping two occupied blades with differing dept/ai_share/fraction
--      preserves both blades without losing or duplicating carry or points
-- ---------------------------------------------------------------
local function ensure_bay_selected(
    player: number,
    prefix: string,
    scope: ui_controls.Scope,
    bay: number
): ()
    if ui_controls.find(player, "/bay/" .. tostring(bay) .. "/detail", scope) == nil then
        select_bay(player, prefix, bay)
    end
end

local function assert_slot_drag_meta(
    player: number,
    scope: ui_controls.Scope,
    bay: number,
    expect_source: boolean,
    expected_hex: string?
): ()
    local slot = ui_controls.node(player, "/bay/" .. tostring(bay) .. "/slot", scope)
    local expected_group = tostring(scope.document) .. ":rack_bays"
    local dt = ui_controls.record(assert(slot.dropTarget, "bay " .. tostring(bay) .. " exposes dropTarget"))
    assert(dt.group == expected_group, "dropTarget group matches rack_bays")
    assert(dt.insert == nil, "rack bay dropTarget is non-insert")
    local dt_bind = ui_controls.record(dt.binding)
    assert(
        dt_bind.document == scope.document and dt_bind.generation == scope.generation,
        "dropTarget binding matches document scope"
    )
    if expect_source then
        local ds = ui_controls.record(assert(slot.dragSource, "occupied bay " .. tostring(bay) .. " exposes dragSource"))
        assert(ds.group == expected_group, "dragSource group matches rack_bays")
        assert(ds.insert == nil, "rack bay dragSource is non-insert")
        local ds_bind = ui_controls.record(ds.binding)
        assert(
            ds_bind.document == scope.document and ds_bind.generation == scope.generation,
            "dragSource binding matches document scope"
        )
        if expected_hex ~= nil then
            local style = ui_controls.record(assert(slot.style, "occupied bay slot carries border style"))
            local border = ui_controls.record(assert(style.borderLeft, "occupied bay slot carries borderLeft"))
            assert(
                string.lower(ui_controls.text(border.color)) == string.lower(expected_hex),
                "occupied bay border color matches palette.luau"
            )
        end
    else
        assert(slot.dragSource == nil, "empty bay " .. tostring(bay) .. " has no dragSource")
    end
end

local function pause_with_partial_carry(
    player: number,
    prefix: string,
    scope: ui_controls.Scope,
    bay: number,
    avoid_frac: number?
): ui_controls.Record
    ensure_bay_selected(player, prefix, scope, bay)
    local cur = bay_at(rack_data(player, "drop_pause_init"), bay)
    if cur.on == true then
        t.ui_press(player, prefix .. "/bay/" .. tostring(bay) .. "/toggle")
        t.run_seconds(0.6)
    end
    for _ = 1, 6 do
        local reading = bay_at(rack_data(player, "drop_pause_poll"), bay)
        local frac = ui_controls.number(reading.fraction)
        local distinct = avoid_frac == nil or math.abs(frac - avoid_frac) > 0.01
        if frac > 0.0 and frac < 1.0 and distinct then
            return reading
        end
        if frac >= 1.0 then
            t.run_seconds(1.0)
        else
            ensure_bay_selected(player, prefix, scope, bay)
            t.ui_press(player, prefix .. "/bay/" .. tostring(bay) .. "/toggle")
            t.run_seconds(1.0)
            ensure_bay_selected(player, prefix, scope, bay)
            t.ui_press(player, prefix .. "/bay/" .. tostring(bay) .. "/toggle")
            t.run_seconds(0.6)
        end
    end
    error("bay " .. tostring(bay) .. " failed to freeze with distinct partial fractional carry")
end

t.world(make_lab_map({ rack_powered = true, solar_power = false, vacuum = false, ew_pipes = true }), 0)
local p_drop = t.join()
t.run_seconds(2)
local _rack_drop, pre_drop = open_rack(p_drop)
local drop_scope = assert(t.ui_document(p_drop), "rack UI scope open for ui_drop spec")

-- Configure Blade A in bay 1: cargo (supply), 100% clock, ai_share = 100%, partial carry.
insert_server(p_drop, pre_drop, 1)
ensure_bay_selected(p_drop, pre_drop, drop_scope, 1)
t.ui_press(p_drop, pre_drop .. "/bay/1/dept/cargo")
t.run_seconds(0.6)
t.ui_press(p_drop, pre_drop .. "/bay/1/share/max")
t.run_seconds(0.6)

local b1_before = pause_with_partial_carry(p_drop, pre_drop, drop_scope, 1, nil)
local cargo_hex = palette_dept_hex("cargo")
assert(cargo_hex == palette_dept_hex("supply"), "cargo and supply share one canonical palette hex")
assert(b1_before.dept == "cargo", "bay 1 painted cargo")
assert(b1_before.dept_hex == cargo_hex, "bay 1 dept_hex matches palette.luau")
assert(ui_controls.number(b1_before.ai_share) == 100, "bay 1 ai_share set to 100%")
local changer_a = ui_controls.text(b1_before.last_changer)
assert(#changer_a > 0, "bay 1 recorded last_changer")
local frac_a = ui_controls.number(b1_before.fraction)
assert(frac_a > 0.0 and frac_a < 1.0, "bay 1 frozen with strictly partial carry: " .. tostring(frac_a))

-- Verify non-insert dragSource/dropTarget metadata before moving bay 1 -> empty bay 4.
assert_slot_drag_meta(p_drop, drop_scope, 1, true, cargo_hex)
assert_slot_drag_meta(p_drop, drop_scope, 4, false, nil)

local supply_before_move = currency_total(PTS_SUPPLY)
t.ui_drop(p_drop, pre_drop .. "/bay/1/slot", pre_drop .. "/bay/4/slot")
t.run_seconds(0.6)

local d_after_move = rack_data(p_drop, "drop_after_move")
assert(bay_at(d_after_move, 1).occupied == false, "ui_drop emptied source bay 1")
local b4_moved = bay_at(d_after_move, 4)
assert(b4_moved.occupied == true, "ui_drop populated target bay 4")
assert(b4_moved.dept == "cargo", "ui_drop move preserved dept")
assert(b4_moved.dept_hex == cargo_hex, "ui_drop move preserved dept_hex matching palette.luau")
assert(ui_controls.number(b4_moved.ai_share) == 100, "ui_drop move preserved ai_share")
assert(ui_controls.text(b4_moved.last_changer) == changer_a, "ui_drop move preserved last_changer")
assert(
    math.abs(ui_controls.number(b4_moved.fraction) - frac_a) < 1e-6,
    "ui_drop move preserved exact fractional carry"
)
assert(b4_moved.on == false, "ui_drop move preserved off state")
assert(currency_total(PTS_SUPPLY) == supply_before_move, "ui_drop move neither loses nor duplicates points")
assert_slot_drag_meta(p_drop, drop_scope, 1, false, nil)
assert_slot_drag_meta(p_drop, drop_scope, 4, true, cargo_hex)

-- Configure Blade B in bay 7: medical, 50% clock, ai_share = 5%, distinct partial carry.
insert_server(p_drop, pre_drop, 7)
ensure_bay_selected(p_drop, pre_drop, drop_scope, 7)
t.ui_press(p_drop, pre_drop .. "/bay/7/dept/medical")
t.run_seconds(0.6)
t.ui_press(p_drop, pre_drop .. "/bay/7/clock/min")
t.run_seconds(0.6)
t.ui_press(p_drop, pre_drop .. "/bay/7/share/raise")
t.run_seconds(0.6)

local b7_before = pause_with_partial_carry(p_drop, pre_drop, drop_scope, 7, frac_a)
local medical_hex = palette_dept_hex("medical")
assert(b7_before.dept == "medical", "bay 7 painted medical")
assert(b7_before.dept_hex == medical_hex, "bay 7 dept_hex matches palette.luau")
local ai_share_b = ui_controls.number(b7_before.ai_share)
assert(ai_share_b == 5, "bay 7 ai_share stepped to 5%")
local changer_b = ui_controls.text(b7_before.last_changer)
assert(#changer_b > 0, "bay 7 recorded last_changer")
local frac_b = ui_controls.number(b7_before.fraction)
assert(frac_b > 0.0 and frac_b < 1.0 and math.abs(frac_b - frac_a) > 0.01, "bay 7 holds distinct partial carry")

assert_slot_drag_meta(p_drop, drop_scope, 4, true, cargo_hex)
assert_slot_drag_meta(p_drop, drop_scope, 7, true, medical_hex)

-- Swap occupied bay 4 (cargo, 100%, frac_a) and bay 7 (medical, 5%, frac_b).
local supply_before_swap = currency_total(PTS_SUPPLY)
local med_before_swap = currency_total(PTS_MEDICAL)
t.ui_drop(p_drop, pre_drop .. "/bay/4/slot", pre_drop .. "/bay/7/slot")
t.run_seconds(0.6)

local d_after_swap = rack_data(p_drop, "drop_after_swap")
local b4_swapped = bay_at(d_after_swap, 4)
local b7_swapped = bay_at(d_after_swap, 7)
assert(b4_swapped.occupied == true and b7_swapped.occupied == true, "both swapped bays stay occupied")
assert(b4_swapped.dept == "medical" and b4_swapped.dept_hex == medical_hex, "bay 4 received medical blade + hex")
assert(ui_controls.number(b4_swapped.clock) == 50, "bay 4 received medical blade clock")
assert(ui_controls.number(b4_swapped.ai_share) == ai_share_b, "bay 4 received medical blade ai_share")
assert(ui_controls.text(b4_swapped.last_changer) == changer_b, "bay 4 received medical blade last_changer")
assert(
    math.abs(ui_controls.number(b4_swapped.fraction) - frac_b) < 1e-6,
    "bay 4 preserved exact medical fractional carry across swap"
)
assert(b7_swapped.dept == "cargo" and b7_swapped.dept_hex == cargo_hex, "bay 7 received cargo blade + hex")
assert(ui_controls.number(b7_swapped.clock) == 100, "bay 7 received cargo blade clock")
assert(ui_controls.number(b7_swapped.ai_share) == 100, "bay 7 received cargo blade ai_share")
assert(ui_controls.text(b7_swapped.last_changer) == changer_a, "bay 7 received cargo blade last_changer")
assert(
    math.abs(ui_controls.number(b7_swapped.fraction) - frac_a) < 1e-6,
    "bay 7 preserved exact cargo fractional carry across swap"
)
assert(currency_total(PTS_SUPPLY) == supply_before_swap, "swap creates zero spurious supply deposits")
assert(currency_total(PTS_MEDICAL) == med_before_swap, "swap creates zero spurious medical deposits")
assert_slot_drag_meta(p_drop, drop_scope, 4, true, medical_hex)
assert_slot_drag_meta(p_drop, drop_scope, 7, true, cargo_hex)

-- Resume both swapped blades and verify preserved carry converts into real
-- whole deposits in each blade's currency without losing or duplicating points.
ensure_bay_selected(p_drop, pre_drop, drop_scope, 7)
t.ui_press(p_drop, pre_drop .. "/bay/7/toggle")
t.run_seconds(0.6)
ensure_bay_selected(p_drop, pre_drop, drop_scope, 4)
t.ui_press(p_drop, pre_drop .. "/bay/4/toggle")
t.run_seconds(7.0)

local supply_gained = currency_total(PTS_SUPPLY) - supply_before_swap
local med_gained = currency_total(PTS_MEDICAL) - med_before_swap
assert(
    supply_gained >= 2 and supply_gained <= 4,
    "resumed swapped cargo blade deposited expected supply points: " .. tostring(supply_gained)
)
assert(
    med_gained >= 1 and med_gained <= 3,
    "resumed swapped medical blade deposited expected medical points: " .. tostring(med_gained)
)
assert(#t.script_errors() == 0, "no script errors in ui_drop rack spec")

-- ---------------------------------------------------------------
-- 8. Anti-exploit regressions: dept-switch fraction reset (MINOR #4)
--    and staggered cross-rack blade hopping cap (MAJOR #4)
-- ---------------------------------------------------------------
local b7_launder = pause_with_partial_carry(p_drop, pre_drop, drop_scope, 7, nil)
assert(b7_launder.dept == "cargo" and ui_controls.number(b7_launder.fraction) > 0.0, "cargo blade holds partial carry")
local gen_before_switch = currency_total(PTS_GENERAL)
ensure_bay_selected(p_drop, pre_drop, drop_scope, 7)
t.ui_press(p_drop, pre_drop .. "/bay/7/dept/generic")
t.run_seconds(0.6)
assert(ui_controls.number(bay_at(rack_data(p_drop, "dept_switch_reset"), 7).fraction) == 0.0, "dept switch resets fractional carry")
assert(currency_total(PTS_GENERAL) == gen_before_switch, "dept switch deposits zero laundered general points")

local HOP_MAP = [==[(
    name: "cross-rack blade hop bench",
    environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(293.15)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [(
        rows: ["#########", "#.......#", "#.......#", "#.......#", "#########"],
        painted: [(3, 2, "room")],
        structures: [
            (1, 2, "generator"), (2, 2, "utility_outlet_port"), (6, 1, "utility_outlet_port"),
            (4, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
            (3, 2, "research_server_rack"),
            (4, 2, "player_spawn", { "jobs": "research_director" }),
        ],
        machines: [(6, 2, "research_core")],
        items: [(4, 2, "laptop")],
        conduits: [
            (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
        ],
        links: [(4, 1, 6, 2), (4, 1, 3, 2)],
    )],
    roof: [".........", ".........", ".........", ".........", "........."],
    blends: { "room": (rows: [("o2", 26.19), ("n2", 98.53)], temperature_k: 293.15, amount: total) },
)]==]

t.world(HOP_MAP, 0)
local p_hop = t.join("research_director")
t.run_seconds(0.5)
t.staff_edit({ Spawn = { kind = "structure", prototype = "research_server_rack", pos = { x = 5, y = 2, z = 0 } } })
t.run_seconds(1.0)
laptop.ready(p_hop, 4, 2)
laptop.connect(p_hop, 4, 1, "access_point")
laptop.unlock(p_hop)
t.run_ticks(2)
for _, row in ui_controls.pressable(laptop.ui(p_hop), "link_join") do
    local subj = row.subject
    if type(subj) ~= "table" or (subj :: { name: unknown }).name ~= "laptop" then
        laptop.toggle(p_hop, "link_join", row.option :: ui_controls.Option?)
        t.run_ticks(2)
    end
end
laptop.close(p_hop)
t.drop(p_hop)
t.run_seconds(0.5)

local function open_rack_at(player: number, rx: number): string
    local rack_target = assert(t.target_at(player, rx, 2, "research_server_rack"), "rack visible")
    t.click(player, rx, 2, rack_target)
    t.run_ticks(2)
    return doc_prefix(player)
end

local _pre_r2 = open_rack_at(p_hop, 5)
assert(type(rack_data(p_hop, "hop_r2").linked_core_mac) == "string", "staggered Rack 2 linked to core")
t.ui_close(p_hop)
t.run_ticks(1)

local pre_r1 = open_rack_at(p_hop, 3)
insert_server(p_hop, pre_r1, 1)
select_bay(p_hop, pre_r1, 1)
t.ui_press(p_hop, pre_r1 .. "/bay/1/dept/science")
t.run_seconds(1.0)
local hop_pts_start = currency_total(PTS_SCIENCE)
local hop_frac_start = ui_controls.number(bay_at(rack_data(p_hop, "hop_start"), 1).fraction)
t.ui_close(p_hop)

for hop = 1, 8 do
    local src_x = if hop % 2 == 1 then 3 else 5
    local dst_x = if hop % 2 == 1 then 5 else 3
    local pre_src = open_rack_at(p_hop, src_x)
    select_bay(p_hop, pre_src, 1)
    t.ui_press(p_hop, pre_src .. "/bay/1/eject")
    t.run_ticks(2)
    t.ui_close(p_hop)
    assert(t.hands(p_hop).held == "research_server", "blade ejected for hop " .. tostring(hop))
    local dst_target = assert(t.target_at(p_hop, dst_x, 2, "research_server_rack"), "dst rack")
    t.click(p_hop, dst_x, 2, dst_target)
    t.run_ticks(2)
    t.run_seconds(0.15)
end
local _pre_end = open_rack_at(p_hop, 3)
local hop_frac_end = ui_controls.number(bay_at(rack_data(p_hop, "hop_end"), 1).fraction)
local hop_gained = (currency_total(PTS_SCIENCE) - hop_pts_start) + hop_frac_end - hop_frac_start
assert(hop_gained >= 0.0 and hop_gained <= 1.85, "cross-rack blade hopping capped: gained=" .. tostring(hop_gained))
t.run_seconds(2.0)
local _pre_settled = open_rack_at(p_hop, 3)
local hop_settled_bay = bay_at(rack_data(p_hop, "hop_settled"), 1)
local hop_settled_frac = ui_controls.number(hop_settled_bay.fraction)
local hop_settled_gain = (currency_total(PTS_SCIENCE) - hop_pts_start) + hop_settled_frac - hop_frac_start
assert(
    hop_settled_gain > 0.0 and hop_settled_gain <= 2.25,
    "blade still earns normally once stationary: gained=" .. tostring(hop_settled_gain)
        .. " start=" .. tostring(hop_frac_start)
        .. " end=" .. tostring(hop_frac_end)
        .. " settled=" .. tostring(hop_settled_frac)
        .. " on=" .. tostring(hop_settled_bay.on)
        .. " tripped=" .. tostring(hop_settled_bay.tripped)
        .. " occ=" .. tostring(hop_settled_bay.occupied)
)
assert(#t.script_errors() == 0, "no script errors in anti-exploit rack spec")
