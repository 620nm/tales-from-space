-- Radiation protection gear, portable lead box, and shelter locker spec (P136.18):
--   1. `rad_suit` alone, `rad_hood` alone, and both together yield 3 strictly
--      decreasing distinct body doses below bare exposure, matching `part_tree.luau`
--      slot shares (`suit = 0.70`, `headwear = 0.20`), while holding a suit
--      unequipped yields zero protection.
--   2. `eva_suit`, `hea_suit`, and `hea_suit + hea_helmet` reduce external gamma
--      dose by honest real-mass shielding in strictly increasing order
--      (`bare > eva_suit > hea_suit > hea_suit + hea_helmet > rad_suit`), and
--      `eva_suit` stops beta completely over its 70% suit share in vacuum.
--   3. `lead_box` cuts outside gamma from a stored radium sample to < 2% and
--      stops alpha/beta completely when shut; opening its lid (`lead_box_open`)
--      restores outside gamma until closed again.
--   4. `rad_locker` ships stocked with `rad_suit`, `rad_hood`, and `lead_box`,
--      and shields both a shut-in occupant and a stored radioactive source far
--      better closed than open.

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

local function kind_gy_s(reading: SpecRadiationRead, kind: string): number
    local entry = reading.by_kind[kind]
    if entry == nil then
        return 0.0
    end
    return entry.rate_gy_s
end

local function assert_near(got: number, want: number, tol: number, label: string): ()
    if math.abs(got - want) > tol then
        error(
            label
                .. ": got "
                .. tostring(got)
                .. ", wanted "
                .. tostring(want)
                .. " (+/- "
                .. tostring(tol)
                .. ")"
        )
    end
end

local function assert_rel(got: number, want: number, rel: number, label: string): ()
    assert_near(got, want, math.abs(want) * rel, label)
end

local function has_string(list: { string }, wanted: string): boolean
    for _, item in list do
        if item == wanted then
            return true
        end
    end
    return false
end

local function pickup_and_equip(player: number, x: number, y: number, proto: string): ()
    local target = assert(t.target_at(player, x, y, proto), "expected " .. proto .. " at tile")
    t.click(player, x, y, target)
    t.run_ticks(2)
    assert(t.hands(player).held == proto, "expected " .. proto .. " in hand")
    t.equip(player)
    t.run_ticks(2)
end

-- ---------------------------------------------------------------------------
-- 1. RADIATION SUIT & HOOD: BARE > HOOD > SUIT > SUIT + HOOD (3 DISTINCT DOSES).
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "rad suit bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [(1, 1, "rad_suit"), (1, 1, "rad_hood")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    0
)
local p1 = t.join()
t.run_ticks(3)
assert(t.worn(p1).suit == nil and t.worn(p1).headwear == nil, "fresh crewman wears no suit or hood")

local set_err = t.radiation_set_source({ x = 3, y = 1 }, { gamma = 100.0 })
assert(set_err == nil, "setting gamma source failed: " .. tostring(set_err))

-- Bare baseline.
t.radiation_step_pass(1.0)
local d_bare = require_body_dose(p1, "bare").rate_sv_s
assert(d_bare > 1e-4, "bare body receives measurable gamma dose rate: " .. tostring(d_bare))

-- Hood alone (`headwear` share = 0.20).
pickup_and_equip(p1, 1, 1, "rad_hood")
assert(t.worn(p1).headwear == "rad_hood" and t.worn(p1).suit == nil, "rad_hood equipped alone")
t.radiation_step_pass(1.0)
local d_hood = require_body_dose(p1, "rad_hood alone").rate_sv_s

-- Suit + hood together (`suit` 0.70 + `headwear` 0.20 = 0.90 covered).
pickup_and_equip(p1, 1, 1, "rad_suit")
assert(t.worn(p1).suit == "rad_suit" and t.worn(p1).headwear == "rad_hood", "both suit and hood worn")
t.radiation_step_pass(1.0)
local d_both = require_body_dose(p1, "rad_suit + rad_hood").rate_sv_s

