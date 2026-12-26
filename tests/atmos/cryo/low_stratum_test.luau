-- The cryo-hydrocarbon world's HCN snowfall starts on the highest unroofed
-- level (`cryo_air`) and cascades downward through open floors into the
-- methane-rich `lowland` basins (level -1 and below,
-- content/environments/cryo_hydrocarbon.luau).
--
-- Sight: the snow's extinction is 0.41 per m, so Koschmieder's 3.912 / 0.41
-- = 9.54 m caps an unroofed viewer at nine tiles (the engine's
-- docs/sim/sight-extinction.md). A crewman sees seven (`[view] radius` in
-- mod.toml), so the snow takes nothing from that: a crowbar seven tiles off is
-- in sight under a roof, on level 0 and down in a basin alike.
--
-- Fallout: 0.01 kg/m2/s in 10 s batches is 0.1 kg a tile a batch. The cap is
-- 1 cm of condensed matter, 0.01 m3 of HCN frost at 0.9 g/mL (the `hcn`
-- substance's solid): 9 kg, reached on the 90th batch, after which a batch
-- of capped tiles writes no `fallout_deposited` row.
local KG_PER_M2_S = 0.01
local INTERVAL_S = 10
local CAP_M = 0.01
local HCN_SOLID_KG_PER_M3 = 900
local HCN_KG_PER_MOL = 0.027025

local tile = assert(t.tile())
local FLOOR_M2 = tile.width_m * tile.depth_m
local BATCH_KG = KG_PER_M2_S * INTERVAL_S * FLOOR_M2
local CAP_KG = CAP_M * FLOOR_M2 * HCN_SOLID_KG_PER_M3
local BASIN_TILES = 39 -- the 13 x 3 level -1 below

local function seen(viewer: number, x: number): boolean
    for _, name in t.drawn_at(viewer, x, 1) do
        if name == "crowbar" then
            return true
        end
    end
    return false
end

-- An enclosed room on level 0 under a top-plane roof cap stays clear of snow.
t.world(
    [==[(
    name: "cryo roofed room",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(200.0)),
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [
        (
            rows: ["#############", "#...........#", "#############"],
            structures: [(1, 1, "player_spawn")],
            items: [(8, 1, "crowbar")],
        ),
    ],
    roof: [".............", ".............", "............."],
)]==],
    0,
    "free_build"
)
assert(t.environment().id == "cryo_hydrocarbon", "a 200 K map rolls the cryo-hydrocarbon world")
local indoors = t.join()
t.run_ticks(4)
assert(seen(indoors, 8), "under a roof cap the crowbar stays in sight")

-- Unroofed level 0 receives base HCN snowfall directly.
t.world(
    [==[(
    name: "cryo upland",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(200.0)),
    legend: { 'o': (composition: ()) },
    levels: [
        (
            rows: ["ooooooooooooo", "ooooooooooooo", "ooooooooooooo"],
            structures: [(1, 1, "player_spawn")],
            items: [(8, 1, "crowbar")],
        ),
    ],
)]==],
    0,
    "free_build"
)
local upland = t.join()
t.run_ticks(4)
assert(seen(upland, 8), "and in the snow on unroofed level 0")

-- Sample both sides of the open layer boundary before any body, air exchange
-- or snow can change the generated gas. At 200 K the HCN sublimation pressure
-- is about 0.208 kPa, slightly above the ambient 0.200 kPa.
local function generated_air(level: number, methane_kpa: number): ()
    local where = `{t.environment().id} level {level}`
    local kelvin = assert(t.room_temperature(6, 1, level))
    local kpa = assert(t.room_pressure(6, 1, level))
    assert(math.abs(kelvin - 200) < 0.01, `{where} starts at 200 K, got {kelvin}`)
    assert(math.abs(kpa - 150) < 0.01, `{where} starts at 150 kPa, got {kpa}`)
    local gas = assert(t.room_gas(6, 1, level))
    assert((gas.o2 or 0) == 0, `{where} has no oxygen`)
    local total = 0
    for _, moles in gas do
        total += moles
    end
    assert(total > 0, `{where} has gas`)
    local partials: { [string]: number } = { methane = methane_kpa, hcn = 0.2, n2 = 150 - methane_kpa - 0.2 }
    for name, expected in partials do
        local partial = kpa * (gas[name] or 0) / total
        assert(
            math.abs(partial - expected) < 0.0001 * expected,
            `{where} {name} at {partial} kPa vs {expected}`
        )
    end
