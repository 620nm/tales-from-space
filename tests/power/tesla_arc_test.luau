-- Electrocution, Tesla arc chaining priority, grounding rod, and dry gravity
-- battery discharge verification:
--   1. Pure module tag constants (`electrocution` and `tesla_arc`).
--   2. `electrocution`: chunked `> 40` burn damage + `stun` hold on `human`,
--      safe shock on `devil_body` (no posture error), and skipping `observer`.
--   3. `tesla_arc.zap` priority: unanchored `grounding_rod` skipped; tier-2
--      mob beats closer tier-3 metal wall.
--   4. Remote (`> 1` tile) station metal wall structural damage via
--      `sim.structural.expose` + `sim.component_instance`, and silicon
--      (`android_shell`) extended-range bounce across 6 tiles into a rod.
--   5. Dry / gas-only 10 MJ `grav_smes` discharges down to <= 1 MJ with zero
--      blast and no wreck; wrench-anchored `grounding_rod` absorbs discharge
--      (`grounded_j > 0`) and spares a closer adjacent human mob.
local ui_controls = require("@helpers/ui_controls")

local FIELD_QUENCH_STATE = "lunatic/tfs:grav_quench.state"
local FIELD_GROUNDED_J = "lunatic/tfs:grounding_rod.grounded_j"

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

local function field_number_or_zero(entity: number, key: string): number
    local value = t.field(entity, key)
    return if type(value) == "number" then value else 0.0
end

local function burn_of(player: number): number
    local raw = t.health(player).burn
    return if type(raw) == "number" then raw else 0.0
end

local function build_rect_rows(
    w: number,
    h: number,
    overrides: { [string]: string }?
): (string, string)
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

-- Trigger dry / gas-only arcing on a warm-helium (8.0 K, 0 L liquid) grav_smes.
local function trigger_dry_arc(cx: number, cy: number, charge_j: number): number
    local store = must_store(cx, cy)
    assert(
        store.capacity_j > charge_j,
        "warm 8.0 K gas-only bank capacity exceeds test charge: "
            .. tostring(store.capacity_j)
            .. " vs "
            .. tostring(charge_j)
    )
    t.set_store_charge(cx, cy, charge_j / store.capacity_j)
    t.tick()
    assert(t.foul_vessel(cx, cy, "helium", "gas", 45.0, 2500.0), "warm helium past Tc")
    return store.target
end

-- ---------------------------------------------------------------------------
-- 1. Pure module tag constants (`electrocution` and `tesla_arc`).
-- ---------------------------------------------------------------------------
local elec_mod = t.content_module("electrocution")
local arc_mod = t.content_module("tesla_arc")
assert(elec_mod.TAG_INSULATED == "lunatic/tfs:shock_insulated", "TAG_INSULATED constant")
assert(elec_mod.TAG_IMMUNE == "lunatic/tfs:shock_immune", "TAG_IMMUNE constant")
assert(elec_mod.TAG_TESLA_IMMUNE == "lunatic/tfs:tesla_shock_immune", "TAG_TESLA_IMMUNE constant")
assert(arc_mod.TAG_ATTRACTOR == "lunatic/tfs:arc_attractor", "TAG_ATTRACTOR constant")

local shock_fn = elec_mod.shock :: (
    unknown,
    {
        damage: number,
        siemens: number?,
        stun_seconds: number?,
        knockdown_seconds: number?,
        no_stun: boolean?,
    }
) -> number
assert(shock_fn(nil, { damage = 0.0 / 0.0 }) == 0.0, "NaN damage returns 0")
assert(shock_fn(nil, { damage = math.huge }) == 0.0, "infinite damage returns 0")
assert(shock_fn(nil, { damage = 20.0, siemens = math.huge }) == 0.0, "infinite siemens returns 0")
assert(
    shock_fn(nil, { damage = 20.0, stun_seconds = math.huge }) == 0.0,
    "infinite stun_seconds returns 0"
)
assert(
    shock_fn(nil, { damage = 20.0, knockdown_seconds = 0.0 / 0.0 }) == 0.0,
    "NaN knockdown_seconds returns 0"
)
assert(shock_fn(nil, { damage = 0.0 }) == 0.0, "zero damage without stun_seconds returns 0")

