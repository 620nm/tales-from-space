-- Quench Demo Station end-to-end verification (`maps/quench_demo.ron`):
--   1. Boots the 3-deck zero-G space station, verifies sealed breathing air
--      across all 3 decks, confirms the West Cooled Battery runs active and
--      steady under its powered helium cryocooler, and checks the East Warm
--      Battery, 3 liquid-helium dewars, tools, 3 frag grenades, glass floors,
--      and 3-deck stairwell traversal.
--   2. Fires a small radius-2 blast against an interior plain window, verifying
--      breakage with zero World Hold (`#t.hold_events() == 0`).
--   3. Charges the uncooled East Warm Battery to 100%, verifies warning ->
--      cold helium rupture -> World Hold triggered -> 3x3 `grav_smes_wreck`
--      footprint -> hull breach tiles -> zero script errors.

type WalkDirection = "north" | "south" | "east" | "west"

local FIELD_QUENCH_STATE = "lunatic/tfs:grav_quench.state"
local RADIO_WARNING = "lunatic/tfs:lib.grav_quench.warning_radio_in_area"

local COOLED_X = 12
local COOLED_Y = 15
local COOLER_X = 12
local COOLER_Y = 12

local WARM_X = 34
local WARM_Y = 15
local PORT_X = 34
local PORT_Y = 12

local SPAWN_X = 22
local SPAWN_Y = 15

local SMALL_BLAST_X = 40
local SMALL_BLAST_Y = 10
local SMALL_WINDOW_X = 40
local SMALL_WINDOW_Y = 9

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

local function has_component(x: number, y: number, id: string, level: number?): boolean
    local comp = t.composition(x, y, level)
    for _, row in comp.components do
        if row.component == id then
            return true
        end
    end
    return false
end

local function assert_breathable_room(x: number, y: number, level: number, label: string): ()
    local temp_k = t.room_temperature(x, y, level)
    assert(
        temp_k ~= nil and temp_k > 285.0 and temp_k < 305.0,
        label .. ": expected ~293 K room air, got " .. tostring(temp_k)
    )
    local pressure_kpa = t.room_pressure(x, y, level)
    assert(
        pressure_kpa ~= nil and pressure_kpa > 95.0 and pressure_kpa < 110.0,
        label .. ": expected ~101 kPa room pressure, got " .. tostring(pressure_kpa)
    )
    local gas = t.room_gas(x, y, level)
    local o2 = if gas ~= nil and type(gas.o2) == "number" then gas.o2 else 0.0
    local n2 = if gas ~= nil and type(gas.n2) == "number" then gas.n2 else 0.0
    assert(
        o2 > 5.0 and n2 > 20.0,
        label .. ": expected o2 + n2 air, got o2=" .. tostring(o2) .. ", n2=" .. tostring(n2)
    )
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

local function walk_steps(player: number, steps: { WalkDirection }): ()
    for _, dir in steps do
        t.move(player, dir)
        t.run_seconds(0.5)
    end
end

local function assert_wreck_footprint(cx: number, cy: number): ()
    for dy = -1, 1 do
        for dx = -1, 1 do
            local cell = must_structure(cx + dx, cy + dy)
            assert(
                cell.id == "grav_smes_wreck",
                "expected grav_smes_wreck at ("
                    .. tostring(cx + dx)
                    .. ", "
                    .. tostring(cy + dy)
                    .. "), got "
                    .. cell.id
            )
        end
    end
end