end

-- Two exposed levels on a ship, with a deck under the lower air.
t.world(
    [==[(
    name: "cryo flight",
    needs: ["gravity"],
    levels_below_ground: 1,
    legend: {
        'o': (composition: ()),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
    },
    levels: [
        (rows: [".........", ".........", "........."], structures: [(1, 1, "player_spawn")]),
        (rows: ["ooooooooo", "ooooooooo", "ooooooooo"]),
    ],
)]==],
    0,
    "free_build",
    { environment = "cryo_hydrocarbon_aloft" }
)
generated_air(0, 7.5)
generated_air(-1, 15)

-- The low country: every column is carved one level down (`height: -1`), so
-- level -1 is blank outdoor ground on the sheet ice with level 0 open above.
-- Base snowfall starts at level 0 and cascades onto level -1.
t.world(
    [==[(
    name: "cryo basin",
    needs: ["gravity"],
    levels_below_ground: 1,
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(200.0)),
    legend: { 'o': (composition: ()) },
    ground: (legend: { 'v': (height: -1) }, rows: ["vvvvvvvvvvvvv", "vvvvvvvvvvvvv", "vvvvvvvvvvvvv"]),
    levels: [
        (
            rows: ["ooooooooooooo", "ooooooooooooo", "ooooooooooooo"],
            structures: [(1, 1, "player_spawn")],
            items: [(8, 1, "crowbar")],
        ),
        (rows: ["ooooooooooooo", "ooooooooooooo", "ooooooooooooo"]),
    ],
)]==],
    0,
    "free_build"
)
generated_air(0, 7.5)
generated_air(-1, 15)
local lowland = t.join()
t.run_ticks(4)
assert(seen(lowland, 8), "and in the snow that cascades into a basin")

local function deposits(): { SpecLedgerRow }
    return t.ledger_rows("fallout_deposited")
end

t.run_seconds(60)
local first = deposits()
assert(#first >= 5, "the snow falls every ten seconds, got " .. #first .. " batches in a minute")
local open_sky = assert(first[1].cells :: number)
assert(first[1].stratum == nil, "from base air cascading into the basin, got " .. tostring(first[1].stratum))
assert(open_sky == BASIN_TILES, "on every basin tile, got " .. open_sky)
local none_full = (first[1].capped :: number) == 0 and (first[1].refused :: number) == 0
assert(none_full, "none full yet, none refused")
local first_kg = first[1].kg :: number
local batch_kg = open_sky * BATCH_KG
assert(math.abs(first_kg - batch_kg) < 1e-6 * batch_kg, "0.1 kg a tile a batch: " .. first_kg)

local frost = assert(t.room_solid(6, 1, -1)).hcn or 0
assert(
    frost * HCN_KG_PER_MOL >= (#first - 1) * BATCH_KG,
    "the basin retains all but at most one batch as solid HCN"
)

-- Fifteen minutes fill a tile; a little more and every tile is capped.
t.run_seconds(960)
local filled = deposits()
local fallen = 0
for _, row in filled do
    fallen += row.kg :: number
    assert((row.refused :: number) == 0, "no batch is refused")
end
local per_tile = fallen / open_sky
assert(
    per_tile >= CAP_KG - 1e-6 and per_tile <= CAP_KG + BATCH_KG + 1e-6,
    "the frost piles to 1 cm, at most one batch over: " .. per_tile .. " kg against " .. CAP_KG
)

t.run_seconds(120)
local later = #deposits()
assert(later == #filled, "and then the snow lands nowhere: " .. #filled .. " then " .. later)
