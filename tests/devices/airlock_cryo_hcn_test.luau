-- Departures-shaped airlock under pressurized, toxic and cryo atmospheres:
-- (1) High-pressure gas contaminated with lethal gaseous HCN (10 kPa) purges
--     every trace (0 mol HCN, 0 mol methane) before the interior leaf opens.
-- (2) Under cryo_hydrocarbon (150 kPa, 200 K cryo_air + outdoor HCN snowfall),
--     entry, exit, and re-entry all cycle cleanly without leaking cold gas or
--     HCN into the station.
-- (3) Persistent solid HCN snow on the chamber floor refuses to open the
--     interior leaf: the controller retries and faults with both leaves shut.
local airlock_cycle = require("@helpers/airlock_cycle")
local atmos_cell = require("@helpers/atmos_cell")

local CHAMBER = { { 5, 4 }, { 5, 5 }, { 5, 6 } }
local STATION = { { 3, 2 }, { 4, 2 }, { 5, 2 }, { 6, 2 } }

local function build_map(opts: {
    name: string,
    chamber_blend: string,
    chamber_south_blend: string?,
    extra_blends: string?,
    open_exterior: boolean,
}): string
    local south_blend = opts.chamber_south_blend or opts.chamber_blend
    local extra_b = opts.extra_blends or ""
    local ext_props = if opts.open_exterior
        then '{ "open": true, "bolted": true }'
        else '{ "open": false, "bolted": true }'
    return string.format(
        [==[(
    name: "%s",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(200.0)),
    legend: {
        ' ': (composition: ()),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
        ')': (composition: (components: [(component: "catwalk")])),
    },
    levels: [
        (
            rows: [
                "##############",
                "#.##########.#",
                "###...G.o#####",
                "#####.########",
                "#####.########",
                "#####.########",
                "#####.########",
                "#####.########",
                "    )))       ",
                "    )))       ",
            ],
            painted: [
                (3, 2, "breathable_air"), (4, 2, "breathable_air"),
                (5, 2, "breathable_air"), (6, 2, "breathable_air"),
                (7, 2, "breathable_air"), (8, 2, "breathable_air"),
                (5, 3, "breathable_air"),
                (5, 4, "%s"), (5, 5, "%s"), (5, 6, "%s"),
                (1, 1, "supply"), (12, 1, "vacuum"),
            ],
            structures: [
                (4, 2, "player_spawn"),
                (5, 4, "access_point", { "device_link_1": "network_card", "file.airlock_controller": true, "program.controller": "airlock_controller", "mount": "east" }),
                (5, 2, "airlock_button", { "mount": "north" }),
                (5, 6, "airlock_button", { "mount": "west" }),
                (5, 6, "utility_outlet_port"),
                (5, 8, "airlock_button", { "mount": "northwest" }),
                (5, 3, "airlock", { "bolted": true }),
                (5, 7, "airlock", %s),
                (5, 5, "bidirectional_vent", { "dir": "north" }),
                (1, 1, "passive_vent", { "channel": "l4", "pipe": "south" }),
                (12, 1, "passive_vent", { "channel": "l2", "pipe": "south" }),
                (7, 2, "apn"),
            ],
            links: [
                (5, 4, 5, 2), (5, 4, 5, 3), (5, 4, 5, 5),
                (5, 4, 5, 6), (5, 4, 5, 7), (5, 4, 5, 8),
            ],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 4, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 4, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 5, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 5, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 6, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 6, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 7, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 7, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 2, y: 2, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 4, y: 2, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 5, y: 2, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 5, y: 3, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 5, y: 4, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 12, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 11, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 10, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 9, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 8, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 7, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 6, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 5, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 5, y: 3, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 5, y: 4, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
            ],
            items: [],
        ),
    ],
    roof: [
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
        "              ",
        "              ",
    ],
    blends: {
        "vacuum": (temperature_k: 293.15, amount: per_m3),
        "breathable_air": (rows: [("o2", 8.730437114532117), ("n2", 32.84307295466844)], temperature_k: 293.15, amount: per_m3),
        "supply": (rows: [("o2", 1200.0), ("n2", 4500.0)], temperature_k: 293.15, amount: per_m3),%s
    },
)]==],
        opts.name,
        opts.chamber_blend,
        opts.chamber_blend,
        south_blend,
        ext_props,
        extra_b
    )
end

