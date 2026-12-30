-- Radiation Demo Facility end-to-end verification (`maps/radiation_demo.ron`):
--   1. Boots `maps/radiation_demo.ron` in Free Build, verifies breathable
--      interior air across all compartments, zero boot/script errors, and
--      presence of all four areas (hot room, shielded store, shower line,
--      storm & shelter bay).
--   2. Verifies the hot room emits measurable gamma that attenuates sharply
--      across both `lead_window_pane` and `lead_wall` into the shielded store,
--      and verifies the sealed Po-210 `rtg` outputs steady electrical power.
--   3. Walks a worker into the hot room to dock the plasma `emergency_tank`
--      into `radiation_collector` (verifying honest gamma power harvest), steps
--      onto the radium spill, and uses the l3 decontamination shower to wash
--      surface contamination into the `floor_drain` waste run/dewar with
--      conserved world-wide radium-chain moles.
--   4. Triggers `lunatic/tfs:radiation_storm_cycle`, advances into peak,
--      verifies open-sky catwalk >> roofed interior hallway > `radiation_shelter`
--      (`0 Sv/s`) with public `status_display` alerts, confirms `radiation_alarm`
--      closes linked `lead_shutter` during peak and leaves it closed after the
--      storm clears, and reopens `lead_shutter` via the safe-side wall button.

local conduit_matter = require("@helpers/conduit_matter")

type WalkDirection = "north" | "south" | "east" | "west"

