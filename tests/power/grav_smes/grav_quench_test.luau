local bench = require("@helpers/grav_bench")
local power_window = require("@helpers/power_window")
local ui_controls = require("@helpers/ui_controls")

-- Gravity battery quench sequence (P135.17):
--   1. Full energy (50 MJ) + full helium (~1,000 L) warns for 8 s, ruptures
--      cold helium displacing room air, pulls inward briefly, blasts unclamped
--      at 18/37/39 proportion, breaches the innermost ring to space, leaves a
--      3x3 `grav_smes_wreck`, triggers a World Hold, emits `grav_quench.*`
--      events in order, and attributes `last_touched_by`.
--   2. Full energy (50 MJ) + little helium (~70 L) produces a decompression-
--      only blast (~10 tiles) far smaller than full helium and preserves facing.
--   3. Gas-only / dry overcharge (0 L liquid He) computes zero decompression
--      blast and discharges excess charge via pulsed Tesla arcs with no blast
--      and no wreck.
--   4. Cooling helium back below the quench limit during the 8 s warning
--      cancels the quench and leaves the battery intact.
--   5. Cutting power (blackout) does not directly quench; standby heating
--      warms helium past the limit and only then triggers the quench.
--   6. Gravity loss across the deck is observable BEFORE the blast fires.
--   7. Two batteries chain: the first quench damages and leaks the second
--      battery, which drains, warms past its limit, and quenches in turn.

local FIELD_LEAK_RATE = "lunatic/tfs:grav_smes.leak_rate_l_s"
local FIELD_TOUCHED = "lunatic/tfs:grav_smes.last_touched_by"
local FIELD_QUENCH_STATE = "lunatic/tfs:grav_quench.state"
local FIELD_LAST_EVENT = "lunatic/tfs:grav_quench.last_event"
local FIELD_EVENT_STAGE = "lunatic/tfs:grav_quench.event_stage"

local RADIO_WARNING = "lunatic/tfs:lib.grav_quench.warning_radio"
local RADIO_CANCELED = "lunatic/tfs:lib.grav_quench.canceled_radio"
local RADIO_BEGIN = "lunatic/tfs:lib.grav_quench.begin_radio"
local RADIO_ARCING = "lunatic/tfs:lib.grav_quench.arcing_radio"
local RADIO_ARCING_STOPPED = "lunatic/tfs:lib.grav_quench.arcing_stopped_radio"

local function must_structure(x: number, y: number): SpecStructureAt
    local found = t.structure_at(x, y)
    if found == nil then
        error("expected structure at (" .. tostring(x) .. ", " .. tostring(y) .. ")")
    end
    return found
end

local function must_store(x: number, y: number): SpecStore
    local found = t.store_at(x, y)
    if found == nil then
        error("expected store at (" .. tostring(x) .. ", " .. tostring(y) .. ")")
    end
    return found
end

local function must_target(p: number, x: number, y: number, selector: string): SpecObservedTarget
    local found = t.target_at(p, x, y, selector)
    if found == nil then
        error("expected target " .. selector .. " at (" .. tostring(x) .. ", " .. tostring(y) .. ")")
    end
    return found
end

local function field_number(entity: number, key: string): number
    local value = t.field(entity, key)
    if type(value) ~= "number" then
        error("expected numeric field " .. key .. ", got " .. tostring(value))
    end
    return value
end

local function field_string(entity: number, key: string): string
    local value = t.field(entity, key)
    if type(value) ~= "string" then
        error("expected string field " .. key .. ", got " .. tostring(value))
    end
    return value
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

local function assert_wreck_footprint(cx: number, cy: number, what: string): SpecStructureAt
    local center = must_structure(cx, cy)
    assert(center.id == "grav_smes_wreck", what .. ": center id=" .. center.id)
    for dy = -1, 1 do
        for dx = -1, 1 do
            local cell = must_structure(cx + dx, cy + dy)
            assert(
                cell.id == "grav_smes_wreck",
                what .. ": cell (" .. tostring(cx + dx) .. "," .. tostring(cy + dy) .. ")=" .. cell.id
            )
        end
    end
    return center
end

local function sum_room_helium(x1: number, y1: number, x2: number, y2: number): number
    local total = 0.0
    for y = y1, y2 do
        for x = x1, x2 do
            local gas = t.room_gas(x, y)
            if gas ~= nil then
                local gh = gas.helium
                if type(gh) == "number" then
                    total += gh
                end
            end
            local liq = t.room_liquid(x, y)
            if liq ~= nil then
                local lh = liq.helium
                if type(lh) == "number" then
                    total += lh
                end
            end
        end
    end
    return total
