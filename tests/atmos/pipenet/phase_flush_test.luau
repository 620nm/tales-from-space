local conduit_matter = require("@helpers/conduit_matter")
local ui_controls = require("@helpers/ui_controls")

-- Plumbing phase-scrubbing power tools (`solid_scrubber`, `bilge_siphon`,
-- `gas_bleeder`, `phase_lance`) and the opt-in container flushing template
-- (`lib/matter/phase_flush.luau`):
--   1. Multi-cycle phase-selective flushing from an exposed pipenet onto the
--      actor's current tile: ice (solid), ethanol (liquid), and N2 (gas) each
--      move only under their own tool, animating `active` mid-cycle and
--      returning to `idle` once clear.
--   2. Chief Engineer `phase_lance` cycles all 4 modes (`pig` -> `bilge` ->
--      `bleed` -> `vacuum`), clears all three phases concurrently in `vacuum`,
--      redirects discharge when the actor steps to another adjacent tile, and
--      cancels cleanly on walking out of reach, dropping, or switching mode.
--   3. Opt-in container template works on `canister`, `dewar`,
--      `stationary_tank`, and `reflection_chamber`, refuses broken shells,
--      leaves non-opted-in vessels (`beaker`) untouched, respects covered
--      floors, and allows belt wearing and `toolbelt` stowing.

local function has_message(p: number, needle: string): boolean
    for _, line in t.messages(p) do
        if string.find(line, needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function flush_rows(reason: string): number
    local count = 0
    for _, row in t.ledger_rows("MatterMoved") do
        if row.reason == reason then
            count += 1
        end
    end
    return count
end

local function has_seen_phase(p: number, x: number, y: number, phase: string): boolean
    for _, part in t.seen_matter(p, x, y) do
        if part.phase == phase then
            return true
        end
    end
    return false
end

local function sum_gas(mix: { [string]: number }?): number
    if mix == nil then
        return 0
    end
    local total = 0
    for _, moles in mix do
        total += moles
    end
    return total
end

local function room_liquid_of(x: number, y: number, substance: string): number
    local mix = t.room_liquid(x, y)
    if mix == nil then
        return 0
    end
    return mix[substance] or 0
end

local function room_gas_of(x: number, y: number, substance: string): number
    local mix = t.room_gas(x, y)
    if mix == nil then
        return 0
    end
    return mix[substance] or 0
end

local function pickup(p: number, x: number, y: number, id: string): ()
    local target = assert(t.target_at(p, x, y, id), "expected " .. id .. " at (" .. x .. "," .. y .. ")")
    t.click(p, x, y, target)
    t.run_ticks(2)
end

local function step(
    p: number,
    dir: "north" | "south" | "east" | "west"
): ()
    t.move(p, dir)
    t.run_seconds(0.3)
end

-- ---------------------------------------------------------------------------
-- World 1: Multi-cycle phase-selective flushing on a cold 10-tile pipenet
-- holding solid water ice (>200 L), liquid ethanol (>250 L), and N2 gas
-- (>500 L swept) simultaneously at 250 K.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "phase flush pipenet",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        // Across 10 pipe lengths (0.700 m^3 = 700 L):
        //   water:   22000 mol/m^3 -> 15 400 mol (~302 L solid ice -> 2 cycles at 200 L)
        //   ethanol:  7500 mol/m^3 ->  5 250 mol (~306 L liquid -> 2 cycles at 250 L)
        //   n2:       1000 mol/m^3 ->    700 mol gas (2 cycles at 500 L sweep)
        "mixed_clog": (rows: [
            ("water", 22000.0),
            ("ethanol", 7500.0),
            ("n2", 1000.0),
        ], temperature_k: 250.0, amount: per_m3),
    },
    levels: [
        (
            rows: [
                "############",
                "#o.........#",
                "#..........#",
                "#..........#",
                "############",
            ],
            structures: [(2, 2, "player_spawn")],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("mixed_clog")),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("mixed_clog")),
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("mixed_clog")),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("mixed_clog")),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("mixed_clog")),
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("mixed_clog")),
                (x: 7, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("mixed_clog")),
                (x: 8, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("mixed_clog")),
                (x: 9, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("mixed_clog")),
                (x: 10, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("mixed_clog")),
                (x: 3, y: 3, conduit: "power", channel: "l3", kind: "cable", facing: 15),
            ],
            items: [
                (1, 2, "solid_scrubber"),
                (3, 2, "bilge_siphon"),
                (2, 3, "gas_bleeder"),
            ],
        ),
    ],
    roof: [
        "............",
        "............",
        "............",
        "............",
        "............",
    ],
)]==],
    7
)

