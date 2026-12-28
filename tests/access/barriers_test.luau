-- A wired access point's button reaches barriers and firelocks through DiSL.
local clock = require("@helpers/clock")

local PRESET_BUTTON_X = 5
local PRESET_BUTTON_Y = 1
local TEST_BUTTON_X = 6
local TEST_BUTTON_Y = 2
local AIRLOCK_X = 1
local PRESET_BLAST_X = 2
local PRESET_SHUTTERS_X = 3
local FIRELOCK_X = 7
local BLAST_X = 9
local SHUTTERS_X = 11
local UNPOWERED_X = 12
local Y = 1

local function door(x: number): SpecDoorState
    return assert(t.door_at(x, Y), "a barrier occupies its map tile")
end

local function press(player: number, x: number, y: number): ()
    t.click(player, x, y, assert(t.target_at(player, x, y, "airlock_button")))
end

local function picture(player: number, x: number, prototype: string): string
    local target = assert(t.target_at(player, x, Y, prototype))
    return assert(t.seen(player, target).layers[1], "the leaf is visible").sprite
end

local function chest_brute(player: number): number
    local parts = assert(t.parts(player))
    return parts.chest.brute :: number
end

t.world_file("barriers.ron", 0)
local operator = t.join("engineer")
local blast_rider = t.join("assistant")
local shutter_rider = t.join("medic")
t.run_seconds(1)

assert(door(PRESET_BLAST_X).powered and door(PRESET_SHUTTERS_X).powered, "the shipped preset doors have power")
assert(door(BLAST_X).powered and door(SHUTTERS_X).powered, "the test circuit feeds both door profiles")
assert(not door(UNPOWERED_X).powered, "the isolated blast door has no power")
assert(door(PRESET_BLAST_X).open and not door(PRESET_SHUTTERS_X).open, "the preset pair starts mixed")
assert(door(BLAST_X).open and not door(SHUTTERS_X).open, "the test pair starts mixed")
assert(door(FIRELOCK_X).powered and door(FIRELOCK_X).open, "the linked firelock starts raised")

