local clock = require("@helpers/clock")
local composition = require("@helpers/composition")

-- SIX GESTURES OVER ONE TRANSFER, and the six reasons they leave behind.
--
-- Every gesture below moves matter through `sim.matter.transfer`
-- (`Sim::move_matter`, sim/owner/ops.rs) and records a `matter_moved`
-- row tagged with the content file's `reason` -- `"pour"`, `"drink"`,
-- `"spill"`, `"fill"`, `"inject"`, or `nil` for an untagged draw.
--
-- The reason is what this spec is about, because the row is the half a
-- player never sees and an admin lives in. A swig and a needleful both
-- end in a bloodstream; charging a bottle off a canister and tipping a
-- beaker into it are both vessel to vessel. Inferring the gesture from
-- the pair of owners could not tell either apart. Naming the reason on
-- `matter_moved` can, and these six rows are that claim in one bench.
t.world(
    [==[(
    name: "verb bench",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "#......#",
                "########",
            ],
            items: [
                (1, 1, "beaker.libital"),
                (2, 1, "beaker"),
                (3, 1, "bottle"),
                (4, 1, "syringe"),
                (4, 1, "beaker.libital"),
            ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "medic" }),
                (5, 1, "player_spawn", { "jobs": "assistant" }),
                (3, 2, "canister"),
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
    0
)

local medic = t.join("medic")
local patient = t.join("assistant")
t.run_ticks(3)

local full = assert(t.target_at(medic, 1, 1, "beaker.libital"))
local jar = assert(t.target_at(medic, 3, 1, "bottle"))
local syringe = assert(t.target_at(medic, 4, 1, "syringe"))

local function take(p, x, y, id)
    if t.hands(p).held ~= nil then
        t.drop(p)
        t.tick()
    end
    t.click(p, x, y, id)
    t.run_ticks(2)
end
local function walk(p, dir)
    t.move(p, dir)
    t.run_ticks(3)
end
local function moved_rows(reason: string?): { SpecLedgerRow }
    local found: { SpecLedgerRow } = {}
    for _, row in ipairs(t.ledger_rows("matter_moved")) do
        if row.reason == reason then
            table.insert(found, row)
        end
    end
    return found
end
local function rows(reason: string?): number
    return #moved_rows(reason)
end

-- ---- pour: vessel to vessel ------------------------------------------
take(medic, 1, 1, full)
t.click(medic, 2, 1, assert(t.target_at(medic, 2, 1, "beaker")))
t.run_ticks(2)
assert(rows("pour") == 1, ("one pour, got %d"):format(rows("pour")))

-- ---- drink: vessel to the bloodstream of whoever holds it ------------
-- A click on your own tile with a beaker in hand moves matter through
-- `channel = "circulation"` with `reason = "drink"`.
composition.click_deck(medic, 1, 1)
t.run_ticks(2)
assert(rows("drink") == 1, ("one swig, got %d"):format(rows("drink")))

-- ---- spill: vessel to the deck ---------------------------------------
t.click_tile(medic, 1, 2)
t.run_ticks(2)
assert(rows("spill") == 1, ("one spill, got %d"):format(rows("spill")))
local puddle = moved_rows("spill")[1]
local spill_pos = assert(puddle.pos, "the spill records its landing tile")
assert(
    spill_pos[1] == 1 and spill_pos[2] == 2 and puddle.to == "(1, 2)",
    "on the tile it was tipped onto"
)

-- ---- fill: a line into a vessel, gas only ----------------------------
-- Charging a bottle off a canister is vessel to vessel exactly as a
-- pour is, and it is NOT a pour: it moves the gas phase and records
-- `reason = "fill"`, because "who took this out of the loop" is a
-- question worth being able to ask of a round log.
local can = t.target_at(medic, 3, 2)
assert(can ~= nil, "a canister stands on the deck")
assert(t.charge({ x = 3, y = 2 }, "o2", 2000.0), "the canister takes a charge")
t.tick()
walk(medic, "east")
walk(medic, "east")
take(medic, 3, 1, jar)
assert(t.hands(medic).held == "bottle", "the bottle is in hand")
t.click(medic, 3, 2, assert(t.target_at(medic, 3, 2)))
t.run_ticks(2)
assert(rows("fill") == 1, ("one charge, got %d"):format(rows("fill")))
assert(rows("pour") == 1, "and it did not pass itself off as a pour")

-- ---- transfer: the generic, for a gesture with no reason -------------
-- A syringe SUCKS. That is not one of the five named reasons and the
-- file does not pretend it is: the draw leaves `reason` nil on its
-- `matter_moved` row.
walk(medic, "east")
take(medic, 4, 1, syringe)
assert(t.hands(medic).held == "syringe", "the syringe is in hand")
t.click(medic, 4, 1, assert(t.target_at(medic, 4, 1, "beaker.libital")))
t.run_ticks(2)
assert(rows(nil) == 1, ("one draw, got %d"):format(rows(nil)))
assert(rows("pour") == 1, "a draw is not a pour")
assert(rows("drink") == 1, "and it is not a drink either")

-- ---- inject: through a needle, into a bloodstream --------------------
-- The far end is the same bloodstream a swig reaches, and its reason is
-- `"inject"`, not `"drink"`.
t.use_self(medic)
t.run_ticks(2)
t.click(medic, 5, 1, t.body_target(medic, patient))
t.run_ticks(2)
assert(rows("inject") == 0, "the needle parks before it lands")
t.run_ticks(clock.deadline_ticks(3) + 2) -- tg's CHEM_INTERACT_DELAY, three seconds, plus two observation ticks
assert(rows("inject") == 1, ("one injection, got %d"):format(rows("inject")))
assert(rows("drink") == 1, "a needle is not a mouthful")

-- Six gestures, six `matter_moved` rows, and every one of them tagged
-- by the reason the content file supplied rather than guessed from the
-- pair of owners.
assert(rows("pour") == 1 and rows("drink") == 1 and rows("spill") == 1)
assert(rows("fill") == 1 and rows(nil) == 1 and rows("inject") == 1)
assert(#t.ledger_rows("matter_moved") == 6, "six gestures, six matter_moved rows total")