local p = t.join()
t.tick()
local pipe_id = assert(t.conduit_instance(2, 1, "pipe", "l3"), "expected exposed pipe at (2, 1)")
local n2_before = assert(conduit_matter.gas(2, 1)).n2 or 0
assert(n2_before > 500.0, "pipe starts with substantial N2 gas")

-- 1a. Covered pipe under intact floor tile (1, 1) is hidden and clicking the
-- covered tile does not flush it, while exposed pipe at (2, 1) scrubs ice in
-- multiple 1.5 s cycles onto (2, 2), leaving ethanol and N2 untouched.
pickup(p, 1, 2, "solid_scrubber")
assert(t.conduit_exposed(1, 1, "pipe") == false, "floor tile at (1, 1) covers the pipe")
t.click_tile(p, 1, 1)
t.run_seconds(1.8)
assert(flush_rows("phase_flush_solid") == 0, "clicking covered floor tile does not flush hidden pipe")

-- Clicking a non-pipe conduit (exposed power cable) declines cleanly.
local cable_id = assert(t.conduit_instance(3, 3, "power", "l3"), "expected exposed power cable at (3, 3)")
local _ = t.messages(p)
t.click_conduit(p, 3, 3, cable_id)
t.run_ticks(4)
assert(flush_rows("phase_flush_solid") == 0, "power cable is not flushed by phase tools")

local _ = t.messages(p)
t.click_conduit(p, 2, 1, pipe_id)
t.run_seconds(0.5)
assert(
    has_message(p, "start scrubbing solid clogs"),
    "solid scrubber reports starting a scrub"
)
-- Mid-cycle: active animation state is set, no matter moved yet, and clicking again refuses as busy.
local hands_mid = t.hands(p)
assert(hands_mid.held == "solid_scrubber", "still holding solid scrubber")
local held_mid = assert(t.examine_held(p), "can examine held solid scrubber mid-cycle")
assert(held_mid.sprite == "solid_scrubber_on", "solid scrubber displays animated active sprite mid-cycle")
assert(flush_rows("phase_flush_solid") == 0, "first cycle has not landed at 0.5 s")
local _ = t.messages(p)
t.click_conduit(p, 2, 1, pipe_id)
t.run_ticks(2)
assert(has_message(p, "already flushing"), "clicking pipe mid-cycle refuses as busy")

-- After first 1.5 s cycle (at 1.7 s total): exactly one solid transfer landed,
-- and more cycles remain because total ice exceeds 200 L.
t.run_seconds(1.2)
local solid_after_c1 = flush_rows("phase_flush_solid")
assert(solid_after_c1 == 1, "first solid cycle completed, got " .. solid_after_c1)
assert(has_seen_phase(p, 2, 2, "solid"), "ice landed on actor's current tile (2, 2)")
assert(room_liquid_of(2, 2, "ethanol") == 0, "solid scrubber moved no liquid ethanol")

-- Let remaining cycles finish (2 more cycles = 3.0 s, give 4.0 s margin).
t.run_seconds(4.0)
local solid_total = flush_rows("phase_flush_solid")
assert(solid_total >= 2, "multi-cycle scrub ran at least 2 cycles, got " .. solid_total)
assert(
    has_message(p, "finish scrubbing the solid matter"),
    "solid scrubber reports completion once ice is cleared"
)
assert(
    math.abs((assert(conduit_matter.gas(2, 1)).n2 or 0) - n2_before) < 1.0,
    "solid scrubber preserved N2 gas in the pipe"
)