-- Suit alone (`suit` share = 0.70): remove hood and drop it.
t.unequip(p1, "headwear")
t.run_ticks(2)
t.drop(p1)
t.run_ticks(2)
assert(t.worn(p1).suit == "rad_suit" and t.worn(p1).headwear == nil, "rad_suit equipped alone")
t.radiation_step_pass(1.0)
local d_suit = require_body_dose(p1, "rad_suit alone").rate_sv_s

-- Holding the suit in hand (unequipped) grants zero shielding.
t.unequip(p1, "suit")
t.run_ticks(2)
assert(t.hands(p1).held == "rad_suit" and t.worn(p1).suit == nil, "rad_suit moved to hand")
t.radiation_step_pass(1.0)
local d_held = require_body_dose(p1, "held rad_suit").rate_sv_s
assert_rel(d_held, d_bare, 1e-4, "unequipped suit in hand provides zero shielding")

-- Exact attenuation law and strict ordering: bare > hood > suit > both > 0.
local tau_rad_gamma = 0.007102 * 11.3 + 0.006750 * 2.5 + 0.007268 * 2.0
local t_rad_local = math.exp(-tau_rad_gamma) * 0.12
assert_rel(d_hood / d_bare, 0.80 + 0.20 * t_rad_local, 0.02, "rad_hood ratio matches 0.20 headwear share")
assert_rel(d_suit / d_bare, 0.30 + 0.70 * t_rad_local, 0.02, "rad_suit ratio matches 0.70 suit share")
assert_rel(d_both / d_bare, 0.10 + 0.90 * t_rad_local, 0.02, "rad_suit + rad_hood ratio matches 0.90 share")

assert(d_bare > d_hood, "hood alone reduces dose below bare")
assert(d_hood > d_suit, "suit alone reduces dose further than hood alone")
assert(d_suit > d_both and d_both > 0.0, "suit + hood reduces dose further than suit alone without hitting zero")
assert(#t.script_errors() == 0, "no script errors in rad_suit/rad_hood bench")

-- ---------------------------------------------------------------------------
-- 2. EVA SUIT, HEA SUIT & HEA HELMET: HONEST REAL-MASS SHIELDING LADDER.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "eva and hea shielding bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [(1, 1, "eva_suit"), (2, 1, "hea_suit"), (2, 1, "hea_helmet")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    0
)
local p2 = t.join()
t.run_ticks(3)
assert(t.radiation_set_source({ x = 3, y = 1 }, { gamma = 100.0 }) == nil, "gamma source set")

t.radiation_step_pass(1.0)
local d_gear_bare = require_body_dose(p2, "gear bare").rate_sv_s

pickup_and_equip(p2, 1, 1, "eva_suit")
assert(t.worn(p2).suit == "eva_suit", "eva_suit equipped")
t.radiation_step_pass(1.0)
local d_eva = require_body_dose(p2, "eva_suit").rate_sv_s

t.unequip(p2, "suit")
t.run_ticks(2)
t.drop(p2)
t.run_ticks(2)

pickup_and_equip(p2, 2, 1, "hea_suit")
assert(t.worn(p2).suit == "hea_suit", "hea_suit equipped")
t.radiation_step_pass(1.0)
local d_hea = require_body_dose(p2, "hea_suit").rate_sv_s

pickup_and_equip(p2, 2, 1, "hea_helmet")
assert(t.worn(p2).headwear == "hea_helmet", "hea_helmet equipped")
t.radiation_step_pass(1.0)
local d_hea_full = require_body_dose(p2, "hea_suit + hea_helmet").rate_sv_s

local tau_eva_gamma = 0.006750 * 2.0 + 0.007268 * 3.0 + 0.006146 * 2.0
local tau_hea_gamma = 0.005892 * 18.0 + 0.007268 * 5.0 + 0.006750 * 3.0
local tau_helm_gamma = 0.005892 * 12.0 + 0.007268 * 6.0