-- The two buttons are beside the operator and one another. The shipped preset
-- sends toggle to every linked barrier without asking for a state snapshot.
press(operator, PRESET_BUTTON_X, PRESET_BUTTON_Y)
t.run_seconds(3)
assert(not door(PRESET_BLAST_X).open and door(PRESET_SHUTTERS_X).open, "the shipped preset toggles a mixed pair")
assert(door(AIRLOCK_X).powered and not door(AIRLOCK_X).open, "the preset leaves a linked airlock alone")
assert(#t.ledger_rows("DoorOperation") == 2, "only the two linked barriers received motor orders")

-- A shut shutter ignores bare hands and bumps.
t.click(shutter_rider, SHUTTERS_X, Y, assert(t.target_at(shutter_rider, SHUTTERS_X, Y, "shutters")))
t.run_seconds(1.5)
assert(not door(SHUTTERS_X).open, "a bare hand cannot open the shutter")
t.move(shutter_rider, "east")
t.run_seconds(1.5)
local rider_x, rider_y = t.pos(shutter_rider)
assert(rider_x == 10 and rider_y == Y, "the closed shutter blocks the bump")
assert(not door(SHUTTERS_X).open and not door(SHUTTERS_X).moving, "the bump leaves the shutter shut")

-- The first test-controller request issues `toggle` blindly to every linked
-- barrier and firelock. Both firelock cards share this controller. The
-- physical leaf must toggle once and return one completion with its guest ID.
t.sounds(blast_rider)
t.sounds(shutter_rider)
press(operator, TEST_BUTTON_X, TEST_BUTTON_Y)
for _ = 1, t.tick_hz() do
    t.run_ticks(1)
    if door(BLAST_X).moving then
        break
    end
end
assert(door(BLAST_X).moving and door(SHUTTERS_X).moving, "the same broadcast starts both leaves")
assert(picture(blast_rider, BLAST_X, "blast_door") == "door_loading_closing", "blast door closing animation")
assert(picture(shutter_rider, SHUTTERS_X, "shutters") == "shutters_opening_e", "shutters open in their mapped direction")
t.run_ticks(clock.deadline_ticks(1.1))
assert(not door(BLAST_X).moving and door(SHUTTERS_X).moving, "only the blast door has reached rest at 1.1 s")
t.run_ticks(clock.deadline_ticks(1.388) - clock.deadline_ticks(1.1))
assert(not door(SHUTTERS_X).moving, "the shutters finish at 1.388 s")
assert(table.find(t.sounds(blast_rider), "blastdoor"), "the blast door motor is audible")
assert(table.find(t.sounds(shutter_rider), "shutter"), "the shutter motor is audible")
t.run_seconds(1)
assert(not door(BLAST_X).open and door(SHUTTERS_X).open, "toggle reverses each mixed state")
assert(not door(FIRELOCK_X).open and not door(FIRELOCK_X).latches.alarm, "a toggle closes without an alarm")
assert(not door(UNPOWERED_X).open, "an unpowered barrier refuses the toggle")
local refused = 0
for _, row in t.ledger_rows("DoorOperation") do
    if not row.success then
        refused += 1
    end
end
assert(refused == 1, "the unpowered barrier records one refused operation")

-- The guest requires four correlated replies before the next press can
-- issue an explicit open. The powered leaves then hold their position.
press(operator, TEST_BUTTON_X, TEST_BUTTON_Y)
t.run_seconds(3)
assert(door(BLAST_X).open and door(SHUTTERS_X).open, "after all toggle replies, open reaches both powered barriers")
assert(not door(UNPOWERED_X).open, "open cannot move the unpowered barrier")
t.run_seconds(8)
assert(door(BLAST_X).open and door(SHUTTERS_X).open, "open barriers hold without autoclose")
assert(door(FIRELOCK_X).open, "the firelock also holds an explicit button open")

-- Put one person in each leaf. The close order hurts each once and then shuts.
t.move(blast_rider, "east")
t.move(shutter_rider, "east")
t.run_ticks(2)
local blast_x, blast_y = t.pos(blast_rider)
local shutters_x, shutters_y = t.pos(shutter_rider)
assert(blast_x == BLAST_X and blast_y == Y, "the first person stands inside the blast door")
assert(shutters_x == SHUTTERS_X and shutters_y == Y, "the second person stands inside the shutters")

press(operator, TEST_BUTTON_X, TEST_BUTTON_Y)
t.run_seconds(0.8)
assert(door(BLAST_X).moving and door(SHUTTERS_X).moving, "both occupied barriers are closing")
assert(chest_brute(blast_rider) == 0 and chest_brute(shutter_rider) == 0, "neither crushes before coming to rest")
t.run_seconds(2.2)
assert(not door(BLAST_X).open and not door(SHUTTERS_X).open, "close shuts both occupied barriers")
assert(not door(FIRELOCK_X).open, "an explicit button close lowers the firelock")
assert(chest_brute(blast_rider) == 20 and chest_brute(shutter_rider) == 20, "each successful close deals 20 chest brute")
assert(assert(t.body(blast_rider)).posture == "lying", "the blast door knockdown lasts after the close")
assert(assert(t.body(shutter_rider)).posture == "lying", "the shutters knockdown lasts after the close")
local crushed = t.ledger_rows("lunatic/tfs:door_crushed")
assert(#crushed == 2, "one crush is recorded for each occupied barrier")

-- A second native close on already shut leaves is satisfied and cannot crush
-- either person again.
local before_retry = #t.ledger_rows("DoorOperation")
press(operator, TEST_BUTTON_X, TEST_BUTTON_Y)
t.run_seconds(3)
assert(#t.ledger_rows("DoorOperation") == before_retry + 4, "the repeat close reached all four leaves")
assert(not door(BLAST_X).moving and not door(SHUTTERS_X).moving, "a satisfied close starts no motion")
assert(#t.ledger_rows("lunatic/tfs:door_crushed") == 2, "a satisfied close does not repeat crush damage")
assert(chest_brute(blast_rider) == 20 and chest_brute(shutter_rider) == 20, "both bodies retain one 20-brute hit")
assert(#t.script_errors() == 0, "the controller and door handlers finish cleanly")