-- Clicking again with solid scrubber reports no solid matter left without starting a cycle.
local _ = t.messages(p)
t.click_conduit(p, 2, 1, pipe_id)
t.run_ticks(4)
assert(
    has_message(p, "no solid matter in the pipe"),
    "solid scrubber reports empty once ice is gone"
)

-- Drop tool and verify it sits in idle state on the floor.
t.drop(p)
t.run_ticks(2)
local dropped_scrubber = assert(t.item_at(2, 2, "solid_scrubber"))
assert(dropped_scrubber.state == "idle", "solid scrubber returned to idle state")

-- 1b. Bilge siphon removes liquid ethanol across multiple cycles onto (2, 2),
-- leaving N2 gas intact in the pipe.
pickup(p, 3, 2, "bilge_siphon")
local _ = t.messages(p)
t.click_conduit(p, 2, 1, pipe_id)
t.run_seconds(1.7)
assert(flush_rows("phase_flush_liquid") == 1, "first liquid cycle completed")
assert(room_liquid_of(2, 2, "ethanol") > 1.0, "liquid ethanol landed on actor tile")
t.run_seconds(3.5)
assert(flush_rows("phase_flush_liquid") >= 2, "multi-cycle bilge siphon ran at least 2 cycles")
assert(
    has_message(p, "finish siphoning the liquid"),
    "bilge siphon reports completion"
)
assert(
    math.abs((assert(conduit_matter.gas(2, 1)).n2 or 0) - n2_before) < 1.0,
    "bilge siphon preserved N2 gas in the pipe"
)
t.drop(p)
t.run_ticks(2)
assert(assert(t.item_at(2, 2, "bilge_siphon")).state == "idle", "bilge siphon returned to idle")

-- 1c. Gas bleeder bleeds N2 gas onto the actor's tile until pipe gas is empty.
pickup(p, 2, 3, "gas_bleeder")
local room_n2_before = room_gas_of(2, 2, "n2")
local _ = t.messages(p)
t.click_conduit(p, 2, 1, pipe_id)
t.run_seconds(6.5)
assert(flush_rows("phase_flush_gas") >= 3, "gas bleeder ran multiple cycles on 700 mol in 700 L")
assert(
    has_message(p, "finish bleeding the gas"),
    "gas bleeder reports completion"
)
assert(sum_gas(conduit_matter.gas(2, 1)) < 0.01, "pipe gas emptied to vacuum")
assert(room_gas_of(2, 2, "n2") > room_n2_before + 10.0, "bled gas entered the room")

t.drop(p)
t.run_ticks(2)
assert(assert(t.item_at(2, 2, "gas_bleeder")).state == "idle", "gas bleeder returned to idle")

-- ---------------------------------------------------------------------------
-- World 2: Chief Engineer `phase_lance` 4-mode cycling, `vacuum` concurrent
-- flush, adjacent-tile discharge redirection, walk-away / drop / mode-switch
-- interruption and idle-state cleanup.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "phase lance bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        // Across 12 pipe lengths (0.840 m^3 = 840 L):
        //   water:   27000 mol/m^3 -> 22 680 mol (~445 L solid ice -> 3 cycles at 200 L)
        //   ethanol:  6600 mol/m^3 ->  5 544 mol (~323 L liquid -> 2 cycles at 250 L)
        //   n2:        500 mol/m^3 ->    420 mol gas
        "heavy_mixed": (rows: [
            ("water", 27000.0),
            ("ethanol", 6600.0),
            ("n2", 500.0),
        ], temperature_k: 250.0, amount: per_m3),
    },
    levels: [
        (
            rows: [
                "##############",
                "#............#",
                "#............#",
                "#............#",
                "#............#",
                "##############",
            ],
            structures: [(2, 2, "player_spawn")],
            conduits: [
                (x: 1, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("heavy_mixed")),
                (x: 2, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("heavy_mixed")),
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("heavy_mixed")),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("heavy_mixed")),
                (x: 5, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("heavy_mixed")),
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("heavy_mixed")),
                (x: 7, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("heavy_mixed")),
                (x: 8, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("heavy_mixed")),
                (x: 9, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("heavy_mixed")),
                (x: 10, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("heavy_mixed")),
                (x: 11, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("heavy_mixed")),
                (x: 12, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15, blend: Some("heavy_mixed")),
            ],
            items: [
                (1, 2, "phase_lance"),
            ],
        ),
    ],
    roof: [
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
    ],
)]==],
    7
)