assert_rel(d_eva / d_gear_bare, 0.30 + 0.70 * math.exp(-tau_eva_gamma), 0.01, "eva_suit gamma mass ratio")
assert_rel(d_hea / d_gear_bare, 0.30 + 0.70 * math.exp(-tau_hea_gamma), 0.01, "hea_suit gamma mass ratio")
assert_rel(
    d_hea_full / d_gear_bare,
    0.10 + 0.70 * math.exp(-tau_hea_gamma) + 0.20 * math.exp(-tau_helm_gamma),
    0.01,
    "hea_suit + hea_helmet gamma mass ratio"
)
assert(d_gear_bare > d_eva, "eva_suit cuts gamma dose below bare")
assert(d_eva > d_hea, "hea_suit shields gamma harder than eva_suit")
assert(d_hea > d_hea_full, "hea_helmet adds head shielding atop hea_suit")
assert(d_hea_full / d_gear_bare > d_suit / d_bare, "rad_suit beats HEA suite against gamma")
assert(#t.script_errors() == 0, "no script errors in EVA/HEA gamma bench")

-- Vacuum beta check: `eva_suit` stops beta completely over its 70% suit share.
t.world(
    [==[(
    name: "eva beta bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "vac": (rows: [], temperature_k: 293.15, amount: total),
    },
    levels: [
        (
            rows: [
                "#####",
                "#...#",
                "#####",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [(1, 1, "eva_suit")],
            painted: [(1, 1, "vac"), (2, 1, "vac"), (3, 1, "vac")],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
    ],
)]==],
    0
)
t.set_round_flag("lunatic/tfs:breathing", false)
local p_beta = t.join()
t.run_ticks(2)
assert(t.radiation_set_source({ x = 3, y = 1 }, { beta = 100.0 }) == nil, "beta source set")
t.radiation_step_pass(1.0)
local d_beta_bare = require_body_dose(p_beta, "beta bare").rate_sv_s
assert(d_beta_bare > 1e-3, "bare body receives beta dose in vacuum")

pickup_and_equip(p_beta, 1, 1, "eva_suit")
t.radiation_step_pass(1.0)
local d_beta_eva = require_body_dose(p_beta, "beta eva").rate_sv_s
assert_rel(d_beta_eva / d_beta_bare, 0.30, 0.01, "eva_suit stops 100% of beta across its 0.70 suit share")

-- ---------------------------------------------------------------------------
-- 3. PORTABLE LEAD BOX: RADIUM SAMPLE < 2% GAMMA, LID OPEN/CLOSE, 0 ALPHA/BETA.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "lead box radium bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "ra_10g": (
            rows: [("radium", 0.04424778761061947)],
            temperature_k: 293.15,
            amount: total,
        ),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#....#",
                "######",
            ],
            structures: [(2, 2, "player_spawn")],
            items: [
                (2, 1, "bottle", { "blend": "ra_10g" }),
                (3, 2, "lead_box"),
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
    0
)
local p3 = t.join()
t.run_ticks(3)
t.radiation_step_pass(1.0)

local bare_ra_read = require_read({ x = 1, y = 1 }, "bare 10 g radium bottle at 1 m")
local bare_ra_gamma = kind_gy_s(bare_ra_read, "gamma")
assert(bare_ra_gamma > 1e-5, "bare 10 g radium bottle emits strong gamma at 1 m: " .. tostring(bare_ra_gamma))

local box_info = assert(t.item_at(3, 2, "lead_box"), "lead_box lies on (3, 2)")
assert(box_info.state == "closed" and box_info.sprite == "lead_box", "lead_box starts closed")

-- Pick up the radium bottle and stow it directly inside the floor lead_box.
local ra_bottle = assert(t.target_at(p3, 2, 1, "bottle"), "radium bottle observed")
local lead_box = assert(t.target_at(p3, 3, 2, "lead_box"), "lead_box observed")
t.click(p3, 2, 1, ra_bottle)
t.run_ticks(2)
assert(t.hands(p3).held == "bottle", "picked up radium bottle")
t.click(p3, 3, 2, lead_box)
t.run_ticks(2)
assert(t.hands(p3).held == nil, "radium bottle stowed into lead_box")