local function assert_clean_tiles(tiles: { { number } }, label: string): ()
    for _, tile in tiles do
        local x, y = tile[1], tile[2]
        local gas = assert(t.room_gas(x, y))
        local hcn = gas.hcn or 0
        local methane = gas.methane or 0
        assert((assert(t.room_solid(x, y)).hcn or 0) == 0, label .. " still holds HCN snow")
        assert((assert(t.room_liquid(x, y)).hcn or 0) == 0, label .. " still holds liquid HCN")
        assert(hcn == 0, label .. " (" .. x .. "," .. y .. ") still holds HCN: " .. tostring(hcn))
        assert(
            methane == 0,
            label .. " (" .. x .. "," .. y .. ") still holds methane: " .. tostring(methane)
        )
        local kpa = assert(t.room_pressure(x, y))
        assert(kpa >= 95, label .. " (" .. x .. "," .. y .. ") low pressure: " .. tostring(kpa))
        local temp = assert(t.room_temperature(x, y))
        assert(temp >= 253.15, label .. " (" .. x .. "," .. y .. ") too cold: " .. tostring(temp))
    end
end

local function check_opening(): ()
    local north = assert(t.door_at(5, 3))
    if north.open or north.moving then
        local south = assert(t.door_at(5, 7))
        assert(not south.open and south.latches.bolted, "exterior stays bolted while home opens")
        assert_clean_tiles(CHAMBER, "entry-opening")
    end
end

local function enter(crew: number): ()
    local since = airlock_cycle.mark()
    local watches_before = airlock_cycle.watches()
    t.click(crew, 5, 2, assert(t.target_at(crew, 5, 2, "airlock_button")))
    t.run_ticks(2)
    airlock_cycle.until_door(5, true, crew, since, check_opening, 2, 3)
    assert(airlock_cycle.watches() >= watches_before + 2, "inward cycle ran both purge and fill watches")
end

-- 1. Pressurized chamber full of 150 kPa nitrogen/methane + 10 kPa gaseous HCN.
-- Entry must purge every molecule of HCN before filling and opening home.
t.set_round_flag("lunatic/tfs:breathing", false)
t.world(
    build_map({
        name = "Toxic HCN Gas Airlock",
        chamber_blend = "toxic_hcn",
        extra_blends = '\n        "toxic_hcn": (rows: [("n2", 52.0), ("methane:gas", 3.2), ("hcn:gas", 4.3)], temperature_k: 280.0, amount: per_m3),',
        open_exterior = false,
    }),
    0,
    "free_build"
)
local crew = t.join()
t.run_seconds(1.0)
assert(
    (assert(t.room_gas(5, 5)).hcn or 0) > 1.0,
    "chamber starts laden with lethal gaseous HCN"
)
assert(t.hazard_level(5, 5) == "deadly", "HCN chamber reads deadly before purge")

enter(crew)
assert(t.hazard_level(5, 5) == "none", "vent reads calm after HCN purge")
assert_clean_tiles(CHAMBER, "toxic-entry-chamber")
assert_clean_tiles(STATION, "toxic-entry-station")

-- 2. Full cryo_hydrocarbon round trip: 150 kPa 200 K cryo_air + outdoor HCN snow.
-- Entry -> exit -> re-entry must keep the station warm and completely HCN-free.
-- The roofed chamber starts with the same gas as the unpainted outdoor tiles.
local CRYO_START_BLEND = string.format(
    '\n        "cryo_start": (rows: [("n2", %.15f), ("methane:gas", %.15f), ("hcn:gas", %.15f)], temperature_k: 200.0, amount: per_m3),',
    atmos_cell.density_mol_per_m3(142300, 200),
    atmos_cell.density_mol_per_m3(7500, 200),
    atmos_cell.density_mol_per_m3(200, 200)
)

t.world(
    build_map({
        name = "Cryo Departures Airlock",
        chamber_blend = "cryo_start",
        extra_blends = CRYO_START_BLEND,
        open_exterior = true,
    }),
    0,
    "free_build"
)
assert(t.environment().id == "cryo_hydrocarbon", "200 K terrestrial map rolls cryo_hydrocarbon")
crew = t.join()
local ambient_hcn = atmos_cell.cell_moles(atmos_cell.density_mol_per_m3(200, 200))
local outside = assert(t.room_gas(1, 8))
assert(math.abs((outside.hcn or 0) - ambient_hcn) < ambient_hcn * 0.01, "sky carries 0.2 kPa HCN")
assert((assert(t.room_solid(1, 8)).hcn or 0) == 0, "no snow before the first batch")
t.run_seconds(15.0)
assert((assert(t.room_solid(1, 8)).hcn or 0) > 0, "HCN snow has fallen outside")
assert((assert(t.room_gas(5, 5)).hcn or 0) > 0, "open chamber holds gaseous HCN")
assert(
    (assert(t.room_pressure(5, 5))) >= 145,
    "open chamber sits at ~150 kPa cryo_air before first entry"
)
assert(t.hazard_level(5, 5) == "deadly", "200 K cryo_air reads deadly before purge")