local p2 = t.join()
t.tick()
local pipe2 = assert(t.conduit_instance(2, 1, "pipe", "l3"))

-- Cycle pig -> bilge -> bleed -> vacuum -> pig -> bilge -> bleed -> vacuum.
pickup(p2, 1, 2, "phase_lance")
assert(#t.actions(p2) >= 1, "held phase lance advertises its possession action button")
t.use_self(p2)
t.run_ticks(2)
assert(has_message(p2, "liquid bilge-siphon mode"), "self-use advances pig -> bilge")
t.use_self(p2)
t.run_ticks(2)
assert(has_message(p2, "gas-bleed mode"), "self-use advances bilge -> bleed")
t.use_self(p2)
t.run_ticks(2)
assert(has_message(p2, "full-vacuum mode"), "self-use advances bleed -> vacuum")

-- Drop and verify state is `vacuum` before picking back up.
t.drop(p2)
t.run_ticks(2)
assert(assert(t.item_at(2, 2, "phase_lance")).state == "vacuum", "phase lance keeps vacuum state")
-- Secondary click on the ground item cycles vacuum -> pig.
t.use_item(p2, assert(t.target_at(p2, 2, 2, "phase_lance")), "secondary")
t.run_ticks(2)
assert(assert(t.item_at(2, 2, "phase_lance")).state == "pig", "secondary gesture wraps vacuum -> pig")

-- Pick up, switch back to vacuum, and start flushing at (2, 1) from (2, 2).
pickup(p2, 2, 2, "phase_lance")
for _ = 1, 3 do
    t.use_self(p2)
    t.run_ticks(2)
end
local _ = t.messages(p2)
t.click_conduit(p2, 2, 1, pipe2)
-- Cycle 1 (1.0 s for CE phase lance): moves solid + liquid + gas concurrently onto (2, 2).
t.run_seconds(1.2)
assert(flush_rows("phase_flush_solid") == 1, "vacuum cycle 1 moved solid")
assert(flush_rows("phase_flush_liquid") == 1, "vacuum cycle 1 moved liquid")
assert(flush_rows("phase_flush_gas") == 1, "vacuum cycle 1 moved gas")
assert(has_seen_phase(p2, 2, 2, "solid"), "cycle 1 solid ice landed on (2, 2)")
assert(not has_seen_phase(p2, 3, 2, "solid"), "tile (3, 2) has no solid ice before stepping east")
assert(room_liquid_of(2, 2, "ethanol") > 1.0, "cycle 1 ethanol landed on (2, 2)")

-- Step east to (3, 2) (still adjacent to pipe at (2, 1)) mid-cycle 2:
-- cycle 2 discharges onto the new tile (3, 2)!
t.move(p2, "east")
t.run_seconds(0.3)
local mx, my = t.pos(p2)
assert(mx == 3 and my == 2, "expected actor at (3, 2) after stepping east, got (" .. mx .. "," .. my .. ")")
t.run_seconds(1.0)
assert(flush_rows("phase_flush_solid") == 2, "vacuum cycle 2 continued while staying in reach")
assert(has_seen_phase(p2, 3, 2, "solid"), "cycle 2 solid ice redirected to new tile (3, 2)")

-- Walk south out of reach of (2, 1) mid-cycle 3: interrupts cleanly and resets to idle.
local _ = t.messages(p2)
t.move(p2, "south")
t.run_seconds(0.3)
t.move(p2, "south")
t.run_seconds(1.5)
assert(has_message(p2, "stop flushing"), "walking out of reach interrupts the flush")
local solid_after_interrupt = flush_rows("phase_flush_solid")
assert(solid_after_interrupt == 2, "no extra cycle ran after walking out of reach")
t.drop(p2)
t.run_ticks(2)
local drop_x, drop_y = t.pos(p2)
assert(assert(t.item_at(drop_x, drop_y, "phase_lance")).state == "vacuum", "walking out of reach reset lance to idle vacuum")

-- Return to (2, 2), start flushing again, then switch mode mid-cycle: cancels cleanly.
pickup(p2, drop_x, drop_y, "phase_lance")
for _ = 1, 3 do
    local _, cy = t.pos(p2)
    if cy > 2 then
        t.move(p2, "north")
        t.run_seconds(0.3)
    end
end
for _ = 1, 2 do
    local cx, _ = t.pos(p2)
    if cx > 2 then
        t.move(p2, "west")
        t.run_seconds(0.3)
    end
end
t.click_conduit(p2, 2, 1, pipe2)
t.run_seconds(0.4)
t.use_self(p2)
t.run_seconds(1.2)
assert(
    flush_rows("phase_flush_solid") == solid_after_interrupt,
    "mode switch mid-cycle canceled the pending flush"
)
t.drop(p2)
t.run_ticks(2)
assert(assert(t.item_at(2, 2, "phase_lance")).state == "pig", "mode switch left lance in clean idle pig state")

-- Dropping the tool mid-cycle cancels immediately via `entity.location.changed`
-- (before the 1.0 s cycle could expire) and prevents the pending transfer.
pickup(p2, 2, 2, "phase_lance")
t.click_conduit(p2, 2, 1, pipe2)
t.run_seconds(0.4)
local _ = t.messages(p2)
t.drop(p2)
t.run_ticks(2)
assert(assert(t.item_at(2, 2, "phase_lance")).state == "pig", "dropping mid-cycle snapped lance to idle immediately")
t.run_seconds(1.2)
assert(flush_rows("phase_flush_solid") == solid_after_interrupt, "dropping mid-cycle prevented transfer")

-- Same-tick `swap_hands` right after clicking cancels before the first cycle transfers.
pickup(p2, 2, 2, "phase_lance")
t.click_conduit(p2, 2, 1, pipe2)
t.swap_hands(p2)
t.run_seconds(1.3)
assert(flush_rows("phase_flush_solid") == solid_after_interrupt, "same-tick swap_hands canceled off-hand flush")
t.swap_hands(p2)
t.run_ticks(2)
assert(assert(t.examine_held(p2)).sprite == "phase_lance_pig", "same-tick swap_hands reset lance to idle")

-- Mid-cycle `swap_hands` also cancels and resets to idle.
t.click_conduit(p2, 2, 1, pipe2)
t.run_seconds(0.4)
t.swap_hands(p2)
t.run_seconds(1.0)
assert(flush_rows("phase_flush_solid") == solid_after_interrupt, "mid-cycle swap_hands prevented transfer")
t.swap_hands(p2)
t.run_ticks(2)
assert(assert(t.examine_held(p2)).sprite == "phase_lance_pig", "mid-cycle swap_hands reset lance to idle")

-- External task retirement (`t.cancel_tasks`) mid-cycle never leaves a permanent
-- busy lockout (reaped past `expires_tick`) and never throws `TaskCancelFault::NotLive`
-- on subsequent mode cycling.
t.click_conduit(p2, 2, 1, pipe2)
t.run_seconds(0.3)
assert(t.cancel_tasks(t.body_id(p2)) == 1, "external cancel retired the parked flush task")
t.run_seconds(1.6)
local _ = t.messages(p2)
t.click_conduit(p2, 2, 1, pipe2)
t.run_seconds(0.3)
assert(has_message(p2, "start scrubbing solid clogs"), "actor is not permanently locked busy after external cancel")
assert(t.cancel_tasks(t.body_id(p2)) == 1, "external cancel retired the second parked flush task")
t.run_ticks(2)
t.use_self(p2)
t.run_ticks(2)
assert(has_message(p2, "liquid bilge-siphon mode"), "mode switch succeeds cleanly after external task cancel")
assert(#t.script_errors() == 0, "no TaskCancelFault error after external task cancel")

-- ---------------------------------------------------------------------------
-- World 3: Opt-in container template on `canister`, `dewar`, `stationary_tank`,
-- `reflection_chamber`; broken-state refusal; non-opted-in `beaker` exclusion;
-- belt equip and `toolbelt` stow.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "phase flush containers",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "can_n2": (rows: [("n2", 120.0)], temperature_k: 293.15, amount: total),
        "dewar_water": (rows: [("water", 20000.0)], temperature_k: 293.15, amount: total),
        "tank_n2": (rows: [("n2", 150.0)], temperature_k: 293.15, amount: total),
        "chamber_uf6": (rows: [("uf6", 40.0)], temperature_k: 293.15, amount: total),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "#......#",
                "#......#",
                "########",
            ],
            structures: [
                (2, 2, "player_spawn"),
                (1, 1, "canister", "displaced", { "blend": "can_n2" }),
                (2, 1, "dewar", "displaced", { "blend": "dewar_water" }),
                (3, 1, "stationary_tank", { "blend": "tank_n2" }),
                (4, 1, "canister", "broken"),
                (5, 1, "reflection_chamber", { "blend": "chamber_uf6" }),
            ],
            items: [
                (1, 2, "gas_bleeder"),
                (3, 2, "bilge_siphon"),
                (4, 2, "solid_scrubber"),
                (4, 3, "wrench"),
                (5, 2, "beaker"),
                (2, 3, "toolbelt"),
            ],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
        "........",
    ],
)]==],
    7
)