t.radiation_step_pass(1.0)
local boxed_closed = require_read({ x = 4, y = 2 }, "closed lead_box at 1 m")
local boxed_closed_gamma = kind_gy_s(boxed_closed, "gamma")
local expected_box_t = math.exp(-(0.007102 * 567.0 + 0.005995 * 24.0))

assert(boxed_closed_gamma > 0.0, "closed lead_box transmits small non-zero gamma")
assert(
    boxed_closed_gamma / bare_ra_gamma < 0.02,
    "closed lead_box must cut radium gamma to < 2%, got " .. tostring(boxed_closed_gamma / bare_ra_gamma)
)
assert_rel(boxed_closed_gamma / bare_ra_gamma, expected_box_t, 0.05, "lead_box gamma ratio matches 5 cm Pb + 3 mm steel")
assert_near(kind_gy_s(boxed_closed, "alpha"), 0.0, 1e-12, "lead_box stops alpha completely")
assert_near(kind_gy_s(boxed_closed, "beta"), 0.0, 1e-12, "lead_box stops beta completely")

-- Opening the lid flips sprite to `lead_box_open` and lifts shell attenuation.
t.use_item(p3, assert(t.target_at(p3, 3, 2, "lead_box")), "alt_primary")
t.run_ticks(2)
local box_open_info = assert(t.item_at(3, 2, "lead_box"), "lead_box remains at (3, 2)")
assert(box_open_info.state == "open" and box_open_info.sprite == "lead_box_open", "lid opens to lead_box_open")

t.radiation_step_pass(1.0)
local boxed_open = require_read({ x = 4, y = 2 }, "open lead_box at 1 m")
local boxed_open_gamma = kind_gy_s(boxed_open, "gamma")
assert(
    boxed_open_gamma > boxed_closed_gamma * 20.0,
    "opening lead_box lid restores outside gamma: open="
        .. tostring(boxed_open_gamma)
        .. " closed="
        .. tostring(boxed_closed_gamma)
)
assert_rel(boxed_open_gamma, bare_ra_gamma, 0.05, "open lead_box matches unshielded radium bottle at 1 m")

-- Closing the lid again restores `lead_box` sprite and full < 2% shielding.
t.use_item(p3, assert(t.target_at(p3, 3, 2, "lead_box")), "alt_primary")
t.run_ticks(2)
local box_shut_info = assert(t.item_at(3, 2, "lead_box"), "lead_box remains at (3, 2)")
assert(box_shut_info.state == "closed" and box_shut_info.sprite == "lead_box", "lid closes back to lead_box")

