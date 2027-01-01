local conduit_matter = require("@helpers/conduit_matter")

-- Radiological decontamination spec (AC 6, P136.21):
--   1. Full AC 6 chain: walk onto a radium spill -> leave measurable shed trail
--      across clean tiles -> contaminate a clean wrench on touch -> shower with
--      clean l3 piped water -> worker, worn uniform, and shower are clean,
--      washed radium + water flush into the floor_drain waste pipe/tank, and
--      total radium-chain moles conserve across the whole world.
--   2. Contaminated supply water (`tritiated_water`) sprays radioactive surface
--      film onto a clean bather instead of cleaning them; a dry unplumbed shower
--      sprays zero phantom water.
--   3. Showering beside a strong gamma source does NOT pause or reduce
--      radiation dose accrual (diverging from tgstation).
--   4. Wet mop wiping removes surface film into the mop (`space_cleaner` 0.95
--      strictly beats plain `water` 0.80, dry mop removes none), and wringing
--      into a `mop_bucket` puts the conserved radioisotopes into the bucket.

local function has_message(messages: { string }, needle: string): boolean
    for _, line in messages do
        if string.find(line, needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function has_sound(sounds: { string }, wanted: string): boolean
    for _, name in sounds do
        if name == wanted then
            return true
        end
    end
    return false
end

local function require_read(target: SpecRadiationTarget, label: string): SpecRadiationRead
    local reading = t.radiation_read(target)
    if reading == nil then
        error(label .. ": expected radiation reading, got nil")
    end
    return reading
end

local function require_body_dose(player: number, label: string): SpecRadiationBodyDose
    local dose = t.radiation_body_dose(player)
    if dose == nil then
        error(label .. ": expected body dose reading, got nil")
    end
    return dose
end

local function gamma_gy_s(reading: SpecRadiationRead): number
    local entry = reading.by_kind.gamma
    return if entry ~= nil then entry.rate_gy_s else 0.0
end

local function radium_chain_total(): number
    local sub = t.matter_totals().substances
    return (sub.radium or 0.0)
        + (sub.radon or 0.0)
        + (sub.polonium or 0.0)
        + (sub.lead or 0.0)
end

local function room_radium(x: number, y: number): number
    local solid = t.room_solid(x, y)
    return if solid ~= nil then (solid.radium or 0.0) else 0.0
end

local function room_water_l(x: number, y: number): number
    local liquid = t.room_liquid(x, y)
    return if liquid ~= nil then (liquid.water or 0.0) else 0.0
end

local function vessel_liquid_water(x: number, y: number, proto: string): number
    local v = assert(t.vessel_at(x, y, proto), "expected " .. proto .. " at (" .. x .. ", " .. y .. ")")
    local w = v.contents.water
    return if w ~= nil then (w.liquid or 0.0) else 0.0
end

local function step_dir(
    player: number,
    dir: "north" | "south" | "east" | "west",
    want_x: number,
    want_y: number
): ()
    t.move(player, dir)
    t.run_seconds(0.5)
    local x, y = t.pos(player)
    assert(
        x == want_x and y == want_y,
        "expected player at (" .. want_x .. ", " .. want_y .. "), got (" .. x .. ", " .. y .. ")"
    )
end

local function assign_by_pos(players: { number }, want_x: number, want_y: number): number
    for i = 1, #players do
        local px, py = t.pos(players[i])
        if px == want_x and py == want_y then
            return players[i]
        end
    end
    error("no player spawned at (" .. want_x .. ", " .. want_y .. ")")
end

-- ---------------------------------------------------------------------------
-- 1. FULL AC 6 END-TO-END: SPILL -> TRAIL -> ITEM TOUCH -> SHOWER -> DRAIN
--    WASTE PIPE/TANK WITH EXACT WORLD-WIDE MOLE CONSERVATION.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "decon shower ac6 bench",
    needs: ["gravity"],
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'L': (composition: (components: [(component: "station_base"), (component: "lead_wall")])),
    },
    blends: {
        "radium_spill": (
            rows: [
                ("o2", 26.1914),
                ("n2", 98.5295),
                ("radium:solid", 0.01),
            ],
            temperature_k: 293.15,
            amount: total,
        ),
        // 500 L liquid water feeding the shower through its l3 pipe.
        "clean_water": (
            rows: [("water", 27754.6489)],
            temperature_k: 293.15,
            amount: total,
        ),
    },
    levels: [
        (
            rows: [
                "###########",
                "#......L..#",
                "#......L..#",
                "#LLLLLLL..#",
                "###########",
            ],
            painted: [(2, 1, "radium_spill")],
            structures: [
                (1, 1, "player_spawn"),
                (1, 2, "player_spawn"),
                (6, 1, "shower", { "mount": "north", "pipe": "east", "channel": "l3" }),
                (9, 1, "connector_port", { "pipe": "west" }),
                (9, 1, "dewar", { "blend": "clean_water" }),
                (6, 2, "floor_drain", { "pipe": "south" }),
                (9, 3, "connector_port", { "pipe": "west" }),
                (9, 3, "dewar"),
            ],
            items: [
                (5, 1, "wrench"),
            ],
            conduits: [
                // Isolated l3 clean supply run: dewar (9,1) -> (8,1) -> (7,1) -> shower (6,1).
                (x: 7, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 8, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                // Isolated l3 waste run: floor_drain (6,2) -> (6,3) -> (7,3) -> (8,3) -> waste dewar (9,3).
                (x: 6, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 7, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 8, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
        ),
    ],
    roof: [
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
    ],
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local b1_players = { t.join(), t.join() }
t.run_seconds(1.5)
local worker = assign_by_pos(b1_players, 1, 1)
local scanner = assign_by_pos(b1_players, 1, 2)

local start_rad_moles = radium_chain_total()
assert(
    math.abs(start_rad_moles - 0.01) < 1e-9,
    "starting radium total must match authored 0.01 mol, got " .. tostring(start_rad_moles)
)

-- Equip and switch ON the scanner's Geiger counter.
t.give(scanner, "geiger_counter")
t.run_ticks(2)
t.use_self(scanner)
t.run_ticks(2)

-- Baseline waste pipe gamma before any washing.
t.radiation_step_pass(1.0)
local waste_gamma_before = gamma_gy_s(require_read({ x = 8, y = 3 }, "waste pipe baseline"))

-- Worker walks onto radium spill (2, 1), across two clean trail tiles (3, 1) and (4, 1),
-- picks up and drops clean wrench at (5, 1), and steps under the shower at (6, 1).
step_dir(worker, "east", 2, 1)
step_dir(worker, "east", 3, 1)
step_dir(worker, "east", 4, 1)
step_dir(worker, "east", 5, 1)

local trail_1 = room_radium(3, 1)
local trail_2 = room_radium(4, 1)
assert(trail_1 > 1e-5, "first clean trail tile received shed radium: " .. tostring(trail_1))
assert(trail_2 > 1e-5, "second clean trail tile received shed radium: " .. tostring(trail_2))

-- Touch / pick up clean wrench at (5, 1) to contaminate it, then set it down.
local wrench_target = assert(t.target_at(worker, 5, 1, "wrench"), "wrench lies on (5, 1)")
t.click(worker, 5, 1, wrench_target)
t.run_ticks(2)
assert(t.hands(worker).held == "wrench", "worker picked up wrench")
t.drop(worker)
t.run_ticks(2)
assert(t.hands(worker).held == nil, "worker dropped contaminated wrench at (5, 1)")

-- Worker steps under the shower at (6, 1).
step_dir(worker, "east", 6, 1)

-- Scanner moves along clean row y = 2 to (5, 2) to scan both wrench (5, 1) and worker (6, 1).
step_dir(scanner, "east", 2, 2)
step_dir(scanner, "east", 3, 2)
step_dir(scanner, "east", 4, 2)
step_dir(scanner, "east", 5, 2)

-- Verify touched wrench is contaminated with radium.
t.messages(scanner)
t.click(scanner, 5, 1, (assert(t.target_at(scanner, 5, 1, "wrench"), "scanner sees wrench")))
t.run_ticks(2)
local wrench_scan = t.messages(scanner)
assert(
    has_message(wrench_scan, "Surface contamination on wrench") and has_message(wrench_scan, "radium"),
    "touched wrench carries radium surface film: " .. table.concat(wrench_scan, " | ")
)

-- Verify worker carries radium contamination BEFORE showering.
t.messages(scanner)
t.click(scanner, 6, 1, t.body_target(scanner, worker))
t.run_ticks(2)
local dirty_worker_scan = t.messages(scanner)
assert(
    has_message(dirty_worker_scan, "Surface contamination on") and has_message(dirty_worker_scan, "radium"),
    "worker carries radium surface film before shower: " .. table.concat(dirty_worker_scan, " | ")
)

-- Worker turns shower ON, rinses for 12 s (12 cycles at 80%/s cleans well past MOLAR_EPSILON),
-- then turns shower OFF.
t.sounds(worker)
local shower_target = assert(t.target_at(worker, 6, 1, "shower"), "worker sees shower")
t.click(worker, 6, 1, shower_target)
t.run_ticks(2)
assert(assert(t.structure_at(6, 1)).state == "on", "shower switches to on state")
assert(has_sound(t.sounds(worker), "shower_start"), "turning shower on plays shower_start")

t.run_seconds(12.5)
assert(has_sound(t.sounds(worker), "shower_loop"), "active shower plays shower_loop")

t.click(worker, 6, 1, (assert(t.target_at(worker, 6, 1, "shower"), "worker sees active shower")))
t.run_ticks(2)
assert(assert(t.structure_at(6, 1)).state == "off", "shower switches back to off state")
assert(has_sound(t.sounds(worker), "shower_end"), "shutting shower off plays shower_end")

-- Allow waste pipe liquid equalization into waste dewar and step radiation pass.
t.run_seconds(2.0)
t.radiation_step_pass(1.0)

-- Worker and worn gear are now completely clean.
t.messages(scanner)
t.click(scanner, 6, 1, t.body_target(scanner, worker))
t.run_ticks(2)
local clean_worker_scan = t.messages(scanner)
assert(
    has_message(clean_worker_scan, "Surface contamination on")
        and has_message(clean_worker_scan, "none detected."),
    "worker and worn uniform are clean after showering: " .. table.concat(clean_worker_scan, " | ")
)
assert(
    room_radium(6, 1) < 1e-8,
    "washed radium flushed off shower tile into floor drain, left=" .. tostring(room_radium(6, 1))
)

-- Waste pipe and waste tank received wash runoff and washed radium.
local waste_pipe_liq = conduit_matter.liquid(8, 3)
assert(
    waste_pipe_liq ~= nil and (waste_pipe_liq.water or 0.0) > 0.1,
    "waste l3 pipe received shower wash water"
)
local waste_tank_water = vessel_liquid_water(9, 3, "dewar")
assert(
    waste_tank_water > 1.0,
    "waste tank received shower wash water, got " .. tostring(waste_tank_water) .. " mol"
)
local waste_gamma_after = gamma_gy_s(require_read({ x = 8, y = 3 }, "waste pipe after shower"))
assert(
    waste_gamma_after > waste_gamma_before + 1e-7,
    "waste pipe gamma rose from washed radium: before="
        .. tostring(waste_gamma_before)
        .. " after="
        .. tostring(waste_gamma_after)
)

-- Exact world-wide mole conservation of radium + decay daughters.
local end_rad_moles = radium_chain_total()
assert(
    math.abs(end_rad_moles - start_rad_moles) < 1e-8,
    "radium-chain moles must conserve across whole world: start="
        .. tostring(start_rad_moles)
        .. " end="
        .. tostring(end_rad_moles)
)
assert(#t.script_errors() == 0, "AC 6 shower bench finished with zero script errors")

-- ---------------------------------------------------------------------------
-- 2. CONTAMINATED FEED WATER (`tritiated_water`) CONTAMINATES A CLEAN BATHER;
--    DRY DISCONNECTED SHOWER PRODUCES ZERO PHANTOM WATER.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "contaminated shower feed bench",
    needs: ["gravity"],
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "tritiated_supply": (
            rows: [
                ("water", 10000.0),
                ("tritiated_water", 5000.0),
            ],
            temperature_k: 293.15,
            amount: total,
        ),
    },
    levels: [
        (
            rows: [
                "########",
                "#..#..##",
                "#..#..##",
                "########",
            ],
            structures: [
                (2, 1, "player_spawn"),
                (2, 2, "player_spawn"),
                (2, 1, "shower", { "mount": "north", "pipe": "east", "channel": "l3" }),
                (5, 1, "connector_port", { "pipe": "west" }),
                (5, 1, "dewar", { "blend": "tritiated_supply" }),
                // Dry unplumbed shower on tile (1, 1) with no connected pipe.
                (1, 1, "shower", { "mount": "north" }),
            ],
            conduits: [
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
    ],
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local b2_players = { t.join(), t.join() }
t.run_seconds(1.5)
local bather = assign_by_pos(b2_players, 2, 1)
local tester = assign_by_pos(b2_players, 2, 2)

local sub_before_t2o = t.matter_totals().substances
local start_t2o_equiv = (sub_before_t2o.tritiated_water or 0.0) + 0.5 * (sub_before_t2o.helium or 0.0)

t.give(tester, "geiger_counter")
t.run_ticks(2)
t.use_self(tester)
t.run_ticks(2)

-- Clean bather scans clean before turning on the contaminated shower.
t.messages(tester)
t.click(tester, 2, 1, t.body_target(tester, bather))
t.run_ticks(2)
assert(
    has_message(t.messages(tester), "none detected."),
    "bather starts completely clean"
)

-- Turn ON the tritiated_water-fed shower and spray for 3 seconds.
t.click(bather, 2, 1, (assert(t.target_at(bather, 2, 1, "shower"), "bather sees dirty shower")))
t.run_seconds(3.5)
t.click(bather, 2, 1, (assert(t.target_at(bather, 2, 1, "shower"), "bather shuts off dirty shower")))
t.run_ticks(2)

-- Bather steps west to tile (1, 1) and gets scanned by tester at (2, 2).
step_dir(bather, "west", 1, 1)
t.messages(tester)
t.click(tester, 1, 1, t.body_target(tester, bather))
t.run_ticks(2)
local dirty_feed_scan = t.messages(tester)
assert(
    has_message(dirty_feed_scan, "Surface contamination on")
        and has_message(dirty_feed_scan, "tritiated_water"),
    "contaminated shower supply must deposit tritiated_water film onto bather: "
        .. table.concat(dirty_feed_scan, " | ")
)

-- Verify dry unplumbed shower at (1, 1) sprays ZERO phantom water when turned ON.
local water_before_dry = room_water_l(1, 1)
t.messages(bather)
t.click(bather, 1, 1, (assert(t.target_at(bather, 1, 1, "shower"), "bather sees dry shower")))
t.run_ticks(2)
assert(
    has_message(t.messages(bather), "supply pipe is dry"),
    "dry shower warns that its supply pipe is dry"
)
t.run_seconds(2.5)
local water_after_dry = room_water_l(1, 1)
assert(
    math.abs(water_after_dry - water_before_dry) < 1e-6,
    "dry unplumbed shower must never spray phantom water: before="
        .. tostring(water_before_dry)
        .. " after="
        .. tostring(water_after_dry)
)

-- Conserve tritiated_water + decay helium (`T2O -> 2 He + 0.5 O2`).
local sub_after_t2o = t.matter_totals().substances
local end_t2o_equiv = (sub_after_t2o.tritiated_water or 0.0) + 0.5 * (sub_after_t2o.helium or 0.0)
assert(
    math.abs(end_t2o_equiv - start_t2o_equiv) < 1e-5,
    "tritiated_water moles must conserve: start="
        .. tostring(start_t2o_equiv)
        .. " end="
        .. tostring(end_t2o_equiv)
)
assert(#t.script_errors() == 0, "contaminated feed bench finished with zero script errors")

-- ---------------------------------------------------------------------------
-- 3. SHOWERING BESIDE A STRONG GAMMA SOURCE DOES NOT PAUSE OR REDUCE DOSE.
-- ---------------------------------------------------------------------------
local function shower_room(valve: "on" | "off", wrenches: number): string
    return [==[(
    name: "shower dose non-pause bench",
    needs: ["gravity"],
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "clean_water": (
            rows: [("water", 27754.6489)],
            temperature_k: 293.15,
            amount: total,
        ),
    },
    levels: [
        (
            rows: [
                "#######",
                "#..#..#",
                "#..#..#",
                "#..#..#",
                "#######",
            ],
            structures: [
                (2, 1, "player_spawn"),
                (2, 1, "shower", "]==] .. valve .. [==[", { "mount": "north", "pipe": "east", "channel": "l3" }),
                (5, 1, "connector_port", { "pipe": "west" }),
                (5, 1, "dewar", { "blend": "clean_water" }),
            ],
            items: []==] .. string.rep('(2, 1, "wrench"),', wrenches) .. [==[],
            conduits: [
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==]
end

t.world(shower_room("off", 0), 0, "free_build")
t.set_round_flag("lunatic/tfs:breathing", false)

local exposed = t.join()
t.run_seconds(1.5)

assert(
    t.radiation_set_source({ x = 2, y = 3 }, { gamma = 100.0 }) == nil,
    "strong gamma source placed 2 m south of shower"
)

-- Baseline dose rate with shower OFF.
t.radiation_step_pass(1.0)
local dose_off = require_body_dose(exposed, "dose with shower off")
local rate_off = dose_off.rate_sv_s
local burden_before = dose_off.burden_sv
local lifetime_before = dose_off.lifetime_sv
assert(rate_off > 1e-4, "strong gamma source delivers substantial dose rate: " .. tostring(rate_off))

-- Turn shower ON and stand in active clean water spray for 5 seconds.
t.sounds(exposed)
t.click(exposed, 2, 1, (assert(t.target_at(exposed, 2, 1, "shower"), "exposed worker sees shower")))
t.run_seconds(5.5)
assert(assert(t.structure_at(2, 1)).state == "on", "shower remained on throughout exposure")
assert(has_sound(t.sounds(exposed), "shower_loop"), "shower actively sprayed during exposure")

t.radiation_step_pass(1.0)
local dose_on = require_body_dose(exposed, "dose while showering")
assert(
    math.abs(dose_on.rate_sv_s - rate_off) < rate_off * 0.05,
    "active shower must not suppress gamma dose rate: off="
        .. tostring(rate_off)
        .. " on="
        .. tostring(dose_on.rate_sv_s)
)
assert(
    dose_on.lifetime_sv > lifetime_before + rate_off * 4.5,
    "active shower must not pause cumulative radiation dose: before="
        .. tostring(lifetime_before)
        .. " after="
        .. tostring(dose_on.lifetime_sv)
)
assert(
    dose_on.burden_sv > burden_before + rate_off * 4.0,
    "active shower must not pause or heal acute radiation burden: before="
        .. tostring(burden_before)
        .. " after="
        .. tostring(dose_on.burden_sv)
)
assert(#t.script_errors() == 0, "shower dose bench finished with zero script errors")

-- A full tile census can still exceed the number of washes a cycle can
-- commit. The shower must wait without spending water or losing its timer.
-- Start open because the tools obscure the valve in the player's view.
t.world(shower_room("on", 4094), 0, "free_build")
t.set_round_flag("lunatic/tfs:breathing", false)
local cleaner = t.join()
t.run_seconds(1.5)
local supply = conduit_matter.liquid(3, 1)
assert(supply and (supply.water or 0) > 0, "water reaches the crowded shower")
assert(#t.items_at(2, 1) >= 4094, "the tools are on the shower tile")
assert(assert(t.structure_at(2, 1)).state == "on", "the crowded shower starts open")
t.run_seconds(1)
assert(not has_sound(t.sounds(cleaner), "shower_loop"), "a deferred spray stays silent")
assert(room_water_l(2, 1) == 0, "an oversized wash leaves the water in the line")
local scheduled = 0
for _, row in t.ledger_rows("TimerScheduled") do
    if row.timer == "lunatic/tfs:shower_cycle" then
        scheduled += 1
    end
end
assert(scheduled >= 3, "the shower retries both deferred sprays")
assert(#t.script_errors() == 0, "the crowded shower keeps its timer without script errors")

-- ---------------------------------------------------------------------------
-- 4. MOP + `space_cleaner` (0.95) VS PLAIN `water` (0.80) AND `mop_bucket`
--    WRINGING WITH EXACT MOLE CONSERVATION.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "mop cleaner vs water decon bench",
    needs: ["gravity"],
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "radium_spill": (
            rows: [
                ("o2", 26.1914),
                ("n2", 98.5295),
                ("radium:solid", 0.01),
            ],
            temperature_k: 293.15,
            amount: total,
        ),
        // ~90 mL water in 250 mL mop head -> 160 mL headspace.
        "mop_water": (
            rows: [("water", 5.0)],
            temperature_k: 293.15,
            amount: total,
        ),
        // ~91 mL space_cleaner + water in 250 mL mop head -> 159 mL headspace.
        "mop_cleaner": (
            rows: [("space_cleaner", 0.5), ("water", 2.0)],
            temperature_k: 293.15,
            amount: total,
        ),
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
            painted: [
                (2, 1, "radium_spill"),
                (2, 3, "radium_spill"),
            ],
            structures: [
                (1, 1, "player_spawn"),
                (1, 3, "player_spawn"),
                (3, 2, "player_spawn"),
            ],
            items: [
                (3, 1, "wrench"),
                (4, 1, "mop", { "blend": "mop_water" }),
                (4, 1, "mop_bucket"),
                (3, 3, "wrench"),
                (4, 3, "mop", { "blend": "mop_cleaner" }),
                (4, 3, "mop_bucket"),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local b4_players = { t.join(), t.join(), t.join() }
t.run_ticks(3)
local lane_a = assign_by_pos(b4_players, 1, 1)
local lane_b = assign_by_pos(b4_players, 1, 3)
local janitor = assign_by_pos(b4_players, 3, 2)

local start_rad_mop = radium_chain_total()
assert(
    math.abs(start_rad_mop - 0.02) < 1e-9,
    "starting radium total across both lanes must be 0.02 mol, got " .. tostring(start_rad_mop)
)

-- Contaminate both wrenches identically via mirrored spill walks and touch pickup,
-- then step back west so the dense mop_buckets at (4, 1) and (4, 3) stay undisturbed.
step_dir(lane_a, "east", 2, 1)
step_dir(lane_a, "east", 3, 1)
t.click(lane_a, 3, 1, (assert(t.target_at(lane_a, 3, 1, "wrench"), "lane A wrench")))
t.run_ticks(2)
assert(t.hands(lane_a).held == "wrench", "lane A picked up wrench")
t.drop(lane_a)
t.run_ticks(2)
step_dir(lane_a, "west", 2, 1)
step_dir(lane_a, "west", 1, 1)

step_dir(lane_b, "east", 2, 3)
step_dir(lane_b, "east", 3, 3)
t.click(lane_b, 3, 3, (assert(t.target_at(lane_b, 3, 3, "wrench"), "lane B wrench")))
t.run_ticks(2)
assert(t.hands(lane_b).held == "wrench", "lane B picked up wrench")
t.drop(lane_b)
t.run_ticks(2)
step_dir(lane_b, "west", 2, 3)
step_dir(lane_b, "west", 1, 3)

-- Janitor picks up water-wetted mop at (4, 1) and wipes wrench A at (3, 1).
local mop_water = assert(t.target_at(janitor, 4, 1, "mop"), "water mop on (4, 1)")
local bucket_water = assert(t.target_at(janitor, 4, 1, "mop_bucket"), "water mop_bucket on (4, 1)")
t.click(janitor, 4, 1, mop_water)
t.run_ticks(2)
assert(t.hands(janitor).held == "mop", "janitor holds water mop")
local function contents_radium(id: SpecObservedTarget): number
    local c = t.contents(id)
    return if c ~= nil then (c.radium or 0.0) else 0.0
end

assert(contents_radium(mop_water) == 0.0, "water mop starts with zero radium")

t.messages(janitor)
t.click(janitor, 3, 1, (assert(t.target_at(janitor, 3, 1, "wrench"), "janitor sees wrench A")))
t.run_ticks(2)
assert(
    has_message(t.messages(janitor), "You wipe the contamination off wrench into the mop."),
    "water mop reports wiping wrench A"
)
local rad_water = contents_radium(mop_water)
assert(rad_water > 1e-5, "water mop absorbed washed radium from wrench A: " .. tostring(rad_water))

-- Wring water mop into water mop_bucket via primary click -> conserved into bucket.
t.click(janitor, 4, 1, bucket_water)
t.run_ticks(2)
assert(
    contents_radium(mop_water) < 1e-12,
    "wrung water mop emptied its radium"
)
local bucket_water_rad = contents_radium(bucket_water)
assert(
    math.abs(bucket_water_rad - rad_water) < 1e-9,
    "mop_bucket received exact conserved radium from water mop: mop="
        .. tostring(rad_water)
        .. " bucket="
        .. tostring(bucket_water_rad)
)
t.drop(janitor)
t.run_ticks(2)

-- Janitor picks up space_cleaner-wetted mop at (4, 3) and wipes wrench B at (3, 3).
local mop_cleaner = assert(t.target_at(janitor, 4, 3, "mop"), "cleaner mop on (4, 3)")
local bucket_cleaner = assert(t.target_at(janitor, 4, 3, "mop_bucket"), "cleaner mop_bucket on (4, 3)")
t.click(janitor, 4, 3, mop_cleaner)
t.run_ticks(2)
assert(t.hands(janitor).held == "mop", "janitor holds space_cleaner mop")
assert(contents_radium(mop_cleaner) == 0.0, "cleaner mop starts with zero radium")

t.messages(janitor)
t.click(janitor, 3, 3, (assert(t.target_at(janitor, 3, 3, "wrench"), "janitor sees wrench B")))
t.run_ticks(2)
assert(
    has_message(t.messages(janitor), "You wipe the contamination off wrench into the mop."),
    "space_cleaner mop reports wiping wrench B"
)
local rad_cleaner = contents_radium(mop_cleaner)
assert(
    rad_cleaner > rad_water,
    "space_cleaner mop must remove strictly more film than plain water mop: cleaner="
        .. tostring(rad_cleaner)
        .. " water="
        .. tostring(rad_water)
)
local ratio = rad_cleaner / rad_water
assert(
    math.abs(ratio - (0.95 / 0.80)) < 1e-3,
    "space_cleaner vs water wash ratio must match 0.95 / 0.80: got " .. tostring(ratio)
)

-- Wring space_cleaner mop into cleaner mop_bucket -> conserved into bucket.
t.click(janitor, 4, 3, bucket_cleaner)
t.run_ticks(2)
assert(
    contents_radium(mop_cleaner) < 1e-12,
    "wrung cleaner mop emptied its radium"
)
local bucket_cleaner_rad = contents_radium(bucket_cleaner)
assert(
    math.abs(bucket_cleaner_rad - rad_cleaner) < 1e-9,
    "mop_bucket received exact conserved radium from cleaner mop: mop="
        .. tostring(rad_cleaner)
        .. " bucket="
        .. tostring(bucket_cleaner_rad)
)

-- Total radium-chain moles conserve across the whole world.
local end_rad_mop = radium_chain_total()
assert(
    math.abs(end_rad_mop - start_rad_mop) < 1e-8,
    "mop decon must conserve radium-chain moles across whole world: start="
        .. tostring(start_rad_mop)
        .. " end="
        .. tostring(end_rad_mop)
)
assert(#t.script_errors() == 0, "mop decon bench finished with zero script errors")