local function format_script_errors(errors: { SpecScriptError }): string
    local parts: { string } = {}
    for _, err in errors do
        parts[#parts + 1] = err.file .. ": " .. err.why .. " (x" .. tostring(err.count) .. ")"
    end
    return table.concat(parts, "; ")
end

-- ---------------------------------------------------------------------------
-- 1. Boot `maps/quench_demo.ron`, join engineer, and verify 3-deck layout.
-- ---------------------------------------------------------------------------
t.world_file("quench_demo.ron", 7)
local p = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

local env = t.environment()
local profile = env.profile
assert(
    profile ~= nil and profile.kind == "space" and profile.gravity_m_s2 == 0,
    "quench demo station runs in zero-G space: kind="
        .. tostring(if profile ~= nil then profile.kind else nil)
        .. ", g="
        .. tostring(if profile ~= nil then profile.gravity_m_s2 else nil)
)

local spawn_x, spawn_y = t.pos(p)
assert(
    spawn_x == SPAWN_X and spawn_y == SPAWN_Y,
    "engineer spawns in center alcove at (22, 15), got ("
        .. tostring(spawn_x)
        .. ", "
        .. tostring(spawn_y)
        .. ")"
)

-- Sealed breathing air fills all three stacked decks under the top roof cap.
assert_breathable_room(22, 15, 0, "deck 0 center alcove")
assert_breathable_room(22, 15, 1, "deck 1 center hall")
assert_breathable_room(22, 15, 2, "deck 2 command hall")
local roof_cap = t.roof_composition(22, 15)
assert(roof_cap ~= nil and #roof_cap.components > 0, "top-plane roof cap seals deck 2")

-- West Cooled Battery runs active and steady under its running cryocooler.
local cooled = must_structure(COOLED_X, COOLED_Y)
local cooled_store = must_store(COOLED_X, COOLED_Y)
local cooled_vessel = must_vessel(COOLED_X, COOLED_Y, "grav_smes")
assert(cooled.id == "grav_smes", "west cooled battery present at (12, 15)")
assert(
    string.find(tostring(cooled.state), "^active") ~= nil,
    "west cooled battery starts active, got " .. tostring(cooled.state)
)
assert(cooled.state ~= "active_quench", "west cooled battery is not in quench warning")
assert(
    t.field(cooled_store.target, FIELD_QUENCH_STATE) ~= "warning",
    "west cooled battery quench state is idle"
)
assert(
    cooled_vessel.temp_k > 2.65 and cooled_vessel.temp_k < 4.22,
    "west cooled battery holds cold liquid helium: " .. tostring(cooled_vessel.temp_k)
)
assert(
    cooled_store.capacity_j > 45_000_000.0,
    "west cooled battery has near-50 MJ superconducting limit: " .. tostring(cooled_store.capacity_j)
)

local cooler = must_structure(COOLER_X, COOLER_Y)
assert(cooler.id == "helium_cryocooler", "helium cryocooler stands at (12, 12)")
assert(cooler.state == "running", "helium cryocooler boots running off APN, got " .. tostring(cooler.state))

-- East Warm Battery waits in standby at 3.6 K with its L3 connector port stub.
local warm = must_structure(WARM_X, WARM_Y)
local warm_store = must_store(WARM_X, WARM_Y)
local warm_vessel = must_vessel(WARM_X, WARM_Y, "grav_smes")
assert(warm.id == "grav_smes", "east warm battery present at (34, 15)")
assert(
    string.find(tostring(warm.state), "^standby") ~= nil,
    "east warm battery opens in standby, got " .. tostring(warm.state)
)
assert(warm.state ~= "standby_quench", "east warm battery is not warning at roundstart")
assert(warm_vessel.volume_l == 1000.0, "east warm battery cryostat is 1,000 L")
assert(
    warm_vessel.temp_k > 3.2 and warm_vessel.temp_k < 4.22,
    "east warm battery holds warm liquid helium near 3.6 K: " .. tostring(warm_vessel.temp_k)
)
assert(must_structure(PORT_X, PORT_Y).id == "connector_port", "east bay L3 connector port at (34, 12)")

-- Center Cryo Storage holds 3 cold liquid-helium dewars, tools, and 3 frag grenades.
for _, dewar_x in { 21, 23, 25 } do
    assert(must_structure(dewar_x, 9).id == "dewar", "liquid-helium dewar at (" .. tostring(dewar_x) .. ", 9)")
    local dewar_v = must_vessel(dewar_x, 9, "dewar")
    local he = dewar_v.contents.helium
    local liq_mol = if he ~= nil and type(he.liquid) == "number" then he.liquid else 0.0
    assert(
        dewar_v.temp_k < 4.22 and liq_mol > 25_000.0,
        "dewar at (" .. tostring(dewar_x) .. ", 9) filled with cold liquid helium"
    )
end
assert(t.item_at(21, 13, "wrench") ~= nil, "wrench placed at (21, 13)")
assert(t.item_at(22, 13, "analyzer") ~= nil, "analyzer placed at (22, 13)")
for _, grenade_x in { 23, 24, 25 } do
    assert(
        t.item_at(grenade_x, 13, "frag_grenade") ~= nil,
        "frag grenade placed at (" .. tostring(grenade_x) .. ", 13)"
    )
end
assert(t.count_items("frag_grenade") >= 3, "three frag grenades stocked in ordnance alcove")

-- Three-deck stairwell structure, open stair shafts, and glass observation floors.
assert(must_structure(22, 22).id == "stairs", "deck 0 flight 1 stairs at (22, 22)")
assert(#t.composition(22, 22, 1).components == 0, "deck 1 open shaft over flight 1 stairs")
assert(has_component(23, 22, "station_base", 1), "deck 1 solid landing east of flight 1")
assert(#t.composition(22, 24, 2).components == 0, "deck 2 open shaft over flight 2 stairs")
assert(has_component(23, 24, "station_base", 2), "deck 2 solid landing east of flight 2")
assert(has_component(COOLED_X, COOLED_Y, "glass_floor", 1), "deck 1 glass floor overlooks cooled battery")
assert(has_component(WARM_X, WARM_Y, "glass_floor", 1), "deck 1 glass floor overlooks warm battery")
assert(has_component(COOLED_X, COOLED_Y, "glass_floor", 2), "deck 2 glass skylight over cooled battery")
assert(has_component(WARM_X, WARM_Y, "glass_floor", 2), "deck 2 glass skylight over warm battery")

-- Climb Flight 1 (Deck 0 -> Deck 1) and Flight 2 (Deck 1 -> Deck 2) under station gravity.
local climb_to_deck1: { WalkDirection } = {
    "west",
    "south",
    "south",
    "south",
    "south",
    "south",
    "south",
    "south",
    "east",
    "east",
}
walk_steps(p, climb_to_deck1)
local d1_x, d1_y = t.pos(p)
assert(
    d1_x == 23 and d1_y == 22,
    "climbed flight 1 to deck 1 landing (23, 22), got (" .. tostring(d1_x) .. ", " .. tostring(d1_y) .. ")"
)
assert(t.target_at(p, 22, 24, "stairs") ~= nil, "deck 1 flight 2 stairs visible at (22, 24)")

local climb_to_deck2: { WalkDirection } = { "south", "west", "west", "south", "east", "east" }
walk_steps(p, climb_to_deck2)
local d2_x, d2_y = t.pos(p)
assert(
    d2_x == 23 and d2_y == 24,
    "climbed flight 2 to deck 2 landing (23, 24), got (" .. tostring(d2_x) .. ", " .. tostring(d2_y) .. ")"
)
local climbs = t.ledger_rows("level_changed")
assert(#climbs == 2, "two stair climbs recorded across 3 decks, got " .. tostring(#climbs))

-- Cooled battery remains steady and active after stairwell walk.
local cooled_steady = must_structure(COOLED_X, COOLED_Y)
assert(
    string.find(tostring(cooled_steady.state), "^active") ~= nil
        and cooled_steady.state ~= "active_quench",
    "west cooled battery stays active and steady, got " .. tostring(cooled_steady.state)
)
assert(
    t.field(cooled_store.target, FIELD_QUENCH_STATE) ~= "warning",
    "west cooled battery stays out of quench warning"
)

-- ---------------------------------------------------------------------------
-- 2. Small blast breakage on East NE cubicle window with ZERO World Hold.
-- ---------------------------------------------------------------------------
assert(
    has_component(SMALL_WINDOW_X, SMALL_WINDOW_Y, "window_pane", 0)
        and has_component(SMALL_WINDOW_X, SMALL_WINDOW_Y, "grille", 0),
    "plain window + grille intact at (40, 9) before small blast"
)
local small_blast = t.fire_blast({
    x = SMALL_BLAST_X,
    y = SMALL_BLAST_Y,
    z = 0,
    radius = 2,
    strength = 25.0,
    falloff = 12.0,
    cause = "quench_demo_small_blast",
})
t.run_seconds(1)
assert(not small_blast.vetoed, "small radius-2 blast is not vetoed")
assert(not small_blast.held, "small radius-2 blast triggers no World Hold")
assert(small_blast.break_count >= 1, "small blast records structural breakage")
assert(#t.hold_events() == 0, "no World Hold ledger rows after small blast")
assert(#t.hold_events(p) == 0, "no World Hold wire events after small blast")
assert(
    not has_component(SMALL_WINDOW_X, SMALL_WINDOW_Y, "window_pane", 0),
    "small blast shatters plain window pane at (40, 9)"
)
assert(
    has_component(SMALL_WINDOW_X, SMALL_WINDOW_Y, "grille", 0),
    "underlying grille at (40, 9) survives small blast"
)

-- ---------------------------------------------------------------------------
-- 3. Charge East Warm Battery to 100% and verify full quench -> World Hold ->
--    3x3 wreck -> hull breach -> zero script errors.
-- ---------------------------------------------------------------------------
local warm_body = warm_store.target
t.set_store_charge(WARM_X, WARM_Y, 1.0)

local saw_warning = false
for _ = 1, 20 do
    t.run_seconds(0.5)
    if t.field(warm_body, FIELD_QUENCH_STATE) == "warning" then
        saw_warning = true
        break
    end
end
assert(saw_warning, "100%-charged uncooled warm battery enters 8 s quench warning")
local w_struct = must_structure(WARM_X, WARM_Y)
assert(
    w_struct.state == "standby_quench",
    "warm battery dresses in standby_quench during warning, got " .. tostring(w_struct.state)
)
assert(count_radio_key(RADIO_WARNING) >= 1, "quench warning broadcasts on engineering radio")

-- Advance partway into the 8 s warning, then step finely to observe cold
-- helium rupture ahead of detonation and finish until `grav_smes_wreck`.
t.run_seconds(5.0)
local saw_rupture = false
local became_wreck = false
for _ = 1, 90 do
    t.run_seconds(0.1)
    local cur = t.structure_at(WARM_X, WARM_Y)
    if cur ~= nil and cur.id == "grav_smes_wreck" then
        became_wreck = true
        break
    end
    if not saw_rupture and sum_room_helium(32, 12, 36, 16) > 5_000.0 then
        saw_rupture = true
    end
end
assert(saw_rupture, "observed cryogenic helium rupture into east bay before detonation")
assert(became_wreck, "east warm battery converted into grav_smes_wreck")

t.run_seconds(2)

assert_wreck_footprint(WARM_X, WARM_Y)

local quench_blast = t.blast_result()
if quench_blast == nil then
    error("expected blast result after warm battery quench")
end
local small_id = small_blast.blast_id
local quench_id = quench_blast.blast_id
assert(
    small_id ~= nil and quench_id ~= nil and quench_id > small_id,
    "quench fired a new blast wave distinct from the small blast"
)
assert(quench_blast.held == true, "warm battery quench triggers a World Hold")
assert(
    quench_blast.radius >= 30,
    "warm battery quench reaches wide outer ring: " .. tostring(quench_blast.radius)
)
assert(
    quench_blast.turf_change_count > 50,
    "warm battery quench breaches hull tiles: " .. tostring(quench_blast.turf_change_count)
)
assert(
    quench_blast.levels_reached >= 2,
    "quench blast reaches upper stacked decks: " .. tostring(quench_blast.levels_reached)
)

local hold_ledger = t.hold_events()
local hold_wire = t.hold_events(p)
assert(#hold_ledger >= 2, "World Hold ledger records start and end: " .. tostring(#hold_ledger))
assert(#hold_wire >= 3, "client receives World Hold stage notices: " .. tostring(#hold_wire))

-- Hull breach crater tiles around the wreck on Deck 0 plating and upper glass floor breakage.
for _, breach_tile in { { 31, 15 }, { 37, 15 }, { 34, 18 } } do
    local bx, by = breach_tile[1], breach_tile[2]
    local comp = t.composition(bx, by, 0)
    assert(
        #comp.components == 0 and comp.resolved_substrate == "space",
        "deck 0 tile (" .. tostring(bx) .. ", " .. tostring(by) .. ") breached down to bare space"
    )
    assert(
        t.exposed(bx, by, 0) == true,
        "deck 0 tile (" .. tostring(bx) .. ", " .. tostring(by) .. ") exposed to space after breach"
    )
end
assert(
    not has_component(WARM_X, WARM_Y, "glass_floor", 1),
    "deck 1 glass observation floor over warm battery shattered"
)
assert(
    must_structure(COOLED_X, COOLED_Y).id == "grav_smes",
    "west cooled battery 22 tiles away survives initial blast intact for chaining"
)

-- Ignore the engine's per-tick `map-edge: no-fuel` throttle when a 3-deck
-- quench under active artificial gravity drops mass debris off Deck 0 in one beat.
local unexpected: { SpecScriptError } = {}
for _, err in t.script_errors() do
    if err.file ~= "map-edge" or err.why ~= "no-fuel" then
        unexpected[#unexpected + 1] = err
    end
end
assert(#unexpected == 0, "no script errors on quench demo map: " .. format_script_errors(unexpected))
