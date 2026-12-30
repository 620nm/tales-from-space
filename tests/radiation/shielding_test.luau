-- Shielding physics spec for Tales from Space (P136.16):
--   1. AC 2: two equal shields square attenuation (`T_two == T_one^2`), and
--      heterogeneous shields compose identically in either order (`AB == BA`).
--   2. Strength ordering matches tgstation (`code/__DEFINES/radiation.dm:30-36`):
--      girder < window < wall < reinforced_wall < lead_wall (and lead_shutter),
--      while an open lead_shutter drops its attenuation to zero.
--   3. AC 4: flooding the space between a source and a person cuts their dose
--      by water's real areal mass (both gamma and fast neutrons).

local function build_corridor_map(mid_row: string, extra_structures: string): string
    local painted_parts: { string } = {}
    for x = 1, 5 do
        local ch = string.sub(mid_row, x + 1, x + 1)
        if ch == "." then
            painted_parts[#painted_parts + 1] = "(" .. tostring(x) .. ", 1, \"vac\")"
        end
    end
    local structures = if extra_structures ~= ""
        then "(1, 3, \"player_spawn\"), " .. extra_structures
        else "(1, 3, \"player_spawn\")"
    return [==[(
    name: "shielding corridor",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "rock")])),
        'W': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'R': (composition: (components: [(component: "station_base"), (component: "reinforced_wall")])),
        'L': (composition: (components: [(component: "station_base"), (component: "lead_wall")])),
        'p': (composition: (components: [(component: "station_base"), (component: "grille"), (component: "window_pane")])),
        'l': (composition: (components: [(component: "station_base"), (component: "grille"), (component: "lead_window_pane")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "]==] .. mid_row .. [==[",
                "#######",
                "#.....#",
                "#######",
            ],
            structures: []==] .. structures .. [==[],
            painted: []==] .. table.concat(painted_parts, ", ") .. [==[],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
        ".......",
    ],
    blends: {
        "vac": (rows: [], temperature_k: 4.0, amount: total),
    },
)]==]
end

local function read_kind_gy_s(target: SpecRadiationTarget, kind: string): number
    local reading = t.radiation_read(target)
    if reading == nil then
        error("expected radiation reading for kind " .. kind)
    end
    local entry = reading.by_kind[kind]
    if entry == nil then
        error("missing kind reading: " .. kind)
    end
    return entry.rate_gy_s
end

local function measure_gamma_corridor(mid_row: string, extra_structures: string): number
    t.world(build_corridor_map(mid_row, extra_structures), 0)
    t.join()
    t.tick()
    local refusal = t.radiation_set_source({ x = 1, y = 1 }, { gamma = 1000.0 })
    assert(refusal == nil, "setting gamma source failed: " .. tostring(refusal))
    t.radiation_step_pass(1.0)
    return read_kind_gy_s({ x = 5, y = 1 }, "gamma")
end

-- ---------------------------------------------------------------
-- 1. AC 2: TWO EQUAL SHIELDS SQUARE ATTENUATION; ORDER INVARIANCE.
-- ---------------------------------------------------------------
local r_bare = measure_gamma_corridor("#.....#", "")
local r_wall = measure_gamma_corridor("#..W..#", "")
local r_two_walls = measure_gamma_corridor("#.W.W.#", "")

assert(r_bare > 0.0, "bare corridor receives gamma dose rate")
local t_wall = r_wall / r_bare
local t_two_walls = r_two_walls / r_bare

-- A 2 cm steel wall (157 kg/m2) passes roughly a third (~39%) of 1 MeV gamma.
assert(
    t_wall > 0.30 and t_wall < 0.45,
    "expected steel wall gamma transmission near ~0.39, got " .. tostring(t_wall)
)
assert(
    math.abs(t_two_walls - t_wall * t_wall) < 1e-4,
    "two equal steel walls must square transmission: got "
        .. tostring(t_two_walls)
        .. ", expected "
        .. tostring(t_wall * t_wall)
)

local r_lead_pane = measure_gamma_corridor("#..l..#", "")
local r_wall_then_lead = measure_gamma_corridor("#.W.l.#", "")
local r_lead_then_wall = measure_gamma_corridor("#.l.W.#", "")
local t_lead_pane = r_lead_pane / r_bare

assert(
    math.abs(r_wall_then_lead - r_lead_then_wall) / r_wall_then_lead < 1e-5,
    "heterogeneous shields must attenuate identically in either order: AB="
        .. tostring(r_wall_then_lead)
        .. " vs BA="
        .. tostring(r_lead_then_wall)
)
assert(
    math.abs((r_wall_then_lead / r_bare) - t_wall * t_lead_pane) < 1e-4,
    "heterogeneous shield transmissions must multiply: got "
        .. tostring(r_wall_then_lead / r_bare)
        .. ", expected "
        .. tostring(t_wall * t_lead_pane)
)

-- ---------------------------------------------------------------
-- 2. STRENGTH ORDER: GIRDER < WINDOW < WALL < REINFORCED WALL < LEAD.
-- ---------------------------------------------------------------
local r_girder = measure_gamma_corridor("#.....#", "(3, 1, \"girder\")")
local r_window = measure_gamma_corridor("#.....#", "(3, 1, \"window\", { \"dir\": \"west\" })")
local r_window_pane = measure_gamma_corridor("#..p..#", "")
local r_reinforced_wall = measure_gamma_corridor("#..R..#", "")
local r_lead_wall = measure_gamma_corridor("#..L..#", "")
local r_lead_shutter_closed = measure_gamma_corridor("#.....#", "(3, 1, \"lead_shutter\")")
local r_lead_shutter_open = measure_gamma_corridor(
    "#.....#",
    "(3, 1, \"lead_shutter\", { \"open\": true })"
)