local p3 = t.join()
t.tick()

-- Empty-hand click on opted-in canister still opens its vessel panel (fallback intact).
t.click(p3, 1, 1, assert(t.target_at(p3, 1, 1, "canister")))
t.run_ticks(2)
assert(ui_controls.state(p3) ~= nil, "empty-hand click on opted-in canister still opens its inspector panel")

-- 3a. Gas bleeder flushes `canister` at (1, 1) and `stationary_tank` at (3, 1).
pickup(p3, 1, 2, "gas_bleeder")
local can_before = assert(t.vessel_at(1, 1, "canister")).moles
assert(can_before > 100.0, "canister starts charged")
t.click(p3, 1, 1, assert(t.target_at(p3, 1, 1, "canister")))
t.run_seconds(5.0)
assert(assert(t.vessel_at(1, 1, "canister")).moles < 0.01, "gas bleeder emptied canister")

step(p3, "east")
assert(assert(t.vessel_at(3, 1, "stationary_tank")).moles > 100.0, "stationary tank starts charged")
t.click(p3, 3, 1, assert(t.target_at(p3, 3, 1, "stationary_tank")))
t.run_seconds(5.5)
local tank_after = assert(t.vessel_at(3, 1, "stationary_tank")).moles
assert(
    tank_after < 0.01,
    "gas bleeder emptied stationary tank, got " .. tostring(tank_after) .. " msgs: " .. table.concat(t.messages(p3), " | ")
)

