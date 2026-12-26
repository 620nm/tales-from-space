-- Three crew on the same sheet ice separate inhalation from cold exposure.
local ui_controls = require("@helpers/ui_controls")

local BREATH_SECONDS = 8 -- content/lib/breathing.luau
local METABOLISM_SECONDS = 2 -- allow the last inhaled dose to act
local WORK_SECONDS = 90
local COLD_LIMIT_K = 270.15 -- content/lib/medical/body_heat.luau

local function open_tank(player: number, x: number): number
    assert(t.worn(player).mask == "breath_mask", "the issued mask is on")
    t.click(player, x, 1, assert(t.target_at(player, x, 1, "oxygen_tank")))
    t.run_ticks(2)
    assert(t.hands(player).held == "oxygen_tank", "the tank is in hand")
    t.use_self(player)
    t.run_ticks(2)
    return assert(assert(t.vitals(player)).tank, "the valve is open")
end

local function check_supply(player: number, opening_kpa: number): ()
    local remaining_kpa = assert(assert(t.vitals(player)).tank, "the valve stayed open")
    assert(remaining_kpa > 0 and remaining_kpa < opening_kpa, "the crew member breathed from the tank")
    assert(ui_controls.number(t.health(player).oxy) == 0, "internals prevent oxygen damage")
end

t.world(
    [==[(
    name: "outside on the ice",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(200.0)),
    legend: { 'o': (composition: ()) },
    levels: [
        (
            rows: ["ooooo", "ooooo", "ooooo"],
            structures: [
                (1, 1, "player_spawn", { "jobs": "engineer" }),
                (2, 1, "player_spawn", { "jobs": "medic" }),
                (3, 1, "player_spawn", { "jobs": "assistant" }),
            ],
            items: [(1, 1, "eva_suit"), (1, 1, "oxygen_tank"), (2, 1, "oxygen_tank")],
        ),
    ],
)]==],
    0
)

local worker = t.join("engineer")
local exposed = t.join("assistant")
local tank_only = t.join("medic")
t.run_ticks(2)
assert(t.environment().id == "cryo_hydrocarbon", "all three crew are outdoors on the cryo world")
local exposed_id = t.body_id(exposed)

t.click(worker, 1, 1, assert(t.target_at(worker, 1, 1, "eva_suit")))
t.run_ticks(2)
t.equip(worker)
t.run_ticks(2)
assert(t.worn(worker).suit == "eva_suit", "the EVA suit is on")
assert(t.worn(tank_only).suit == nil, "the control has no suit")
local worker_kpa = open_tank(worker, 1)
local control_kpa = open_tank(tank_only, 2)

-- One oxygen-free breath alone costs 3 oxy. HCN acts on the same pool.
t.run_seconds(BREATH_SECONDS + METABOLISM_SECONDS)
local first_oxy = ui_controls.number(t.health(exposed).oxy)
assert(first_oxy > 3, "the first dose hurts beyond suffocation alone, got " .. first_oxy)

t.run_seconds(4 * BREATH_SECONDS)
local victim = t.health(exposed)
assert(not victim.animate, "dead within five breaths, remaining health " .. victim.health)

t.run_seconds(WORK_SECONDS - 5 * BREATH_SECONDS - METABOLISM_SECONDS)
local inhalers = 0
for _, row in t.ledger_rows("lunatic/tfs:inhaled") do
    local fields = ui_controls.record(row.fields)
    if fields.substance == "hcn" then
        assert(fields.target == exposed_id, "only the exposed crew member inhaled HCN")
        inhalers += 1
    end
end
assert(inhalers == 1, "only one crew member inhaled HCN, got " .. inhalers)

check_supply(worker, worker_kpa)
check_supply(tank_only, control_kpa)
local control = assert(t.body(tank_only))
local survivor = assert(t.body(worker))
local control_k = control.properties.core_temperature_k
local worker_k = survivor.properties.core_temperature_k
assert(control_k < COLD_LIMIT_K, "tank alone leaves the core in the cold damage band, got " .. control_k)
assert(worker_k > COLD_LIMIT_K, "the suit keeps the core above the cold damage band, got " .. worker_k)
assert(survivor.animate and survivor.controllable, "the suited worker can still work")
assert(survivor.health == survivor.max_health, "the worker is unharmed, got " .. survivor.health)
t.move(worker, "north")
t.run_seconds(1)
local x, y = t.pos(worker)
assert(x == 1 and y == 0, "the worker can still walk across the ice")