assert(
    r_bare > r_girder,
    "girder must attenuate below bare: girder=" .. tostring(r_girder) .. " bare=" .. tostring(r_bare)
)
assert(
    r_girder > r_window,
    "window must beat girder: window=" .. tostring(r_window) .. " girder=" .. tostring(r_girder)
)
assert(
    r_window > r_window_pane,
    "full-tile glazed pane must beat directional window: pane="
        .. tostring(r_window_pane)
        .. " dir="
        .. tostring(r_window)
)
assert(
    r_window_pane > r_wall,
    "wall must beat window: wall=" .. tostring(r_wall) .. " window_pane=" .. tostring(r_window_pane)
)
assert(
    r_wall > r_reinforced_wall,
    "reinforced wall must beat wall: rwall="
        .. tostring(r_reinforced_wall)
        .. " wall="
        .. tostring(r_wall)
)
assert(
    r_reinforced_wall > r_lead_wall and r_lead_wall > 0.0,
    "lead wall must beat reinforced wall: lead="
        .. tostring(r_lead_wall)
        .. " rwall="
        .. tostring(r_reinforced_wall)
)
assert(
    r_reinforced_wall > r_lead_shutter_closed and r_lead_shutter_closed > 0.0,
    "closed lead shutter must beat reinforced wall: shutter="
        .. tostring(r_lead_shutter_closed)
        .. " rwall="
        .. tostring(r_reinforced_wall)
)
assert(
    math.abs(r_lead_shutter_open - r_bare) / r_bare < 1e-5,
    "open lead shutter must contribute zero shielding: open="
        .. tostring(r_lead_shutter_open)
        .. " bare="
        .. tostring(r_bare)
)

-- ---------------------------------------------------------------
-- 3. AC 4: FLOODING SPACE BETWEEN SOURCE AND PERSON CUTS DOSE BY WATER MASS.
--
-- Two identical rooms with a sealed 2-tile window tank between source (1, 1)
-- and a standing crewmember at (4, 1). Flooding each tank tile with 300 kg of
-- liquid water (16652.789 mol in a 3 m3 tile -> 100 kg/m3 average density)
-- puts 200 kg/m2 of water across the 2 m path, cutting 1 MeV gamma by
-- exp(-0.007072 * 200) ~= 0.243 and fast neutrons even harder.
-- ---------------------------------------------------------------
local function measure_tank_person(blend_name: string): (number, number, number?)
    t.world(
        [==[(
    name: "water shielding tank",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "######",
            ],
            structures: [
                (2, 1, "window", { "dir": "west" }),
                (3, 1, "window", { "dir": "east" }),
                (4, 1, "player_spawn"),
            ],
            painted: [
                (2, 1, "]==] .. blend_name .. [==["),
                (3, 1, "]==] .. blend_name .. [==["),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
    blends: {
        "dry": (rows: [("o2", 26.19), ("n2", 98.53)], temperature_k: 293.15, amount: total),
        "flood": (rows: [("water:liquid", 16652.789), ("o2", 26.19), ("n2", 98.53)], temperature_k: 293.15, amount: total),
    },
)]==],
        0
    )
    local p = t.join()
    t.tick()
    local refusal = t.radiation_set_source({ x = 1, y = 1 }, { gamma = 1000.0, neutron = 1000.0 })
    assert(refusal == nil, "setting tank source failed: " .. tostring(refusal))
    t.radiation_step_pass(1.0)
    local gamma_gy_s = read_kind_gy_s(p, "gamma")
    local neutron_gy_s = read_kind_gy_s(p, "neutron")
    local body_dose = t.radiation_body_dose(p)
    local body_sv_s: number? = if body_dose ~= nil then body_dose.rate_sv_s else nil
    return gamma_gy_s, neutron_gy_s, body_sv_s
end

local dry_gamma, dry_neutron, dry_body_sv = measure_tank_person("dry")
local wet_gamma, wet_neutron, wet_body_sv = measure_tank_person("flood")

assert(dry_gamma > 0.0 and dry_neutron > 0.0, "dry tank exposes person to gamma and neutron")
local gamma_ratio = wet_gamma / dry_gamma
local neutron_ratio = wet_neutron / dry_neutron
local expected_water_gamma = math.exp(-0.007072 * 200.0)

assert(
    math.abs(gamma_ratio - expected_water_gamma) < 0.02,
    "200 kg/m2 of water must cut gamma by exp(-mu*sigma) ~= "
        .. tostring(expected_water_gamma)
        .. ", got "
        .. tostring(gamma_ratio)
)
assert(
    neutron_ratio < gamma_ratio and neutron_ratio > 0.05 and neutron_ratio < 0.25,
    "200 kg/m2 of hydrogenous water must cut fast neutrons harder than gamma: neutron="
        .. tostring(neutron_ratio)
        .. " gamma="
        .. tostring(gamma_ratio)
)
if dry_body_sv ~= nil and wet_body_sv ~= nil then
    assert(
        wet_body_sv < dry_body_sv * 0.30,
        "flooded water tank must cut body dose rate substantially: wet="
            .. tostring(wet_body_sv)
            .. " dry="
            .. tostring(dry_body_sv)
    )
end