-- Broken canister at (4, 1) refuses flushing cleanly.
local _ = t.messages(p3)
t.click(p3, 4, 1, assert(t.target_at(p3, 4, 1, "canister")))
t.run_ticks(4)
assert(has_message(p3, "ruptured"), "broken canister refuses phase flushing")

-- Belt equip works on `gas_bleeder` (worn_gas_bleeder).
t.equip(p3)
t.run_ticks(2)
assert(t.examine_worn(p3, "belt") ~= nil, "gas bleeder equips onto the belt slot")
t.unequip(p3, "belt")
t.run_ticks(2)
t.drop(p3)
t.run_ticks(2)

-- 3b. Bilge siphon flushes liquid `dewar` at (2, 1) across multiple cycles.
pickup(p3, 3, 2, "bilge_siphon")
step(p3, "west")
assert(assert(t.vessel_at(2, 1, "dewar")).moles > 15000.0, "dewar starts charged with water")
t.click(p3, 2, 1, assert(t.target_at(p3, 2, 1, "dewar")))
t.run_seconds(4.0)
local dewar_after = assert(t.vessel_at(2, 1, "dewar")).moles
assert(
    dewar_after < 5.0,
    "bilge siphon drained liquid water from dewar (only headspace vapor left), got " .. tostring(dewar_after)
)
assert(room_liquid_of(2, 2, "water") > 1.0, "dewar water landed on actor tile")
t.drop(p3)
t.run_ticks(2)