end

local function count_radio_key(want_key: string): number
    local count = 0
    for _, row in t.ledger_rows("SaidRadio") do
        if row.key == want_key then
            count += 1
        end
    end
    return count
end

local function has_inward_radial_force(): boolean
    for _, row in t.ledger_rows("radial_force") do
        if row.inward == true then
            return true
        end
    end
    return false
end

local function collect_stage_sequence(): { string }
    local stages: { string } = {}
    for _, row in t.ledger_rows("entity_field_set") do
        if row.key == FIELD_EVENT_STAGE and type(row.value) == "string" then
            stages[#stages + 1] = row.value
        end
    end
    return stages
end

local function parse_audit_boiled_l(summary: string): number
    local _, _, _, boiled_tenths = string.match(summary, "^([^|]+)|([^|]*)|([^|]+)|([^|]+)|")
    local n = tonumber(boiled_tenths)
    if n == nil then
        error("unable to parse boiled_l from audit summary: " .. summary)
    end
    return n / 10.0
end

-- Build a walled rectangular room (`w` x `h`) with optional tile overrides
-- keyed by `"x,y"` -> single legend character.
local function build_rect_rows(w: number, h: number, overrides: { [string]: string }?): (string, string)
    local map_rows: { string } = {}
    local roof_rows: { string } = {}
    local full_roof = '"' .. string.rep(".", w) .. '"'
    for y = 0, h - 1 do
        local chars = table.create(w, ".")
        for x = 0, w - 1 do
            if x == 0 or x == w - 1 or y == 0 or y == h - 1 then
                chars[x + 1] = "#"
            elseif overrides ~= nil then
                local ch = overrides[tostring(x) .. "," .. tostring(y)]
                if ch ~= nil then
                    chars[x + 1] = ch
                end
            end
        end
        map_rows[#map_rows + 1] = '"' .. table.concat(chars) .. '"'
        roof_rows[#roof_rows + 1] = full_roof
    end
    return table.concat(map_rows, ",\n"), table.concat(roof_rows, ",\n")
end

-- ---------------------------------------------------------------------------
-- 1. FULL ENERGY (50 MJ) + FULL HELIUM (~1,000 L):
--    8 s warning, cold helium rupture displacing air, inward tug, unclamped
--    18/37/39 blast, innermost ring breached to space, 3x3 wreck, World Hold,
--    `grav_quench.{warning,begin,done}` events, and `last_touched_by`.
-- ---------------------------------------------------------------------------
local full_overrides: { [string]: string } = {
    ["42,40"] = "R", -- d = 18 south: reinforced wall obliterated
    ["5,22"] = "#", -- d = 37 west: plain wall -> girder
    ["80,20"] = "#", -- d = 38.8 east: plain wall survives intact
    ["81,22"] = "G", -- d = 39 east: window pane shatters, grille survives
    ["82,20"] = "G", -- d = 40.8 east: outside light ring, window survives
}
local full_rows, full_roof = build_rect_rows(85, 45, full_overrides)
t.world(
    string.format(
        [==[(
    name: "gravity battery full quench bay",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
        'R': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "reinforced_wall")])),
        'G': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "grille"), (component: "window_pane")])),
    },
    blends: {
        "full_helium": (rows: [("helium", 31200.0)], temperature_k: 2.70, amount: total),
    },
    levels: [(
        rows: [
%s
        ],
        structures: [
            (40, 22, "player_spawn", { "jobs": "engineer" }),
            (42, 22, "grav_smes", "standby", { "blend": "full_helium" }),
        ],
    )],
    roof: [
%s
    ],
)]==],
        full_rows,
        full_roof
    ),
    7
)
local p1 = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

local body1 = must_store(42, 22).target
-- Touch the panel to record `last_touched_by` for quench attribution.
bench.open_panel(p1, 41, 22)
power_window.action(p1, "stop")
t.run_ticks(2)
local touched1 = field_string(body1, FIELD_TOUCHED)
assert(touched1 ~= "", "panel touch records non-empty last_touched_by")
t.ui_close(p1)
t.tick()

local pre_vent_temp = assert(t.room_temperature(42, 21), "sealed bay starts with room air")
assert(pre_vent_temp > 280.0, "bay opens warm before quench: " .. tostring(pre_vent_temp))