local zap_fn = arc_mod.zap :: ({
    origin: unknown,
    power_j: number,
    max_hops: number?,
}) -> { hops: number, targets_hit: number }
assert(zap_fn({ origin = nil, power_j = 0.0 / 0.0 }).hops == 0, "NaN power_j returns 0 hops")
assert(zap_fn({ origin = nil, power_j = math.huge }).hops == 0, "infinite power_j returns 0 hops")
assert(
    zap_fn({ origin = nil, power_j = 500_000.0, max_hops = 0.0 / 0.0 }).hops == 0,
    "NaN max_hops clamps to 0 hops"
)

-- ---------------------------------------------------------------------------
-- 2A. `electrocution` on `human`: > 40 burn chunking + 4 s `stun` hold.
-- ---------------------------------------------------------------------------
local rows_2a, roof_2a = build_rect_rows(19, 11, nil)
t.world(
    string.format(
        [==[(
    name: "tesla arc human shock bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "warm_he": (rows: [("helium", 2000.0)], temperature_k: 8.00, amount: total),
    },
    levels: [(
        rows: [
%s
        ],
        structures: [
            (12, 5, "player_spawn", { "jobs": "engineer" }),
            (9, 5, "grav_smes", "standby", { "blend": "warm_he" }),
        ],
    )],
    roof: [
%s
    ],
)]==],
        rows_2a,
        roof_2a
    ),
    7
)
local victim_2a = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)
local _ = t.messages(victim_2a)

trigger_dry_arc(9, 5, 3_500_000.0)
local shocked_2a = false
for _ = 1, 40 do
    t.run_seconds(0.1)
    if burn_of(victim_2a) > 0.0 then
        shocked_2a = true
        break
    end
end
assert(shocked_2a, "human inside range 7 is struck by dry grav_smes arc")
-- Remaining burn chunks (> 40 HP) apply on following ticks via `sim.spawn_task`.
t.run_seconds(0.25)
local msgs_2a = t.messages(victim_2a)
local saw_victim_msg = false
local saw_bystander_msg = false
for _, line in msgs_2a do
    if line == "You feel a powerful shock coursing through your body!" then
        saw_victim_msg = true
    elseif
        string.find(line, "was shocked by", 1, true) ~= nil
        or string.find(line, "is jolted by", 1, true) ~= nil
    then
        saw_bystander_msg = true
    end
end
assert(saw_victim_msg, "shocked victim receives victim electrocution message")
assert(not saw_bystander_msg, "shocked victim does not receive bystander seen message")
local burn_2a = burn_of(victim_2a)
assert(burn_2a > 50.0, "burn > 40 proves chunked electrocution damage: " .. tostring(burn_2a))
assert(t.health(victim_2a).health > 0.0, "single 2.5 MJ pulse leaves human alive above crit")
assert(
    not assert(t.body(victim_2a)).controllable,
    "electrocution applies stun hold incapacitating living human"
)
t.run_seconds(5.0)
assert(assert(t.body(victim_2a)).controllable, "human recovers control after 4 s stun expires")
assert(#t.script_errors() == 0, "no script errors on human shock")

-- ---------------------------------------------------------------------------
-- 2B. `electrocution` skips `observer` and safely shocks `devil_body`.
-- ---------------------------------------------------------------------------
local rows_2b, roof_2b = build_rect_rows(21, 11, nil)
t.world(
    string.format(
        [==[(
    name: "tesla arc observer and devil bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "warm_he": (rows: [("helium", 2000.0)], temperature_k: 8.00, amount: total),
    },
    levels: [(
        rows: [
%s
        ],
        structures: [
            (1, 5, "player_spawn"),
            (10, 5, "grav_smes", "standby", { "blend": "warm_he" }),
        ],
        mobs: [
            (15, 5, "devil"),
        ],
    )],
    roof: [
%s
    ],
)]==],
        rows_2b,
        roof_2b
    ),
    7,
    "free_build"
)
local OBS_PROFILE = string.format("%064x", 7331)
local staff_2b = t.connect(OBS_PROFILE)
t.tick()
assert(t.staff_grant(staff_2b, "control"), "grant control to enter observer")
t.disconnect(staff_2b)
staff_2b = t.connect(OBS_PROFILE)
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