-- 3c. Solid scrubber flushes solid UF6 out of `reflection_chamber` at (5, 1).
step(p3, "east")
step(p3, "east")
pickup(p3, 4, 2, "solid_scrubber")
local chamber_before = assert(t.vessel_at(5, 1, "reflection_chamber")).moles
assert(chamber_before > 30.0, "reflection chamber starts with solid UF6")
local _ = t.messages(p3)
t.click(p3, 5, 1, assert(t.target_at(p3, 5, 1, "reflection_chamber")))
t.run_seconds(2.5)
local chamber_after = assert(t.vessel_at(5, 1, "reflection_chamber")).moles
assert(
    has_message(p3, "finish scrubbing the solid matter"),
    "solid scrubber finished clearing solid UF6 from reflection chamber"
)
assert(
    chamber_after < 15.0,
    "solid scrubber removed solid UF6 leaving only sublimed vapor, got " .. tostring(chamber_after)
)
assert(has_seen_phase(p3, 4, 2, "solid"), "scrubbed UF6 frost landed on actor tile (4, 2)")

-- 3d. Non-opted-in vessel (`beaker` at (5, 2)) is NOT flushed by phase tools.
-- Occupy the off-hand so clicking the loose beaker tests receiver dispatch
-- rather than picking it up into an empty hand.
t.swap_hands(p3)
t.run_ticks(2)
pickup(p3, 4, 3, "wrench")
t.swap_hands(p3)
t.run_ticks(2)
assert(t.charge({ x = 5, y = 2 }, "salt", 10.0, { phase = "solid", temperature = 293.15 }))
local beaker_before = assert(t.vessel_at(5, 2, "beaker")).moles
local solid_before_beaker = flush_rows("phase_flush_solid")
assert(beaker_before > 5.0, "beaker holds solid salt")
local _ = t.messages(p3)
t.click(p3, 5, 2, assert(t.target_at(p3, 5, 2, "beaker")))
t.run_seconds(2.0)
assert(
    flush_rows("phase_flush_solid") == solid_before_beaker,
    "non-opted-in beaker triggered no phase flush transfer"
)
assert(
    math.abs(assert(t.vessel_at(5, 2, "beaker")).moles - beaker_before) < 0.01,
    "non-opted-in beaker kept its solid salt untouched"
)
t.swap_hands(p3)
t.run_ticks(2)
t.drop(p3)
t.run_ticks(2)
t.swap_hands(p3)
t.run_ticks(2)

-- 3e. Stowing a phase tool inside a `toolbelt` works (`stowed_sprite`).
step(p3, "west")
step(p3, "west")
-- Hold solid_scrubber in left hand, equip toolbelt on belt, drop one tool to make a slot, then store.
t.swap_hands(p3)
t.run_ticks(2)
pickup(p3, 2, 3, "toolbelt")
t.equip(p3)
t.run_ticks(2)
t.take_from(p3, "belt", 1)
t.run_ticks(2)
t.drop(p3)
t.run_ticks(2)
t.swap_hands(p3)
t.run_ticks(2)
t.store(p3, "belt")
t.run_ticks(2)
local stowed_found = false
for _, item_id in t.stored(p3, "belt") do
    if item_id == "solid_scrubber" then
        stowed_found = true
        break
    end
end
assert(stowed_found, "solid scrubber stowed cleanly into the toolbelt")

assert(#t.script_errors() == 0, "no script errors during phase flush spec")