local function format_script_errors(errors: { SpecScriptError }): string
    local parts: { string } = {}
    for _, err in errors do
        parts[#parts + 1] = err.file .. ": " .. err.why .. " (x" .. tostring(err.count) .. ")"
    end
    return table.concat(parts, "; ")
end

local function assert_no_script_errors(stage: string): ()
    local errors = t.script_errors()
    assert(#errors == 0, stage .. ": unexpected script errors: " .. format_script_errors(errors))
end

local function must_structure(x: number, y: number): SpecStructureAt
    local found = t.structure_at(x, y)
    if found == nil then
        error("expected structure at (" .. tostring(x) .. ", " .. tostring(y) .. ")")
    end
    return found
end

local function must_vessel(x: number, y: number, selector: string): SpecMatterVessel
    local found = t.vessel_at(x, y, selector)
    if found == nil then
        error(
            "expected "
                .. selector
                .. " vessel at ("
                .. tostring(x)
                .. ", "
                .. tostring(y)
                .. ")"
        )
    end
    return found
end

local function require_read(target: SpecRadiationTarget, label: string): SpecRadiationRead
    local reading = t.radiation_read(target)
    if reading == nil then
        error(label .. ": expected radiation reading, got nil")
    end
    return reading
end

local function gamma_gy_s(reading: SpecRadiationRead): number
    local entry = reading.by_kind.gamma
    return if entry ~= nil then entry.rate_gy_s else 0.0
end

local function has_component(x: number, y: number, id: string): boolean
    local comp = t.composition(x, y)
    for _, row in comp.components do
        if row.component == id then
            return true
        end
    end
    return false
end

local function has_message(messages: { string }, needle: string): boolean
    for _, line in messages do
        if string.find(line, needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function assert_breathable_room(x: number, y: number, label: string): ()
    local temp_k = t.room_temperature(x, y)
    assert(
        temp_k ~= nil and temp_k > 285.0 and temp_k < 305.0,
        label .. ": expected ~293 K room air, got " .. tostring(temp_k)
    )
    local pressure_kpa = t.room_pressure(x, y)
    assert(
        pressure_kpa ~= nil and pressure_kpa > 95.0 and pressure_kpa < 110.0,
        label .. ": expected ~101 kPa room pressure, got " .. tostring(pressure_kpa)
    )
    local gas = t.room_gas(x, y)
    local o2 = if gas ~= nil and type(gas.o2) == "number" then gas.o2 else 0.0
    local n2 = if gas ~= nil and type(gas.n2) == "number" then gas.n2 else 0.0
    assert(
        o2 > 5.0 and n2 > 20.0,
        label .. ": expected o2 + n2 air, got o2=" .. tostring(o2) .. ", n2=" .. tostring(n2)
    )
end

local function assign_by_pos(players: { number }, want_x: number, want_y: number): number
    for _, candidate in players do
        local px, py = t.pos(candidate)
        if px == want_x and py == want_y then
            return candidate
        end
    end
    error("no player spawned at (" .. tostring(want_x) .. ", " .. tostring(want_y) .. ")")
end

local function step_dir(
    player: number,
    dir: WalkDirection,
    want_x: number,
    want_y: number
): ()
    t.move(player, dir)
    t.run_seconds(0.5)
    local px, py = t.pos(player)
    assert(
        px == want_x and py == want_y,
        "expected player at ("
            .. tostring(want_x)
            .. ", "
            .. tostring(want_y)
            .. "), got ("
            .. tostring(px)
            .. ", "
            .. tostring(py)
            .. ")"
    )
end

local function pass_airlock(
    player: number,
    door_x: number,
    door_y: number,
    dir: WalkDirection,
    exit_x: number,
    exit_y: number
): ()
    local door = t.door_at(door_x, door_y)
    if door == nil then
        error("expected airlock at (" .. tostring(door_x) .. ", " .. tostring(door_y) .. ")")
    end
    if not door.open then
        t.move(player, dir)
        t.run_seconds(0.8)
        local after_bump = t.door_at(door_x, door_y)
        assert(
            after_bump ~= nil and after_bump.open,
            "unlocked airlock at ("
                .. tostring(door_x)
                .. ", "
                .. tostring(door_y)
                .. ") opened on bump"
        )
    end
    step_dir(player, dir, door_x, door_y)
    step_dir(player, dir, exit_x, exit_y)
end

local function vessel_phase_moles(
    x: number,
    y: number,
    selector: string,
    substance: string,
    phase: "gas" | "liquid" | "solid"
): number
    local v = must_vessel(x, y, selector)
    local row = v.contents[substance]
    if row == nil then
        return 0.0
    end
    if phase == "gas" then
        return row.gas or 0.0
    elseif phase == "liquid" then
        return row.liquid or 0.0
    end
    return row.solid or 0.0
end

local function room_radium(x: number, y: number): number
    local solid = t.room_solid(x, y)
    return if solid ~= nil then (solid.radium or 0.0) else 0.0
end

local function radium_chain_total(): number
    local sub = t.matter_totals().substances
    return (sub.radium or 0.0)
        + (sub.radon or 0.0)
        + (sub.polonium or 0.0)
        + (sub.lead or 0.0)
end

-- ---------------------------------------------------------------------------
-- 1. BOOT `maps/radiation_demo.ron`, VERIFY BREATHABLE AIR AND ALL 4 AREAS.
-- ---------------------------------------------------------------------------
t.world_file("radiation_demo.ron", 0, "free_build")
local crew = { t.join(), t.join() }
t.run_seconds(2.0)

local worker = assign_by_pos(crew, 13, 10)
local scanner = assign_by_pos(crew, 14, 10)

local env = t.environment()
local profile = env.profile
assert(
    profile ~= nil and profile.kind == "terrestrial" and profile.gravity_m_s2 > 9.0,
    "radiation_demo runs under terrestrial gravity for floor drainage"
)

-- Breathable interior air across every compartment.
assert_breathable_room(5, 4, "hot room")
assert_breathable_room(13, 4, "shielded store")
assert_breathable_room(5, 10, "decontamination bay")
assert_breathable_room(13, 10, "central roofed hallway")
assert_breathable_room(13, 15, "radiation shelter")

-- Roof coverage vs open-sky exterior catwalk.
local hall_roof = t.roof_composition(13, 10)
assert(hall_roof ~= nil and #hall_roof.components > 0, "central hallway carries steel roof")
assert(t.exposed(13, 10) == false, "central hallway is sheltered under roof")
assert(has_component(20, 10, "catwalk"), "exterior storm observation deck uses catwalk")
assert(t.exposed(20, 10) == true, "exterior catwalk sits under open sky")

-- Hot room structures and items.
for _, ux in { 2, 3, 4 } do
    assert(must_structure(ux, 2).id == "uranium_wall", "uranium_wall at (" .. tostring(ux) .. ", 2)")
end
assert(must_structure(3, 5).id == "waste_barrel", "waste_barrel present in hot room")
assert(must_structure(3, 5).state == "intact", "waste_barrel starts intact")
assert(must_structure(7, 2).id == "radiation_collector", "radiation_collector present in hot room")
assert(
    vessel_phase_moles(6, 2, "emergency_tank", "plasma", "gas") > 0.5,
    "plasma emergency_tank stands beside radiation_collector"
)
assert(
    vessel_phase_moles(8, 4, "beaker", "radium", "solid") > 0.05,
    "radium sample beaker stands inside hot room viewing window"
)
assert(must_structure(2, 6).id == "rtg", "rtg present in hot room")
assert(must_structure(6, 6).id == "radiation_alarm", "radiation_alarm mounted in hot room")
assert(must_structure(6, 6).state == "normal", "radiation_alarm starts armed in normal state")
local shutter = t.door_at(5, 7)
assert(shutter ~= nil and shutter.powered and shutter.open, "linked lead_shutter starts powered and open")
assert(must_structure(4, 8).id == "airlock_button", "safe-side shutter control button mounted at (4, 8)")

-- Shielded store walls, viewing window, gear, and medicines.
assert(has_component(9, 2, "lead_wall"), "lead_wall separates hot room and shielded store")
assert(has_component(9, 4, "lead_window_pane"), "lead_window_pane views into hot room")
assert(t.item_at(10, 5, "geiger_counter") ~= nil, "geiger_counter outside viewing window")
assert(t.item_at(10, 5, "dose_badge") ~= nil, "dose_badge outside viewing window")
assert(t.item_at(12, 2, "lead_box") ~= nil, "lead_box stocked in shielded store")
assert(t.item_at(13, 2, "rad_suit") ~= nil, "rad_suit stocked in shielded store")
assert(t.item_at(14, 2, "rad_hood") ~= nil, "rad_hood stocked in shielded store")
assert(t.item_at(15, 4, "health_analyzer") ~= nil, "health_analyzer stocked in shielded store")
assert(
    vessel_phase_moles(16, 4, "bottle", "potassium_iodide", "liquid") > 0.05,
    "potassium_iodide stocked in shielded store"
)
assert(
    vessel_phase_moles(16, 5, "bottle", "pentetic_acid", "liquid") > 0.05,
    "pentetic_acid stocked in shielded store"
)
assert(
    vessel_phase_moles(16, 6, "bottle", "prussian_blue", "liquid") > 0.05,
    "prussian_blue stocked in shielded store"
)

-- Shower line fixtures, plumbed water, and mop supplies.
assert(must_structure(6, 8).id == "shower", "decontamination shower mounted at (6, 8)")
assert(must_structure(6, 9).id == "floor_drain", "floor_drain adjacent to shower at (6, 9)")
assert(
    vessel_phase_moles(8, 8, "dewar", "water", "liquid") > 10000.0,
    "clean water dewar supplies shower on l3"
)
assert(
    vessel_phase_moles(8, 11, "dewar", "water", "liquid") == 0.0,
    "radiological waste dewar starts empty"
)
assert(t.item_at(3, 9, "mop") ~= nil, "mop stocked beside shower line")
assert(t.item_at(3, 10, "mop_bucket") ~= nil, "mop_bucket stocked beside shower line")

assert_no_script_errors("boot and layout")

-- ---------------------------------------------------------------------------
-- 2. HOT ROOM GAMMA, LEAD ATTENUATION INTO SHIELDED STORE, AND STEADY RTG.
-- ---------------------------------------------------------------------------
t.radiation_step_pass(1.0)

local hot_by_window = gamma_gy_s(require_read({ x = 7, y = 4 }, "hot room near radium sample"))
local hot_by_uranium = gamma_gy_s(require_read({ x = 3, y = 3 }, "hot room beside uranium wall"))
local store_window = gamma_gy_s(require_read({ x = 10, y = 4 }, "shielded store outside lead window"))
local store_lead_wall = gamma_gy_s(require_read({ x = 10, y = 2 }, "shielded store behind lead wall"))
local store_center = gamma_gy_s(require_read({ x = 13, y = 4 }, "shielded store center"))

assert(
    hot_by_window > 1e-5,
    "hot room emits measurable gamma near radium sample: " .. tostring(hot_by_window)
)
assert(
    hot_by_uranium > 5e-6,
    "uranium wall emits measurable gamma inside hot room: " .. tostring(hot_by_uranium)
)
assert(
    store_window < hot_by_window * 0.15,
    "lead_window_pane sharply attenuates hot room gamma: hot="
        .. tostring(hot_by_window)
        .. " window="
        .. tostring(store_window)
)
assert(
    store_lead_wall < hot_by_window * 0.02 and store_lead_wall < store_window,
    "lead_wall attenuates hot room gamma harder than lead_window_pane: wall="
        .. tostring(store_lead_wall)
        .. " window="
        .. tostring(store_window)
)
assert(
    store_center < hot_by_window * 0.05,
    "shielded store interior stays sharply attenuated: center=" .. tostring(store_center)
)

-- RTG boots active and holds steady ~302.5 W electrical output across leases.
local rtg_ent = must_structure(2, 6)
assert(rtg_ent.state == "active", "rtg runs active automatically on boot")
local rtg_w0 = t.bus_supply(rtg_ent.entity) or 0.0
assert(
    rtg_w0 > 290.0 and rtg_w0 < 315.0,
    "rtg outputs ~302.5 W electrical from 0.1 mol Po-210, got " .. tostring(rtg_w0)
)
t.run_seconds(3.5)
local rtg_w1 = t.bus_supply(rtg_ent.entity) or 0.0
assert(
    rtg_w1 > 290.0 and rtg_w1 < 315.0 and math.abs(rtg_w1 - rtg_w0) < 1.0,
    "rtg holds steady electrical power across refresh cycles: w0="
        .. tostring(rtg_w0)
        .. " w1="
        .. tostring(rtg_w1)
)
assert(must_structure(2, 6).state == "active", "rtg stays active across ticks")
assert_no_script_errors("hot room gamma and rtg")

-- ---------------------------------------------------------------------------
-- 3. COLLECTOR DOCKING + SHOWER DECONTAMINATION WITH MOLE CONSERVATION.
-- ---------------------------------------------------------------------------
local start_rad_moles = radium_chain_total()
assert(
    math.abs(start_rad_moles - 0.22) < 1e-6,
    "starting radium-chain moles match authored 0.22 mol, got " .. tostring(start_rad_moles)
)

-- Worker walks from central hallway (13, 10) into decontamination bay, through
-- open lead_shutter (5, 7) to the radiation_collector (7, 2) to dock the plasma
-- emergency_tank and switch it on, then steps onto the radium spill (4, 5) and
-- returns to the decontamination shower stall (6, 8).
step_dir(worker, "west", 12, 10)
step_dir(worker, "west", 11, 10)
step_dir(worker, "west", 10, 10)
pass_airlock(worker, 9, 10, "west", 8, 10)
step_dir(worker, "west", 7, 10)
step_dir(worker, "west", 6, 10)
step_dir(worker, "west", 5, 10)
step_dir(worker, "north", 5, 9)
step_dir(worker, "north", 5, 8)
step_dir(worker, "north", 5, 7)
step_dir(worker, "north", 5, 6)
step_dir(worker, "north", 5, 5)
step_dir(worker, "north", 5, 4)
step_dir(worker, "north", 5, 3)
step_dir(worker, "east", 6, 3)

local collector_ent = must_structure(7, 2)
assert(collector_ent.state == "off", "radiation_collector starts off before docking")
assert((t.bus_supply(collector_ent.entity) or 0.0) == 0.0, "off radiation_collector supplies 0 W")

local tank_target = assert(t.target_at(worker, 6, 2, "emergency_tank"), "worker sees plasma emergency_tank")
t.click(worker, 6, 2, tank_target)
t.run_ticks(2)
assert(t.hands(worker).held == "emergency_tank", "worker picked up plasma emergency_tank")

local collector_target = assert(
    t.target_at(worker, 7, 2, "radiation_collector"),
    "worker sees radiation_collector"
)
t.click(worker, 7, 2, collector_target)
t.run_ticks(2)
assert(t.hands(worker).held == nil, "plasma emergency_tank docked into radiation_collector")
assert(must_structure(7, 2).state == "off", "docking tank leaves radiation_collector off")

t.click(
    worker,
    7,
    2,
    (assert(t.target_at(worker, 7, 2, "radiation_collector"), "worker sees docked radiation_collector"))
)
t.run_ticks(2)
assert(must_structure(7, 2).state == "active", "bare-hand click activates radiation_collector")

t.run_seconds(2.5)
local collector_rad = require_read(collector_ent.entity, "active hot room radiation_collector")
local collector_absorbed_w = collector_rad.absorbed_j or 0.0
local collector_w = t.bus_supply(collector_ent.entity) or 0.0
assert(
    collector_w > 1e-4 and collector_w <= collector_absorbed_w,
    "docked active radiation_collector harvests hot room gamma honestly: out="
        .. tostring(collector_w)
        .. " absorbed="
        .. tostring(collector_absorbed_w)
)

step_dir(worker, "west", 5, 3)
step_dir(worker, "south", 5, 4)
step_dir(worker, "south", 5, 5)
step_dir(worker, "west", 4, 5)
step_dir(worker, "east", 5, 5)
step_dir(worker, "south", 5, 6)
step_dir(worker, "south", 5, 7)
step_dir(worker, "south", 5, 8)
step_dir(worker, "east", 6, 8)

-- Scanner collects the map's own geiger_counter from the shielded store window
-- bench (10, 5), switches it on, and walks to clean tile (7, 9) beside shower.
step_dir(scanner, "west", 13, 10)
step_dir(scanner, "north", 13, 9)
step_dir(scanner, "north", 13, 8)
pass_airlock(scanner, 13, 7, "north", 13, 6)
step_dir(scanner, "north", 13, 5)
step_dir(scanner, "west", 12, 5)
step_dir(scanner, "west", 11, 5)

local geiger_target = assert(t.target_at(scanner, 10, 5, "geiger_counter"), "scanner sees geiger_counter")
t.click(scanner, 10, 5, geiger_target)
t.run_ticks(2)
assert(t.hands(scanner).held == "geiger_counter", "scanner picked up map geiger_counter")
t.use_self(scanner)
t.run_ticks(2)

step_dir(scanner, "east", 12, 5)
step_dir(scanner, "east", 13, 5)
step_dir(scanner, "south", 13, 6)
pass_airlock(scanner, 13, 7, "south", 13, 8)
step_dir(scanner, "south", 13, 9)
step_dir(scanner, "south", 13, 10)
step_dir(scanner, "west", 12, 10)
step_dir(scanner, "west", 11, 10)
step_dir(scanner, "west", 10, 10)
pass_airlock(scanner, 9, 10, "west", 8, 10)
step_dir(scanner, "west", 7, 10)
step_dir(scanner, "north", 7, 9)

-- Confirm worker carries radium surface contamination before showering.
t.messages(scanner)
t.click(scanner, 6, 8, t.body_target(scanner, worker))
t.run_ticks(2)
local dirty_scan = t.messages(scanner)
assert(
    has_message(dirty_scan, "Surface contamination on") and has_message(dirty_scan, "radium"),
    "worker carries radium surface film before shower: " .. table.concat(dirty_scan, " | ")
)

-- Baseline clean water supply and waste pipe gamma right before shower turns on.
t.radiation_step_pass(1.0)
local clean_water_before = vessel_phase_moles(8, 8, "dewar", "water", "liquid")
local waste_gamma_before = gamma_gy_s(require_read({ x = 7, y = 11 }, "waste pipe before shower"))

-- Turn shower on, rinse for 12.5 s, then turn shower off.
local shower_target = assert(t.target_at(worker, 6, 8, "shower"), "worker sees decontamination shower")
t.click(worker, 6, 8, shower_target)
t.run_ticks(2)
assert(must_structure(6, 8).state == "on", "shower switches to on state")

t.run_seconds(12.5)

t.click(worker, 6, 8, (assert(t.target_at(worker, 6, 8, "shower"), "worker sees active shower")))
t.run_ticks(2)
assert(must_structure(6, 8).state == "off", "shower switches back to off state")

t.run_seconds(2.0)
t.radiation_step_pass(1.0)

-- Worker is clean and shower deck flushed washed radium into floor drain.
t.messages(scanner)
t.click(scanner, 6, 8, t.body_target(scanner, worker))
t.run_ticks(2)
local clean_scan = t.messages(scanner)
assert(
    has_message(clean_scan, "Surface contamination on") and has_message(clean_scan, "none detected."),
    "worker is clean after clean-water shower: " .. table.concat(clean_scan, " | ")
)
assert(
    room_radium(6, 8) < 1e-8,
    "washed radium flushed off shower tile into floor_drain, left=" .. tostring(room_radium(6, 8))
)

-- Clean supply drew water while isolated l3 waste line and waste dewar caught runoff + radium.
local clean_water_after = vessel_phase_moles(8, 8, "dewar", "water", "liquid")
assert(
    clean_water_after < clean_water_before - 10.0,
    "clean water dewar supplied shower spray: before="
        .. tostring(clean_water_before)
        .. " after="
        .. tostring(clean_water_after)
)
local waste_pipe_liq = conduit_matter.liquid(7, 11)
assert(
    waste_pipe_liq ~= nil and (waste_pipe_liq.water or 0.0) > 0.1,
    "waste l3 pipe received shower runoff water"
)
local waste_tank_water = vessel_phase_moles(8, 11, "dewar", "water", "liquid")
assert(
    waste_tank_water > 1.0,
    "radiological waste dewar received shower wash water, got " .. tostring(waste_tank_water)
)
local waste_gamma_after = gamma_gy_s(require_read({ x = 7, y = 11 }, "waste pipe after shower"))
assert(
    waste_gamma_after > waste_gamma_before + 1e-7,
    "waste l3 pipe gamma rose from washed radium: before="
        .. tostring(waste_gamma_before)
        .. " after="
        .. tostring(waste_gamma_after)
)

local end_rad_moles = radium_chain_total()
assert(
    math.abs(end_rad_moles - start_rad_moles) < 1e-8,
    "radium-chain moles must conserve across whole world: start="
        .. tostring(start_rad_moles)
        .. " end="
        .. tostring(end_rad_moles)
)
assert_no_script_errors("decontamination shower")

-- ---------------------------------------------------------------------------
-- 4. RADIATION STORM CYCLE, ALARM SHUTTER INTERLOCK, AND SAFE-SIDE REOPENING.
-- ---------------------------------------------------------------------------
local shutter_pre_storm = assert(t.door_at(5, 7), "lead_shutter present before storm")
assert(
    shutter_pre_storm.powered and shutter_pre_storm.open,
    "lead_shutter stays powered and open before storm starts"
)
assert(
    must_structure(6, 6).state ~= "hazard",
    "radiation_alarm is not in hazard before storm starts"
)

local cycle_start = t.staff_action(scanner, "lunatic/tfs:radiation_storm_cycle", {
    args = {
        warning_s = 2,
        ramp_s = 1,
        peak_s = 10,
        clear_s = 1,
    },
})
assert(
    cycle_start.ok,
    "radiation_storm_cycle must start cleanly: refused=" .. tostring(cycle_start.refused)
)
t.tick()

local warn_display = must_structure(14, 8)
assert(
    warn_display.fields["lunatic/tfs:display_line1"] == "RADIATION STORM"
        and warn_display.fields["lunatic/tfs:display_line2"] == "SEEK SHELTER",
    "hallway status_display telegraphs storm warning"
)
local shutter_warn = assert(t.door_at(5, 7), "lead_shutter during storm warning")
assert(shutter_warn.open, "lead_shutter stays open during telegraph warning before onset")

-- Advance past 2 s warning + 1 s ramp + shutter close (1.388 s) cleanly into peak storm.
t.run_seconds(5.5)

local peak_display = must_structure(14, 8)
assert(
    peak_display.fields["lunatic/tfs:display_line1"] == "RADIATION STORM"
        and peak_display.fields["lunatic/tfs:display_line2"] == "STORM IN PROGRESS",
    "hallway status_display announces storm in progress at peak"
)

local open_sky = require_read({ x = 20, y = 10 }, "peak storm open-sky catwalk")
local roofed_hall = require_read({ x = 13, y = 10 }, "peak storm roofed interior hallway")
local shelter_room = require_read({ x = 13, y = 15 }, "peak storm radiation_shelter room")

assert(
    open_sky.rate_sv_s >= 0.05 and open_sky.rate_sv_s <= 0.15,
    "open-sky catwalk peak storm sits in 0.05..0.15 Sv/s, got " .. tostring(open_sky.rate_sv_s)
)
assert(
    open_sky.rate_sv_s > roofed_hall.rate_sv_s * 2.0 and roofed_hall.rate_sv_s > 0.01,
    "open sky sharply exceeds roofed interior during storm peak: open="
        .. tostring(open_sky.rate_sv_s)
        .. " roofed="
        .. tostring(roofed_hall.rate_sv_s)
)
assert(
    shelter_room.rate_sv_s == 0.0,
    "radiation_shelter blocks 100% of external storm radiation (0 Sv/s), got "
        .. tostring(shelter_room.rate_sv_s)
)
assert(
    must_structure(6, 6).state == "hazard",
    "hot room radiation_alarm trips to hazard under roofed storm peak"
)
local shutter_peak = assert(t.door_at(5, 7), "lead_shutter during storm peak")
assert(
    not shutter_peak.open and not shutter_peak.moving,
    "radiation_alarm automatically closes linked lead_shutter during storm peak"
)

-- Advance past peak + ramp-down and confirm storm clears while shutter holds shut.
t.run_seconds(12.0)
local post_sky = require_read({ x = 20, y = 10 }, "post-storm open-sky catwalk")
assert(
    post_sky.rate_sv_s < 1e-6,
    "open-sky catwalk clears after storm ends, got " .. tostring(post_sky.rate_sv_s)
)
local clear_display = must_structure(14, 8)
assert(
    clear_display.fields["lunatic/tfs:display_line1"] == nil
        and clear_display.fields["lunatic/tfs:display_line2"] == nil,
    "hallway status_display clears after storm ends"
)
assert(
    must_structure(6, 6).state ~= "hazard",
    "radiation_alarm clears hazard state after storm ends"
)
local shutter_post_storm = assert(t.door_at(5, 7), "lead_shutter after storm ends")
assert(
    not shutter_post_storm.open and not shutter_post_storm.moving,
    "lead_shutter stays closed after storm clears until operated"
)

-- Reopen lead_shutter from the safe-side decontamination bay button at (4, 8)
-- and verify an operator can walk back into the hot room.
step_dir(worker, "west", 5, 8)
local shutter_button = assert(
    t.target_at(worker, 4, 8, "airlock_button"),
    "worker sees safe-side lead_shutter control button"
)
t.click(worker, 4, 8, shutter_button)
t.run_seconds(3.0)
local shutter_reopened = assert(t.door_at(5, 7), "lead_shutter after safe-side button press")
assert(
    shutter_reopened.open and not shutter_reopened.moving,
    "safe-side shutter control button reopens lead_shutter after storm clears"
)
step_dir(worker, "north", 5, 7)
step_dir(worker, "north", 5, 6)
assert_no_script_errors("radiation storm cycle and shutter recovery")