-- Enter observer (old human stays safely at (1, 5), distance 9 > 7), then place
-- the observer at (12, 5), distance 2 — strictly closer than the devil at (15, 5).
ui_controls.press(staff_2b, "/action/0")
t.run_ticks(4)
assert(assert(t.body(staff_2b)).plan == "observer", "staff seated in observer body")
t.staff_edit({ Move = { target = t.body_id(staff_2b), pos = { x = 12, y = 5, z = 0 } } })
t.tick()
local obs_x, obs_y = t.pos(staff_2b)
assert(obs_x == 12 and obs_y == 5, "observer positioned at distance 2")

local devil_before = t.bodies_at(15, 5)[1]
assert(devil_before ~= nil and devil_before.plan == "devil", "devil present at (15, 5)")
local devil_hp_before = devil_before.health

trigger_dry_arc(10, 5, 3_500_000.0)
t.run_seconds(3.0)

assert(assert(t.body(staff_2b)).plan == "observer", "observer stays intact")
assert(burn_of(staff_2b) == 0.0, "tesla arc skips non-shockable observer")
local devil_after = t.bodies_at(15, 5)[1]
assert(devil_after ~= nil, "devil survives single 2.5 MJ pulse (max_health 200)")
assert(
    devil_after.health < devil_hp_before - 50.0,
    "arc skipped observer and shocked devil_body (> 40 chunked burn): "
        .. tostring(devil_hp_before)
        .. " -> "
        .. tostring(devil_after.health)
)
local dormant_human = t.bodies_at(1, 5)[1]
assert(dormant_human ~= nil and dormant_human.health == dormant_human.max_health, "distant human untouched")
assert(#t.script_errors() == 0, "devil_body shock raises zero posture/script errors")

-- ---------------------------------------------------------------------------
-- 3. Priority: unanchored `grounding_rod` skipped; mob beats closer wall.
-- ---------------------------------------------------------------------------
local rows_3, roof_3 = build_rect_rows(19, 11, { ["12,4"] = "#" })
t.world(
    string.format(
        [==[(
    name: "tesla arc unanchored rod and mob priority bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "warm_he": (rows: [("helium", 2000.0)], temperature_k: 8.00, amount: total),
    },
    levels: [(
        rows: [
%s
        ],
        structures: [
            (13, 5, "player_spawn", { "jobs": "engineer" }),
            (9, 5, "grav_smes", "standby", { "blend": "warm_he" }),
            (11, 5, "grounding_rod", "unanchored"),
        ],
    )],
    roof: [
%s
    ],
)]==],
        rows_3,
        roof_3
    ),
    7
)
local victim_3 = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

local rod_3 = must_structure(11, 5)
assert(rod_3.id == "grounding_rod" and rod_3.state == "unanchored", "grounding rod starts unanchored")

trigger_dry_arc(9, 5, 3_500_000.0)
t.run_seconds(3.0)