t.radiation_step_pass(1.0)
local boxed_reclosed_gamma = kind_gy_s(require_read({ x = 4, y = 2 }, "reclosed lead_box at 1 m"), "gamma")
assert_rel(boxed_reclosed_gamma, boxed_closed_gamma, 1e-4, "reclosing lid restores identical shielding")
assert(#t.script_errors() == 0, "no script errors in lead_box radium bench")

-- Vacuum alpha + beta + gamma item stowed in closed `lead_box`: 0 alpha/beta, < 2% gamma.
t.world(
    [==[(
    name: "lead box vacuum alpha beta bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "vac": (rows: [], temperature_k: 293.15, amount: total),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#....#",
                "######",
            ],
            structures: [(2, 2, "player_spawn")],
            items: [(2, 1, "wrench"), (3, 2, "lead_box")],
            painted: [
                (1, 1, "vac"), (2, 1, "vac"), (3, 1, "vac"), (4, 1, "vac"),
                (1, 2, "vac"), (2, 2, "vac"), (3, 2, "vac"), (4, 2, "vac"),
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
    0
)
t.set_round_flag("lunatic/tfs:breathing", false)
local p_vac = t.join()
t.run_ticks(2)
local hot_item = assert(t.target_at(p_vac, 2, 1, "wrench"), "wrench sample observed")
assert(
    t.radiation_set_source(hot_item, { alpha = 100.0, beta = 100.0, gamma = 100.0 }) == nil,
    "multi-kind source attached to wrench"
)
t.radiation_step_pass(1.0)
local vac_bare = require_read({ x = 1, y = 1 }, "bare multi-kind item in vacuum")
assert(kind_gy_s(vac_bare, "alpha") > 0.0, "bare item emits alpha in vacuum")
assert(kind_gy_s(vac_bare, "beta") > 0.0, "bare item emits beta in vacuum")
assert(kind_gy_s(vac_bare, "gamma") > 0.0, "bare item emits gamma in vacuum")

t.click(p_vac, 2, 1, hot_item)
t.run_ticks(2)
t.click(p_vac, 3, 2, assert(t.target_at(p_vac, 3, 2, "lead_box")))
t.run_ticks(2)
assert(t.hands(p_vac).held == nil, "hot item stowed in lead_box")

t.radiation_step_pass(1.0)
local vac_boxed = require_read({ x = 4, y = 2 }, "boxed multi-kind item in vacuum")
assert_near(kind_gy_s(vac_boxed, "alpha"), 0.0, 1e-12, "closed lead_box stops vacuum alpha completely")
assert_near(kind_gy_s(vac_boxed, "beta"), 0.0, 1e-12, "closed lead_box stops vacuum beta completely")
assert_rel(
    kind_gy_s(vac_boxed, "gamma") / kind_gy_s(vac_bare, "gamma"),
    expected_box_t,
    0.02,
    "closed lead_box attenuates vacuum gamma to ~1.54%"
)

-- ---------------------------------------------------------------------------
-- 4. RADIATION LOCKER: STOCK, CLOSED VS OPEN OCCUPANT & CONTENTS SHIELDING.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "rad locker shelter bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#.....#",
                "#######",
            ],
            structures: [
                (4, 2, "player_spawn", { "jobs": "assistant" }),
                (5, 1, "player_spawn", { "jobs": "engineer" }),
                (4, 1, "rad_locker"),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    0
)
local helper = t.join("assistant")
local occupant = t.join("engineer")
t.run_ticks(3)

local shut_locker = assert(t.structure_at(4, 1), "rad_locker placed at (4, 1)")
assert(shut_locker.state == "closed" and shut_locker.sprite == "locker", "rad_locker starts closed")
assert(#t.items_at(4, 1) == 0, "closed rad_locker conceals stock")

-- Open locker and verify guaranteed protective stock.
local locker_target = assert(t.target_at(helper, 4, 1, "rad_locker"), "rad_locker observed by helper")
t.click(helper, 4, 1, locker_target)
t.run_ticks(2)
local open_locker = assert(t.structure_at(4, 1))
assert(open_locker.state == "open" and open_locker.sprite == "locker_open", "rad_locker opens cleanly")

local stock = t.items_at(4, 1)
assert(has_string(stock, "rad_suit"), "rad_locker stocks rad_suit")
assert(has_string(stock, "rad_hood"), "rad_locker stocks rad_hood")
assert(has_string(stock, "lead_box"), "rad_locker stocks lead_box")

-- Occupant steps onto the open locker tile under a gamma source at (1, 1).
t.move(occupant, "west")
t.run_seconds(0.5)
local ox, oy = t.pos(occupant)
assert(ox == 4 and oy == 1, "occupant walked into open rad_locker tile: " .. ox .. ", " .. oy)

assert(t.radiation_set_source({ x = 1, y = 1 }, { gamma = 100.0 }) == nil, "shelter gamma source set")
t.radiation_step_pass(1.0)
local d_open_occ = require_body_dose(occupant, "occupant in open rad_locker").rate_sv_s
assert(d_open_occ > 1e-4, "occupant in open locker takes substantial gamma dose")

-- Helper closes the locker around the standing occupant.
t.click(helper, 4, 1, assert(t.target_at(helper, 4, 1, "rad_locker")))
t.run_ticks(2)
assert(assert(t.structure_at(4, 1)).state == "closed", "rad_locker closes around occupant")
assert(#t.bodies_at(4, 1) == 0, "occupant is sealed inside closed rad_locker")

t.radiation_step_pass(1.0)
local d_closed_occ = require_body_dose(occupant, "occupant in closed rad_locker").rate_sv_s
local expected_locker_ratio = math.exp(
    -0.5 * (0.007102 * (567.0 - 85.0) + 0.005995 * (63.0 - 16.0))
)
assert(d_closed_occ > 0.0, "closed rad_locker still passes real-mass gamma tail")
assert(
    d_closed_occ < d_open_occ * 0.25,
    "closed rad_locker must cut occupant dose sharply below open: closed="
        .. tostring(d_closed_occ)
        .. " open="
        .. tostring(d_open_occ)
)
assert_rel(d_closed_occ / d_open_occ, expected_locker_ratio, 0.03, "closed/open occupant ratio matches lead wall delta")
assert(#t.script_errors() == 0, "no script errors in rad_locker occupant bench")

-- Contents shielding: radioactive radium bottle shut inside `rad_locker` vs open.
t.world(
    [==[(
    name: "rad locker contents bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "ra_10g": (
            rows: [("radium", 0.04424778761061947)],
            temperature_k: 293.15,
            amount: total,
        ),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#....#",
                "######",
            ],
            structures: [
                (1, 2, "player_spawn"),
                (2, 1, "rad_locker"),
            ],
            items: [(1, 1, "bottle", { "blend": "ra_10g" })],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==],
    0
)
local p4 = t.join()
t.run_ticks(3)

-- Open the locker, set the radium bottle inside its open tile, measure outside at (4, 1).
local c_locker = assert(t.target_at(p4, 2, 1, "rad_locker"))
t.click(p4, 2, 1, c_locker)
t.run_ticks(2)
assert(assert(t.structure_at(2, 1)).state == "open", "contents locker opened")

t.click(p4, 1, 1, assert(t.target_at(p4, 1, 1, "bottle")))
t.run_ticks(2)
assert(t.hands(p4).held == "bottle", "picked up radium bottle for locker")
t.click(p4, 2, 1, assert(t.target_at(p4, 2, 1, "rad_locker")))
t.run_ticks(2)
assert(t.hands(p4).held == nil and has_string(t.items_at(2, 1), "bottle"), "placed radium bottle in open locker")

t.radiation_step_pass(1.0)
local open_contents_gamma = kind_gy_s(require_read({ x = 4, y = 1 }, "open rad_locker contents at 2 m"), "gamma")
assert(open_contents_gamma > 1e-6, "open rad_locker lets radium gamma reach 2 m sensor")

-- Close the locker over the radium bottle and measure at (4, 1) again.
t.click(p4, 2, 1, assert(t.target_at(p4, 2, 1, "rad_locker")))
t.run_ticks(2)
assert(assert(t.structure_at(2, 1)).state == "closed", "contents locker closed over radium bottle")
assert(#t.items_at(2, 1) == 0, "radium bottle gathered inside closed rad_locker")

t.radiation_step_pass(1.0)
local closed_contents_gamma = kind_gy_s(require_read({ x = 4, y = 1 }, "closed rad_locker contents at 2 m"), "gamma")
assert(closed_contents_gamma > 0.0, "closed rad_locker transmits small gamma tail")
assert(
    closed_contents_gamma < open_contents_gamma * 0.25,
    "closed rad_locker must shield stored radium far better than open: closed="
        .. tostring(closed_contents_gamma)
        .. " open="
        .. tostring(open_contents_gamma)
)
assert_rel(
    closed_contents_gamma / open_contents_gamma,
    expected_locker_ratio,
    0.03,
    "closed/open contents ratio matches 0.5-tile lead wall delta"
)
assert(#t.script_errors() == 0, "no script errors in rad_locker contents bench")
