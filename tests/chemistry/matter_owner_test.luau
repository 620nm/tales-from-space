local composition = require("@helpers/composition")

local ui_controls = require("@helpers/ui_controls")

-- One transfer, three far ends: a beaker poured into another vessel,
-- drunk from, and tipped onto the deck are one primitive underneath
-- (`Sim::move_matter`, sim/owner/ops.rs), differing only in which owner
-- is named.
--
-- What makes this worth a spec rather than a comment is the second
-- claim underneath it: the three gestures call `sim.matter.transfer`
-- with explicit `reason` tags (`"pour"`, `"drink"`, `"spill"`), and
-- each carries its own channel/overflow policy. So the round ledger
-- records `matter_moved` rows with `"pour"`, `"drink"` and `"spill"`
-- because the file said which gesture it was making rather than because
-- the engine guessed from the pair of owners.
--
-- The third gesture is the one that had no general form before: the far
-- end of a transfer is the ROOM over a tile (`sim.cell(x, y)`), which
-- is a body of matter like any other. What lands there is ordinary
-- matter from the instant it exists — so the last leg of this spec
-- waits, and watches the puddle dry into the air above it.
t.world(
    [==[(
    name: "owner bench",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "#....#",
                "######",
            ],
            structures: [(2, 1, "player_spawn")],
            items: [
                (1, 1, "beaker.libital"),
                (3, 1, "beaker"),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==],
    0
)

local p = t.join()
t.tick()

local full = assert(t.target_at(p, 1, 1, "beaker.libital"))
local empty = assert(t.target_at(p, 3, 1, "beaker"))

local function total(handle)
    local contents = t.contents(handle)
    assert(contents ~= nil, "that is a vessel")
    local n = 0
    for _, moles in pairs(contents) do
        n = n + moles
    end
    return n
end

local function close(got: number, want: number, what: string): ()
    assert(math.abs(got - want) < 1e-9, ("%s: wanted %g, got %g"):format(what, want, got))
end

close(total(empty), 0, "the bare beaker ships empty")

-- ---- owner: another vessel --------------------------------------------
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "beaker.libital"))) -- pick the full one up
t.tick()
close(total(full), 0.35, "the libital beaker ships full")

t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "beaker")))
t.tick()
close(total(empty), 0.25, "a transfer into a vessel moves what it says")
close(total(full), 0.10, "and the source is down by exactly that")

local function matter_rows(reason: string): { SpecLedgerRow }
    local found: { SpecLedgerRow } = {}
    for _, row in ipairs(t.ledger_rows("matter_moved")) do
        if row.reason == reason then
            table.insert(found, row)
        end
    end
    return found
end

local poured = matter_rows("pour")
assert(#poured == 1, ("one pour on the record, got %d"):format(#poured))
close(ui_controls.number(poured[1].moles), 0.25, "the row names what moved")
assert(poured[1].actor.kind == "script", "attributed to the file that asked")

-- ---- owner: a body's blood --------------------------------------------
-- The same call with the far end named as a MOB: liquid out of a held
-- vessel into a bloodstream is drinking, tagged by the caller's reason.
composition.click_deck(p, 2, 1)
t.tick()
close(total(full), 0.05, "a swig takes 0.05 mol")
local drank = matter_rows("drink")
assert(#drank == 1, ("one swig on the record, got %d"):format(#drank))
close(ui_controls.number(drank[1].moles), 0.05, "and the row names the mouthful")

-- ---- owner: the room over a tile --------------------------------------
-- The far end nothing but a spill could name before. `sim.cell(x, y)` is
-- a body of matter like any other, so "tip it out" is the one transfer
-- with a tile on the end of it.
local function vapor(key: string): number
    local gases = t.room_gas(2, 2)
    return (gases and gases[key]) or 0
end
local gas_before = vapor("water")

t.click_tile(p, 2, 2)
t.tick()
close(total(full), 0, "the beaker is empty")

local spilled = matter_rows("spill")
assert(#spilled == 1, ("one spill on the record, got %d"):format(#spilled))
close(ui_controls.number(spilled[1].moles), 0.05, "the row names the remainder")
local spill_tile = assert(spilled[1].pos, "the spill records its landing tile")
assert(
    spill_tile[1] == 2 and spill_tile[2] == 2 and spilled[1].to == "(2, 2)",
    "and the tile it landed on"
)

-- Nothing gasified on the way down: what a transfer deposits in a cell
-- arrives in the phase it left in.
close(vapor("water"), gas_before, "the air over the tile is unchanged")

-- ...and then it behaves like matter, because it IS matter: the water
-- in the puddle evaporates into the room until the air above it is
-- saturated (docs/MATTER.md section 5). A deposit that had gone into
-- some second system beside the air could not do this.
t.run_seconds(120)
local dried = vapor("water")
assert(dried > gas_before, "the puddle is drying into the room: " .. dried .. " mol")

-- ---- and the refusals are still native --------------------------------
-- An empty vessel has nothing to give, whichever owner is on the far
-- end, and a refusal writes no second row.
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "beaker")))
t.tick()
t.click_tile(p, 2, 2)
t.tick()
assert(#matter_rows("spill") == 1, "the empty beaker spilled nothing")