assert(
    field_number_or_zero(rod_3.entity, FIELD_GROUNDED_J) == 0.0,
    "unanchored grounding rod is skipped and grounds 0 J"
)
assert(
    burn_of(victim_3) > 50.0,
    "tier-2 mob at distance 4 beats closer unanchored rod (d=2) and wall (d=3.2): burn="
        .. tostring(burn_of(victim_3))
)
assert(#t.script_errors() == 0, "no script errors in priority test")

-- ---------------------------------------------------------------------------
-- 4A. Remote (> 1 tile) station metal wall structural damage via
--     `sim.structural.expose` + `sim.component_instance`.
-- ---------------------------------------------------------------------------
local rows_4a, roof_4a = build_rect_rows(21, 13, { ["13,6"] = "#" })
t.world(
    string.format(
        [==[(
    name: "tesla arc remote metal wall damage bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "warm_he": (rows: [("helium", 2000.0)], temperature_k: 8.00, amount: total),
    },
    levels: [(
        rows: [
%s
        ],
        structures: [
            (1, 6, "player_spawn", { "jobs": "engineer" }),
            (10, 6, "grav_smes", "standby", { "blend": "warm_he" }),
        ],
    )],
    roof: [
%s
    ],
)]==],
        rows_4a,
        roof_4a
    ),
    7
)
local _p4a = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

local wall_inst = assert(t.component_instance(13, 6, "wall"), "interior wall at distance 3")
trigger_dry_arc(10, 6, 6_000_000.0)
t.run_seconds(5.0)

local damaged_wall = false
for _, row in t.ledger_rows("structural_damaged") do
    if row.component_instance == wall_inst and type(row.amount) == "number" and row.amount > 0 then
        damaged_wall = true
        break
    end
end
assert(damaged_wall, "arc exposes and damages station metal wall at distance 3 (> 1 tile)")
assert(#t.script_errors() == 0, "no script errors during remote turf metal damage")

-- ---------------------------------------------------------------------------
-- 4B. Silicon bounce: `android_shell` chains across 6 tiles (> 5 mob range,
--     <= 7 silicon range) into an out-of-initial-range anchored `grounding_rod`.
-- ---------------------------------------------------------------------------
local rows_4b, roof_4b = build_rect_rows(27, 11, nil)
t.world(
    string.format(
        [==[(
    name: "tesla arc silicon bounce bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "warm_he": (rows: [("helium", 2000.0)], temperature_k: 8.00, amount: total),
    },
    levels: [(
        rows: [
%s
        ],
        structures: [
            (1, 5, "player_spawn", { "jobs": "engineer" }),
            (9, 5, "grav_smes", "standby", { "blend": "warm_he" }),
            (20, 5, "grounding_rod", "anchored"),
        ],
        mobs: [
            (14, 5, "android_shell"),
        ],
    )],
    roof: [
%s
    ],
)]==],
        rows_4b,
        roof_4b
    ),
    7
)
local _p4b = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

local shell_before = t.bodies_at(14, 5)[1]
assert(shell_before ~= nil and shell_before.plan == "android_shell", "android_shell present at (14, 5)")
local shell_hp_before = shell_before.health
local rod_4b = must_structure(20, 5)

trigger_dry_arc(9, 5, 3_500_000.0)
t.run_seconds(3.0)

local shell_after = t.bodies_at(14, 5)[1]
assert(
    shell_after ~= nil and shell_after.health < shell_hp_before - 50.0,
    "android_shell takes arc hit at distance 5"
)
local bounced_j = field_number_or_zero(rod_4b.entity, FIELD_GROUNDED_J)
assert(
    bounced_j > 500_000.0,
    "silicon bounces arc 6 tiles (> 5 normal mob range) into anchored grounding rod: "
        .. tostring(bounced_j)
)
assert(#t.script_errors() == 0, "no script errors during silicon bounce")

-- ---------------------------------------------------------------------------
-- 5A. Dry / gas-only 10 MJ `grav_smes` discharges cleanly to <= 1 MJ with
--     zero blast and no wreck.
-- ---------------------------------------------------------------------------
local rows_5a, roof_5a = build_rect_rows(21, 13, nil)
t.world(
    string.format(
        [==[(
    name: "dry grav_smes 10 MJ discharge bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "warm_he": (rows: [("helium", 2000.0)], temperature_k: 8.00, amount: total),
    },
    levels: [(
        rows: [
%s
        ],
        structures: [
            (1, 6, "player_spawn", { "jobs": "engineer" }),
            (10, 6, "grav_smes", "standby", { "blend": "warm_he" }),
        ],
    )],
    roof: [
%s
    ],
)]==],
        rows_5a,
        roof_5a
    ),
    7
)
local _p5a = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