-- Entry 1: purge 150 kPa 200 K cryo_air, fill warm air, open home.
enter(crew)
assert(assert(t.door_at(5, 7)).latches.bolted and not assert(t.door_at(5, 7)).open)
assert(t.hazard_level(5, 5) == "none", "chamber reads calm after cryo entry")
assert_clean_tiles(CHAMBER, "cryo-entry-1-chamber")
assert_clean_tiles(STATION, "cryo-entry-1-station")

-- Exit: close home, drain below 1 kPa, open exterior into 150 kPa cryo_air + HCN snow.
local since = airlock_cycle.mark()
t.click(crew, 5, 2, assert(t.target_at(crew, 5, 2, "airlock_button")))
t.run_ticks(2)
airlock_cycle.until_door(5, true, crew, since, nil, 2, 7)
assert(assert(t.door_at(5, 3)).latches.bolted and not assert(t.door_at(5, 3)).open)
assert((airlock_cycle.pressure() or 99) < 1, "exit drained below 1 kPa before opening exterior")

-- Let the actual outdoor air flood the evacuated chamber.
t.run_seconds(4.0)
assert((assert(t.room_pressure(5, 5))) >= 120, "outdoor atmosphere refills the open chamber")
local refill = assert(t.room_gas(5, 5))
assert((refill.hcn or 0) > 0 and (refill.methane or 0) > 0, "outdoor air brings HCN and methane back")
assert_clean_tiles(STATION, "cryo-exit-station")

-- Entry 2: purge all cryo_air and HCN again, fill, and open home cleanly.
enter(crew)
assert(t.hazard_level(5, 5) == "none", "chamber reads calm after second cryo entry")
assert_clean_tiles(CHAMBER, "cryo-entry-2-chamber")
assert_clean_tiles(STATION, "cryo-entry-2-station")

-- 3. Persistent solid HCN snow inside the chamber must NEVER open home:
-- retries purge/fill and faults with both leaves bolted shut.
t.world(
    build_map({
        name = "HCN Snow Refuse Airlock",
        chamber_blend = "cryo_start",
        chamber_south_blend = "hcn_frost",
        extra_blends = CRYO_START_BLEND
            .. '\n        "hcn_frost": (rows: [("hcn:solid", 100.0)], temperature_k: 200.0, amount: per_m3),',
        open_exterior = true,
    }),
    0,
    "free_build"
)
crew = t.join()
t.run_seconds(2.0)
assert((assert(t.room_solid(5, 6)).hcn or 0) > 0, "solid HCN remains inside before purge")
local function latest_controller_status(since_rows: number): string?
    local rows = t.ledger_rows("entity_field_set")
    local last: string? = nil
    for i = since_rows + 1, #rows do
        local row = rows[i]
        if row.key == "lunatic/tfs:controller_status" then
            last = tostring(row.value)
        end
    end
    return last
end

-- access_point.luau defines controller_status enum as:
-- 0=idle, 1=working, 2=denied, 3=fault, 4=failsafe, 5=unprogrammed.
local STATUS_FAULT = "enum#3"
local status_mark = #t.ledger_rows("entity_field_set")
local snow_watches_before = airlock_cycle.watches()
t.click(crew, 5, 2, assert(t.target_at(crew, 5, 2, "airlock_button")))

local faulted = false
for _ = 1, 240 do
    local north = assert(t.door_at(5, 3))
    assert(
        not north.open and not north.moving,
        "interior leaf must never open while HCN snow remains in the chamber"
    )
    if latest_controller_status(status_mark) == STATUS_FAULT then
        faulted = true
        break
    end
    t.run_seconds(0.25)
end
assert(
    faulted,
    "controller faults rather than opening onto persistent HCN snow (last status: "
        .. tostring(latest_controller_status(status_mark))
        .. ")"
)
assert(
    airlock_cycle.watches() > snow_watches_before,
    "controller attempted at least one purge watch before faulting"
)
assert((assert(t.room_solid(5, 6)).hcn or 0) > 0, "frost still contaminates the chamber at fault")
local north_end = assert(t.door_at(5, 3))
local south_end = assert(t.door_at(5, 7))
assert(not north_end.open and north_end.latches.bolted, "interior stays bolted shut on fault")
assert(not south_end.open and south_end.latches.bolted, "exterior stays bolted shut on fault")
assert_clean_tiles(STATION, "hcn-snow-fault-station")
