local ui_controls = require("@helpers/ui_controls")

-- Spilling: a beaker tipped out onto the deck empties, and what was in
-- it becomes matter standing in that tile — not vapor, and not a
-- second system bolted beside the air.
t.world(
    [==[(
    name: "spill room",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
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
            items: [(1, 1, "beaker.libital")],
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

local p = t.join()
t.tick()

local beaker = assert(t.target_at(p, 1, 1, "beaker.libital"))
local function total(handle)
    local contents = t.contents(handle)
    assert(contents ~= nil, "that is a vessel")
    local n = 0
    for _, moles in pairs(contents) do
        n = n + moles
    end
    return n
end

t.click(p, 1, 1, beaker) -- pick it up
t.tick()
assert(math.abs(total(beaker) - 0.35) < 1e-9, "a full beaker")

-- What the room is breathing before anything is tipped into it.
local before = t.room_gas(2, 1)
local gas_before = 0
for _, moles in pairs(assert(before)) do
    gas_before = gas_before + moles
end

t.click_tile(p, 2, 1) -- the deck beside you, with the beaker in hand
t.tick()
assert(math.abs(total(beaker)) < 1e-9, ("the beaker is empty, got %g"):format(total(beaker)))

-- A puddle is a LIQUID in that tile's cell: the room's gas load is
-- exactly what it was, because nothing gasified.
local after = t.room_gas(2, 1)
local gas_after = 0
for _, moles in pairs(assert(after)) do
    gas_after = gas_after + moles
end
assert(
    math.abs(gas_after - gas_before) < 1e-6,
    ("the air is unchanged: %g -> %g"):format(gas_before, gas_after)
)

local function spill_rows(): { SpecLedgerRow }
    local found: { SpecLedgerRow } = {}
    for _, row in ipairs(t.ledger_rows("matter_moved")) do
        if row.reason == "spill" then
            table.insert(found, row)
        end
    end
    return found
end

local rows = spill_rows()
assert(#rows == 1, ("one spill on the record, got %d"):format(#rows))
assert(math.abs(ui_controls.number(rows[1].moles) - 0.35) < 1e-9, "the row names the whole beaker")
local spill_pos = assert(rows[1].pos, "the spill records its landing tile")
assert(
    spill_pos[1] == 2 and spill_pos[2] == 1 and rows[1].to == "(2, 1)",
    "and the tile it landed on"
)
assert(rows[1].actor.kind == "script", "attributed to the file that asked")

-- An empty beaker has nothing left to tip out: the gesture is refused
-- and writes no second row.
t.click_tile(p, 2, 1)
t.tick()
assert(#spill_rows() == 1, "the empty beaker spilled nothing")

-- ---------------------------------------------------------------
-- AND THEN IT DRIES.
--
-- A puddle is matter standing in a cell, so it does what matter in a
-- cell does: the water in it evaporates into the room until the air
-- above it is saturated (docs/MATTER.md section 5). Before Effort G a
-- spill was permanent -- the phase step boiled above the boiling point
-- and condensed everything below it, and 293 K is below it, so a
-- puddle could only ever grow.
--
-- The libital beside it does not move, and that is the other half of
-- the claim: an unmodeled substance has no vapor pressure and no curve to
-- transition on, so it stays on the deck. Water dries; the drug it was
-- carrying is still there when it has.
-- ---------------------------------------------------------------
local function vapor(key: string)
    local gases = t.room_gas(2, 1)
    return (gases and gases[key]) or 0
end

assert(vapor("water") < 1e-9, "nothing has evaporated yet")
t.run_seconds(120)
local dried = vapor("water")
assert(dried > 1e-4, "the puddle is drying into the room: " .. dried .. " mol")
assert(dried < 0.20, "and it cannot dry past what was spilled: " .. dried .. " mol")
assert(vapor("libital") < 1e-9, "the drug in it has nowhere to go")