local body_5a = trigger_dry_arc(10, 6, 10_000_000.0)
t.run_seconds(10.0)

assert(must_structure(10, 6).id == "grav_smes", "10 MJ dry discharge leaves grav_smes intact (no wreck)")
assert(t.field(body_5a, FIELD_QUENCH_STATE) == "idle", "dry discharge settles back to idle")
assert(
    must_store(10, 6).charge_j <= 1_000_000.0 + 1.0,
    "10 MJ dry grav_smes drains excess to <= 1 MJ: " .. tostring(must_store(10, 6).charge_j)
)
assert(t.blast_result() == nil and #t.hold_events() == 0, "dry discharge causes zero blast and no World Hold")
assert(#t.script_errors() == 0, "no script errors in 10 MJ dry discharge")

-- ---------------------------------------------------------------------------
-- 5B. Anchored `grounding_rod` grounds 10 MJ dry `grav_smes` discharge
--     (`grounded_j > 0`) and spares a closer adjacent human mob.
-- ---------------------------------------------------------------------------
local rows_5b, roof_5b = build_rect_rows(19, 11, nil)
t.world(
    string.format(
        [==[(
    name: "dry grav_smes grounding rod protection bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "warm_he": (rows: [("helium", 2000.0)], temperature_k: 8.00, amount: total),
    },
    levels: [(
        rows: [
%s
        ],
        structures: [
            (12, 5, "player_spawn", { "jobs": "engineer" }),
            (9, 5, "grav_smes", "standby", { "blend": "warm_he" }),
            (13, 5, "grounding_rod", "unanchored"),
        ],
    )],
    roof: [
%s
    ],
)]==],
        rows_5b,
        roof_5b
    ),
    7
)
local bystander_5b = t.join("engineer")
t.set_round_flag("lunatic/tfs:breathing", false)
t.run_seconds(2)

-- Wrench-anchor the grounding rod at (13, 5) while bystander stands closer at (12, 5).
t.give(bystander_5b, "wrench")
t.tick()
t.click(bystander_5b, 13, 5, must_target(bystander_5b, 13, 5, "grounding_rod"))
t.run_seconds(2.0)
local rod_5b = must_structure(13, 5)
assert(rod_5b.state == "anchored", "wrench anchors grounding rod: " .. tostring(rod_5b.state))

trigger_dry_arc(9, 5, 10_000_000.0)
t.run_seconds(10.0)

assert(must_structure(9, 5).id == "grav_smes", "grounded discharge leaves battery intact")
assert(
    must_store(9, 5).charge_j <= 1_000_000.0 + 1.0,
    "grounded 10 MJ battery drains to <= 1 MJ: " .. tostring(must_store(9, 5).charge_j)
)
local grounded_5b = field_number_or_zero(rod_5b.entity, FIELD_GROUNDED_J)
assert(
    grounded_5b > 8_000_000.0,
    "anchored grounding rod absorbs excess discharge (> 8 MJ): " .. tostring(grounded_5b)
)
assert(
    burn_of(bystander_5b) == 0.0 and assert(t.body(bystander_5b)).controllable,
    "anchored grounding rod spares closer adjacent human mob (d=3 vs rod d=4)"
)
local rod_examine = t.examine(bystander_5b, 13, 5, must_target(bystander_5b, 13, 5, "grounding_rod"))
assert(rod_examine ~= nil, "anchored grounding rod returns examine readout cleanly")
assert(t.blast_result() == nil and #t.hold_events() == 0, "grounded discharge fires no blast")
assert(#t.script_errors() == 0, "no script errors across tesla arc specs")