-- Charge to 50 MJ: self-heating warms past 2.7 K and starts the 8 s warning.
t.set_store_charge(42, 22, 1.0)
for _ = 1, 20 do
    t.run_seconds(0.5)
    if t.field(body1, FIELD_QUENCH_STATE) == "warning" then
        break
    end
end

assert(
    must_structure(42, 22).state == "standby_quench",
    "quench warning dresses battery in standby_quench: " .. tostring(must_structure(42, 22).state)
)
assert(t.field(body1, FIELD_QUENCH_STATE) == "warning", "quench state enters warning")
assert(count_radio_key(RADIO_WARNING) >= 1, "quench warning broadcasts on engineering radio")
assert(
    string.sub(field_string(body1, FIELD_LAST_EVENT), 1, 8 + #touched1 + 1)
        == "warning|" .. touched1 .. "|",
    "grav_quench.warning emitted with operator attribution"
)

-- Advance partway into the 8 s warning, then step finely to catch the 0.3 s rupture->detonate window.
t.run_seconds(4.5)
local saw_cold_rupture = false
for _ = 1, 70 do
    t.run_seconds(0.1)
    local cur = t.structure_at(42, 22)
    if cur == nil or cur.id ~= "grav_smes" then
        break
    end
    local vent_gas = t.room_gas(42, 21)
    local raw_he = if vent_gas ~= nil then vent_gas.helium else nil
    local he_here: number = if type(raw_he) == "number" then raw_he else 0.0
    if he_here > 1000.0 then
        local near_he = sum_room_helium(40, 19, 44, 23)
        local vent_k = t.room_temperature(42, 21) or 999.0
        local raw_n2 = if vent_gas ~= nil then vent_gas.n2 else nil
        local raw_o2 = if vent_gas ~= nil then vent_gas.o2 else nil
        local air_here: number = (if type(raw_n2) == "number" then raw_n2 else 0.0)
            + (if type(raw_o2) == "number" then raw_o2 else 0.0)
        assert(near_he > 10_000.0, "rupture dumps cryogenic helium into bay: " .. tostring(near_he))
        assert(vent_k < 180.0, "flashed helium chills vent tile sharply: " .. tostring(vent_k))
        assert(
            he_here > air_here * 5.0,
            "cold helium pushes out room air at vent: he="
                .. tostring(he_here)
                .. ", air="
                .. tostring(air_here)
        )
        saw_cold_rupture = true
        break
    end
end
assert(saw_cold_rupture, "observed cold helium rupture pushing out bay air before detonation")
assert(has_inward_radial_force(), "inward radial tug fires before outward quench shockwave")

-- Finish detonation (harness drains World Hold automatically).
t.run_seconds(2)

local wreck1 = assert_wreck_footprint(42, 22, "full quench leaves 3x3 grav_smes_wreck")
local full_blast = assert(t.blast_result(), "full quench records blast summary")
assert(full_blast.radius >= 39, "full quench reaches at least 39-tile outer ring: " .. tostring(full_blast.radius))
assert(full_blast.held == true, "full quench triggers a World Hold")
assert(
    full_blast.reason == "grav_quench:" .. touched1,
    "blast summary carries last_touched_by cause: " .. tostring(full_blast.reason)
)
assert(full_blast.turf_change_count > 100, "full quench opens innermost hull to space")

local hold_ledger = t.hold_events()
local hold_wire = t.hold_events(p1)
assert(#hold_ledger >= 2, "World Hold ledger records start and end: " .. tostring(#hold_ledger))
assert(
    hold_ledger[1].event == "world_hold_started"
        and hold_ledger[1].reason == "grav_quench:" .. touched1,
    "World Hold ledger attributes quench cause"
)
assert(#hold_wire >= 3, "client receives World Hold computing/applying/resuming stages")
local saw_notice = false
for _, ev in hold_wire do
    if ev.notice == "lunatic/tfs:ui.pause.calculating" then
        saw_notice = true
        break
    end
end
assert(saw_notice, "World Hold modal notice uses pack calculating key")

-- Verify 18 / 37 / 39 ring proportion outcomes.
local inner_tile = t.composition(60, 22)
assert(
    #inner_tile.components == 0 and inner_tile.resolved_substrate == "space",
    "d=18 innermost ring breaches plating down to bare space"
)
assert(not has_component(42, 40, "reinforced_wall"), "d=18 reinforced wall obliterated")
assert(t.structure_at(42, 40) == nil, "d=18 obliterated reinforced wall leaves no girder")
assert(not has_component(5, 22, "wall"), "d=37 heavy ring dismantles plain wall")
assert(must_structure(5, 22).id == "girder", "d=37 dismantled plain wall leaves a girder")
assert(has_component(80, 20, "wall"), "d=38.8 plain wall beyond heavy ring survives intact")
assert(not has_component(81, 22, "window_pane"), "d=39 light ring shatters plain window pane")
assert(has_component(81, 22, "grille"), "d=39 underlying grille survives light ring")
assert(has_component(82, 20, "window_pane"), "d=40.8 window beyond light ring survives intact")

-- Verify pack events `warning`, `begin`, `done` fired in order with operator attribution.
assert(count_radio_key(RADIO_BEGIN) >= 1, "quench begin broadcasts on engineering radio")
local stages1 = collect_stage_sequence()
assert(
    #stages1 >= 3 and stages1[1] == "1" and stages1[2] == "2" and stages1[3] == "3",
    "pack events grav_quench.{warning,begin,done} fire in order"
)
local done_summary1 = field_string(wreck1.entity, FIELD_LAST_EVENT)
assert(
    string.sub(done_summary1, 1, 5 + #touched1 + 1) == "done|" .. touched1 .. "|",
    "grav_quench.done records operator attribution on wreck: " .. done_summary1
)
local full_boiled_l = parse_audit_boiled_l(done_summary1)
assert(full_boiled_l > 900.0, "full helium quench boils > 900 L: " .. tostring(full_boiled_l))

-- ---------------------------------------------------------------------------
-- 2. FULL ENERGY (50 MJ) + LITTLE HELIUM (~50 L):
--    Measurably smaller outer ring than full helium; rotated wreck preserved.
-- ---------------------------------------------------------------------------
local low_he_rows, low_he_roof = build_rect_rows(67, 13, nil)
t.world(
    string.format(
        [==[(
    name: "gravity battery low-helium quench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "little_helium": (rows: [("helium", 2200.0)], temperature_k: 2.70, amount: total),
    },
    levels: [(
        rows: [
%s
        ],
        structures: [
            (30, 6, "player_spawn", { "jobs": "engineer" }),
            (33, 6, "grav_smes", "standby", { "dir": "east", "blend": "little_helium" }),
        ],
    )],
    roof: [
%s
    ],
)]==],
        low_he_rows,
        low_he_roof
    ),
    7
)
local _p2 = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

t.set_store_charge(33, 6, 1.0)
for _ = 1, 25 do
    t.run_seconds(2)
    local st = t.structure_at(33, 6)
    if st ~= nil and st.id == "grav_smes_wreck" then
        break
    end
end

local wreck2 = assert_wreck_footprint(33, 6, "low-helium quench leaves 3x3 wreck")
local low_he_blast = assert(t.blast_result(), "low-helium quench records blast summary")
assert(
    low_he_blast.radius < full_blast.radius - 20,
    "50 MJ + little helium decompression blast is far smaller than full helium: "
        .. tostring(low_he_blast.radius)
        .. " vs "
        .. tostring(full_blast.radius)
)
local low_boiled_l = parse_audit_boiled_l(field_string(wreck2.entity, FIELD_LAST_EVENT))
local expected_low_r = 39.0 * math.sqrt(low_boiled_l / 1000.0)
assert(
    math.abs(low_he_blast.radius - expected_low_r) <= 1.5,
    "low-helium decompression radius matches boiled liquid helium: "
        .. tostring(low_he_blast.radius)
        .. " vs "
        .. tostring(expected_low_r)
        .. " ("
        .. tostring(low_boiled_l)
        .. " L)"
)
assert(low_boiled_l < 150.0, "little helium boils far less than full bank: " .. tostring(low_boiled_l))

-- ---------------------------------------------------------------------------
-- 3. DECOMPRESSION-ONLY MATH & GAS-ONLY TESLA ARC DISCHARGE:
--    Pure tuning math scales solely with boiled liquid helium (0 L -> 0 blast);
--    in-world warm gas-only overcharge (0 L liquid He) enters `arcing` and
--    discharges excess charge via Tesla arcs with ZERO blast and NO wreck.
-- ---------------------------------------------------------------------------
local fizzle_rows, fizzle_roof = build_rect_rows(19, 19, nil)
t.world(
    string.format(
        [==[(
    name: "gravity battery gas-only arcing",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "warm_helium": (rows: [("helium", 2000.0)], temperature_k: 8.60, amount: total),
    },
    levels: [(
        rows: [
%s
        ],
        structures: [
            (1, 9, "player_spawn", { "jobs": "engineer" }),
            (9, 9, "grav_smes", "standby", { "blend": "warm_helium" }),
        ],
    )],
    roof: [
%s
    ],
)]==],
        fizzle_rows,
        fizzle_roof
    ),
    7
)
local _p3 = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

local tuning_mod = t.content_module("power/grav_battery_tuning")
local boilable_liters = tuning_mod.boilable_liters :: (number, number) -> number
local quench_radii =
    tuning_mod.quench_radii :: (number, number) -> { devastation: number, heavy: number, light: number }

local paid_1_2mj = boilable_liters(1_200_000.0, 1000.0)
assert(
    paid_1_2mj > 440.0 and paid_1_2mj < 500.0,
    "1.2 MJ boils only what it can pay for (< 500 L): " .. tostring(paid_1_2mj)
)
local radii_dry = quench_radii(50_000_000.0, 0.0)
assert(
    radii_dry.devastation == 0 and radii_dry.heavy == 0 and radii_dry.light == 0,
    "0 L boiled liquid gives zero decompression blast even at 50 MJ"
)
local radii_low_paid = quench_radii(1_200_000.0, paid_1_2mj)
local radii_full = quench_radii(50_000_000.0, 1000.0)
assert(
    radii_low_paid.light > 24.0 and radii_low_paid.light < radii_full.light * 0.75,
    "decompression-only 1.2 MJ cap scales as sqrt(boiled_L/1000): " .. tostring(radii_low_paid.light)
)
assert(
    quench_radii(50_000_000.0, 100.0).light == quench_radii(5_000_000.0, 100.0).light,
    "quench_radii depends only on boiled liquid liters"
)

local relief_vent_moles =
    tuning_mod.relief_vent_moles :: (number, number, number, number) -> number
assert(tuning_mod.AMBIENT_TEMP_K == 293.15, "ambient temp constant is 293.15 K")
assert(
    relief_vent_moles(293.15, 800.0, 500.0, 2.0) == 0.0,
    "trace helium in warm N2 below 1,200 kPa does not vent N2"
)
assert(
    relief_vent_moles(293.15, 1600.0, 500.0, 0.0) > 100.0,
    "overpressure > 1,200 kPa vents from total vessel gas moles"
)
assert(
    relief_vent_moles(5.0, 300.0, 600.0, 150.0) == (150.0 - 50.0) * 0.08,
    "helium boil-off below 1,200 kPa scales only with helium vapor moles"
)

-- Charge warm gas-only battery to 4.0 MJ and warm helium past 9.2 K Tc (1 MJ floor).
local store3 = must_store(9, 9)
local body3 = store3.target
local cap3 = store3.capacity_j
assert(cap3 > 5_000_000.0, "warm 8.6 K bank starts above 5 MJ: " .. tostring(cap3))
t.set_store_charge(9, 9, 4_000_000.0 / cap3)
t.tick()
assert(t.foul_vessel(9, 9, "helium", "gas", 45.0, 2500.0), "warm helium past Tc")

local saw_arcing = false
for _ = 1, 50 do
    t.run_seconds(0.2)
    local qstate = t.field(body3, FIELD_QUENCH_STATE)
    if qstate == "arcing" then
        saw_arcing = true
    elseif saw_arcing and qstate == "idle" then
        break
    end
end

assert(saw_arcing, "gas-only overcharged battery enters arcing discharge instead of quenching")
assert(must_structure(9, 9).id == "grav_smes", "gas-only arcing leaves battery intact (no wreck)")
assert(t.field(body3, FIELD_QUENCH_STATE) == "idle", "arcing returns cleanly to idle once drained")
assert(
    must_store(9, 9).charge_j <= 1_000_000.0 + 1.0,
    "arcing drains excess charge down to 1 MJ floor: " .. tostring(must_store(9, 9).charge_j)
)
assert(t.blast_result() == nil and #t.hold_events() == 0, "gas-only arcing fires ZERO blast and no World Hold")
assert(count_radio_key(RADIO_ARCING) >= 1, "gas-only arcing broadcasts arcing_radio")
assert(count_radio_key(RADIO_ARCING_STOPPED) >= 1, "arcing completion broadcasts arcing_stopped_radio")
assert(has_component(0, 9, "wall") and has_component(18, 9, "wall"), "bay perimeter intact after gas-only arcing")

-- ---------------------------------------------------------------------------
-- Helper: cryo bay with generator -> APN -> helium_cryocooler -> L3 -> grav_smes
-- ---------------------------------------------------------------------------
local function build_cryo_bay(moles: number, temp_k: number): number
    t.world(
        string.format(
            [==[(
    name: "gravity battery quench cryo bay",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    blends: {
        "cryo_he": (rows: [("helium", %.2f)], temperature_k: %.2f, amount: total),
    },
    levels: [(
        rows: [
            "###########",
            "#.........#",
            "#.........#",
            "#G........#",
            "#.........#",
            "#.........#",
            "#.........#",
            "#.........#",
            "###########",
        ],
        conduits: [
            (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 4, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            (x: 4, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            (x: 6, y: 3, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
        ],
        structures: [
            (5, 3, "player_spawn", { "jobs": "engineer" }),
            (4, 3, "apn"),
            (6, 2, "helium_cryocooler", { "pipe": "south" }),
            (6, 5, "grav_smes", "standby", { "blend": "cryo_he" }),
        ],
    )],
    roof: [
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
        "...........",
    ],
)]==],
            moles,
            temp_k
        ),
        7
    )
    local p = t.join("engineer")
    t.set_round_flag("lunatic/tfs:breathing", false)
    t.run_seconds(2)
    return p
end

-- ---------------------------------------------------------------------------
-- 4. COOLING BACK DURING THE 8 s WARNING CANCELS THE QUENCH
-- ---------------------------------------------------------------------------
local p4 = build_cryo_bay(28106.73, 3.85)
local body4 = must_store(6, 5).target
t.set_store_charge(6, 5, 0.998)

local entered_warning4 = false
for _ = 1, 14 do
    t.run_seconds(1)
    if t.field(body4, FIELD_QUENCH_STATE) == "warning" then
        entered_warning4 = true
        break
    end
end
assert(entered_warning4, "warming bank enters 8 s quench warning")
assert(must_structure(6, 5).state == "standby_quench", "warning dresses battery in standby_quench")

-- Immediately turn the helium cryocooler ON to recover within the 8 s window.
t.click(p4, 6, 2, must_target(p4, 6, 2, "helium_cryocooler"))
t.tick()
ui_controls.toggle(p4, "on")
t.run_ticks(2)
assert(must_structure(6, 2).state == "running", "cryocooler runs to cancel quench warning")
t.ui_close(p4)

t.run_seconds(12)

assert(must_structure(6, 5).id == "grav_smes", "cooled battery stays intact past 8 s window")
assert(t.field(body4, FIELD_QUENCH_STATE) == "idle", "cooling clears quench warning state back to idle")
assert(must_structure(6, 5).state ~= "standby_quench", "cooling clears venting warning overlay")
assert(count_radio_key(RADIO_CANCELED) >= 1, "quench cancellation broadcasts on engineering radio")
assert(t.blast_result() == nil, "canceled quench fires no blast")

-- ---------------------------------------------------------------------------
-- 5. BLACKOUT LEADS TO QUENCH ONLY BY WARMING PAST THE LIMIT
-- ---------------------------------------------------------------------------
local p5 = build_cryo_bay(28106.73, 3.40)
local body5 = must_store(6, 5).target

t.click(p5, 6, 2, must_target(p5, 6, 2, "helium_cryocooler"))
t.tick()
ui_controls.toggle(p5, "on")
t.run_ticks(2)
assert(must_structure(6, 2).state == "running", "cryocooler running before blackout")
t.ui_close(p5)
t.tick()

t.set_store_charge(6, 5, 0.97)
t.run_seconds(4)
assert(t.field(body5, FIELD_QUENCH_STATE) ~= "warning", "cooled bank does not warn before blackout")

-- Cut APN master breaker: blackout stops cooler, NOT an immediate quench.
t.click(p5, 4, 3, must_target(p5, 4, 3, "apn"))
t.tick()
power_window.toggle(p5, "gates_master")
t.ui_close(p5)
t.run_seconds(4)

assert(must_structure(6, 2).state == "idle", "blackout stops the cryocooler")
assert(must_structure(6, 5).id == "grav_smes", "blackout alone does not wreck battery")
assert(
    t.field(body5, FIELD_QUENCH_STATE) ~= "warning"
        and t.field(body5, FIELD_QUENCH_STATE) ~= "committing",
    "power loss never directly starts a quench"
)
assert(t.blast_result() == nil, "no blast immediately on blackout")
local temp_at_cut = assert(t.vessel_at(6, 5, "grav_smes")).temp_k

-- Standby self-heating warms uncooled helium past the limit and then quenches.
local saw_warm_warning = false
local blackout_quenched = false
for _ = 1, 55 do
    t.run_seconds(2)
    local st = t.structure_at(6, 5)
    if st ~= nil and st.id == "grav_smes" then
        if t.field(body5, FIELD_QUENCH_STATE) == "warning" then
            local v = assert(t.vessel_at(6, 5, "grav_smes"))
            assert(
                v.temp_k > temp_at_cut + 0.15,
                "blackout warning starts only after helium warms: "
                    .. tostring(temp_at_cut)
                    .. " -> "
                    .. tostring(v.temp_k)
            )
            saw_warm_warning = true
        end
    elseif st ~= nil and st.id == "grav_smes_wreck" then
        blackout_quenched = true
        break
    end
end
assert(saw_warm_warning, "blackout eventually warmed helium into quench warning")
assert(blackout_quenched, "uncooled blackout warming eventually quenched battery into wreck")
assert(t.blast_result() ~= nil, "blackout thermal quench fires blast wave")

-- ---------------------------------------------------------------------------
-- 6. GRAVITY LOSS ACROSS THE DECK IS OBSERVABLE BEFORE THE BLAST FIRES
-- ---------------------------------------------------------------------------
local grav_width = 22
local grav_height = 11
local grav_rows: { string } = {}
local airless_painted: { string } = {}
for y = 0, grav_height - 1 do
    local chars = table.create(grav_width, " ")
    for x = 0, grav_width - 1 do
        if x >= 1 and x <= grav_width - 2 and y >= 1 and y <= grav_height - 2 then
            chars[x + 1] = "."
            airless_painted[#airless_painted + 1] = "(" .. tostring(x) .. ", " .. tostring(y) .. ', "airless")'
        end
    end
    grav_rows[#grav_rows + 1] = '"' .. table.concat(chars) .. '"'
end

t.world(
    string.format(
        [==[(
    name: "gravity battery pre-blast field drop",
    environment: (kind: Exact(space), gravity_m_s2: Exact(0.0)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base")])),
    },
    blends: {
        "airless": (rows: [], temperature_k: 2.7, amount: per_m3),
        "cryo_field": (rows: [("helium", 28106.7306)], temperature_k: 2.70, amount: total),
    },
    levels: [(
        rows: [
%s
        ],
        structures: [
            (9, 5, "player_spawn", { "jobs": "engineer" }),
            (15, 5, "player_spawn", { "jobs": "assistant" }),
            (7, 5, "grav_smes", "standby", { "blend": "cryo_field" }),
        ],
        painted: [%s],
    )],
)]==],
        table.concat(grav_rows, ",\n"),
        table.concat(airless_painted, ", ")
    ),
    7
)
local op6 = t.join("engineer")
local probe6 = t.join("assistant")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

local function probe_weighs(player: number, home_x: number, seconds: number): boolean
    local before = t.pos(player)
    local dir = if before > home_x then "west" else "east"
    t.move(player, dir)
    t.run_seconds(seconds)
    return t.pos(player) ~= before
end

local body6 = must_store(7, 5).target
t.set_store_charge(7, 5, 0.92)
t.tick()

-- Start the gravity field and confirm weight across the open deck.
bench.open_panel(op6, 8, 5)
power_window.action(op6, "start")
t.ui_close(op6)
t.run_seconds(2.0)
assert(string.find(tostring(must_structure(7, 5).state), "^active") ~= nil, "gravity battery running")
assert(probe_weighs(probe6, 15, 0.45) == true, "probe has gravity on deck while battery runs")

-- Push charge to 100% so warming starts the 8 s warning while field is still up.
t.set_store_charge(7, 5, 1.0)
for _ = 1, 20 do
    t.run_seconds(0.5)
    if must_structure(7, 5).state == "active_quench" then
        break
    end
end
assert(must_structure(7, 5).state == "active_quench", "running battery enters active_quench warning")
assert(probe_weighs(probe6, 15, 0.45) == true, "gravity holds during the 8 s warning")

-- Step finely until `grav_quench.begin` switches state to `committing`.
local caught_committing = false
for _ = 1, 90 do
    t.run_seconds(0.1)
    if t.field(body6, FIELD_QUENCH_STATE) == "committing" then
        caught_committing = true
        break
    end
end
assert(caught_committing, "caught committing beat immediately after 8 s warning expired")
assert(t.blast_result() == nil, "blast has NOT fired when gravity field shuts off")
assert(must_structure(7, 5).id == "grav_smes", "battery is still standing during gravity-drop beat")
assert(
    string.sub(field_string(body6, FIELD_LAST_EVENT), 1, 6) == "begin|",
    "grav_quench.begin fires before the blast"
)
assert(must_structure(7, 5).state == "standby_quench", "force_field_stop drops battery out of active")

-- Confirm weightlessness across the deck BEFORE the blast fires (inside 0.8 s beat).
assert(
    probe_weighs(probe6, 15, 0.45) == false,
    "deck is weightless BEFORE the quench blast fires"
)
assert(t.blast_result() == nil, "blast still has not fired after gravity loss is observed")

-- Now let rupture + detonation complete.
t.run_seconds(2.0)
assert(t.blast_result() ~= nil, "quench blast fires after pre-blast gravity loss")
assert_wreck_footprint(7, 5, "battery wrecks after pre-blast gravity loss")

-- ---------------------------------------------------------------------------
-- 7. TWO BATTERIES CHAIN:
--    Battery A quenches first, damaging and leaking Battery B; Battery B
--    drains, warms past its limit, and quenches in turn.
-- ---------------------------------------------------------------------------
local chain_rows, chain_roof = build_rect_rows(37, 13, nil)
t.world(
    string.format(
        [==[(
    name: "gravity battery chain quench",
    environment: (gravity_m_s2: Exact(0.0)),
    legend: {
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base")])),
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "bank_a": (rows: [("helium", 22000.0)], temperature_k: 2.70, amount: total),
        "bank_b": (rows: [("helium", 18000.0)], temperature_k: 2.80, amount: total),
    },
    levels: [(
        rows: [
%s
        ],
        structures: [
            (17, 10, "player_spawn", { "jobs": "engineer" }),
            (6, 6, "grav_smes", "standby", { "blend": "bank_a" }),
            (28, 6, "grav_smes", "standby", { "blend": "bank_b" }),
        ],
    )],
    roof: [
%s
    ],
)]==],
        chain_rows,
        chain_roof
    ),
    7
)
local _p7 = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

local body_b = must_store(28, 6).target
-- Bank B holds 90% charge (~44.8 MJ, intact time-to-quench > 150 s); Bank A sits at 100%.
t.set_store_charge(28, 6, 0.90)
t.set_store_charge(6, 6, 1.0)
for _ = 1, 25 do
    t.run_seconds(2)
    local st = t.structure_at(6, 6)
    if st ~= nil and st.id == "grav_smes_wreck" then
        break
    end
end

assert_wreck_footprint(6, 6, "first battery quenches into 3x3 wreck")
local first_chain_blast = assert(t.blast_result(), "first battery records blast summary")
local first_chain_id = assert(first_chain_blast.blast_id, "first blast has blast_id")

-- Second battery survives the initial blast with a heavy damage-induced helium leak.
assert(must_structure(28, 6).id == "grav_smes", "second battery survives initial blast to chain")
local chain_leak = field_number(body_b, FIELD_LEAK_RATE)
assert(
    chain_leak >= 4.0,
    "first quench damages second battery into heavy helium leak: " .. tostring(chain_leak)
)

-- Advance until the leaking second battery drains/warms and quenches in turn.
local second_quenched = false
for _ = 1, 55 do
    t.run_seconds(2)
    local st = t.structure_at(28, 6)
    if st ~= nil and st.id == "grav_smes_wreck" then
        second_quenched = true
        break
    end
end
assert(second_quenched, "damaged second battery chained into a second quench")
local wreck_b = assert_wreck_footprint(28, 6, "chained second battery leaves 3x3 wreck")
local second_chain_blast = assert(t.blast_result(), "second battery records its own blast summary")
local second_chain_id = assert(second_chain_blast.blast_id, "second blast has blast_id")
assert(
    second_chain_id > first_chain_id,
    "chained second quench fires a distinct second blast wave"
)
assert(
    string.sub(field_string(wreck_b.entity, FIELD_LAST_EVENT), 1, 5) == "done|",
    "chained second quench completes grav_quench.done"
)

assert(#t.script_errors() == 0, "no script errors across gravity battery quench specs")
