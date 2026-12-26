local ignition_room = require("@helpers/ignition_room")

-- A lit source starts a fire only when a fuel on the clicked tile is
-- within its reaction window. A fire that has burned keeps its latch
-- while fuel and air remain and its temperature is above the ceiling.
local TILE = table.freeze({ x = 2, y = 1 })
local ETHANOL_FLOOR_K, ETHANOL_CEILING_K = 250, 312
local CRYO_K = 94
local ETHANE_POOL = '("ethane:liquid", 20.0),'
local ETHANOL_VAPOR = '("ethanol:gas", 3.0),'
-- Both tiles together hold less ethanol than the vapor gate requires.
local DILUTE_ETHANOL = '("ethanol:liquid", 0.004), ("water:liquid", 400.0),'
local IGNITE_MESSAGE = "The flame catches in the air."

local function room_with_burner(temperature_k: number, fuel_rows: string): number
    local player = ignition_room.build({
        rows = { "####", "#..#", "####" },
        spawn = { x = 1, y = 1 },
        items = '(2, 1, "burner"),',
        spills = {
            { x = 1, y = 1, fuel_rows = fuel_rows, temperature_k = temperature_k },
            { x = TILE.x, y = TILE.y, fuel_rows = fuel_rows, temperature_k = temperature_k },
        },
    })
    ignition_room.take_lit_burner(player, TILE.x, TILE.y)
    assert(ignition_room.oxygen_gas(TILE.x, TILE.y) >= ignition_room.OXYGEN_FLOOR_MOL, "the target has oxygen")
    return player
end

local function target_kelvin(): number
    return assert(t.room_temperature(TILE.x, TILE.y), "the target has a matter cell")
end

local function refused_click(player: number): ()
    ignition_room.touch(player, TILE.x, TILE.y)
    assert(#ignition_room.latch_rows() == 0, "the click leaves no latch, even initially")
    assert(not ignition_room.said(player, IGNITE_MESSAGE), "the player hears no success")
end

-- A cold ethanol pool leaves no spark behind.
do
    local player = room_with_burner(240, string.format('("ethanol:liquid", %.4f),', ignition_room.POOL_MOL))
    assert(target_kelvin() < ETHANOL_FLOOR_K, "the pool is below ethanol's reaction floor")
    assert(ignition_room.ethanol_liquid_ml(TILE.x, TILE.y) > 0, "ethanol is present")
    refused_click(player)
    t.use_self(player)
    t.tick()
    t.run_seconds(10)
    assert(#t.ledger_rows("IgnitionAt") == 0, "the cold pool never lit")
end

-- The hot ethanol refuses the click. With methane in the same tile, the
-- next click finds an eligible fuel after skipping the ethanol.
do
    local player = room_with_burner(350, ETHANOL_VAPOR)
    assert(target_kelvin() > ETHANOL_CEILING_K, "the vapor is above ethanol's reaction ceiling")
    assert(ignition_room.ethanol_gas(TILE.x, TILE.y) >= ignition_room.FUEL_FLOOR_MOL, "ethanol vapor is present")
    refused_click(player)

    assert(t.foul_room(TILE.x, TILE.y, "methane", 8.0), "a methane leak reaches the same tile")
    local gas = assert(t.room_gas(TILE.x, TILE.y), "the target holds gas")
    assert((gas.methane or 0) >= ignition_room.FUEL_FLOOR_MOL, "methane is present")
    assert((gas.o2 or 0) >= ignition_room.OXYGEN_FLOOR_MOL, "oxygen is still present")
    assert((gas.ethanol or 0) >= ignition_room.FUEL_FLOOR_MOL, "ethanol vapor is still present")
    assert(target_kelvin() > ETHANOL_CEILING_K, "the mixture is still too hot for ethanol")
    ignition_room.touch(player, TILE.x, TILE.y)
    local first = assert(ignition_room.latch_edges(true)[1], "methane gave the click a latch")
    local latched = ignition_room.tile_of(first)
    assert(latched.x == TILE.x and latched.y == TILE.y, "the mixture catches on the clicked tile")
    assert(ignition_room.said(player, IGNITE_MESSAGE), "this click tells the player it caught")
end

-- At 94 K a liquid ethane pool with oxygen is below its reaction window.
do
    local player = room_with_burner(CRYO_K, ETHANE_POOL)
    assert(math.abs(target_kelvin() - CRYO_K) < 1, "the chilled ethane pool is near 94 K")
    local liquid = assert(t.room_liquid(TILE.x, TILE.y), "the target holds a pool")
    assert((liquid.ethane or 0) > 0, "liquid ethane is present")
    refused_click(player)
end

-- Dilute ethanol can take a latch while its vapor stays below the fuel
-- floor. The latch expires after the grace period if no reaction starts.
do
    local player = room_with_burner(293.15, DILUTE_ETHANOL)
    local tile_key = ignition_room.tile_key(TILE.x, TILE.y)
    ignition_room.touch(player, TILE.x, TILE.y)
    assert(ignition_room.latched_tiles()[tile_key], "liquid ethanol takes the latch")
    t.use_self(player)
    t.tick()

    t.run_seconds(3)
    assert(ignition_room.latched_tiles()[tile_key], "the unfired latch lasts through its first tending visit")
    t.run_seconds(5)
    assert(not ignition_room.latched_tiles()[tile_key], "the unfired latch expires")
    local kelvin = target_kelvin()
    assert(kelvin >= ETHANOL_FLOOR_K and kelvin <= ETHANOL_CEILING_K, "the solution remains in the window")
    assert(ignition_room.oxygen_gas(TILE.x, TILE.y) >= ignition_room.OXYGEN_FLOOR_MOL, "oxygen remains")
    assert(ignition_room.ethanol_liquid_ml(TILE.x, TILE.y) > 0, "ethanol remains in the solution")
    assert(ignition_room.ethanol_gas(TILE.x, TILE.y) < ignition_room.FUEL_FLOOR_MOL, "there was too little vapor to burn")
    assert(#t.ledger_rows("IgnitionAt") == 0, "the latch expired without ever burning")
end

-- Heat an established ethanol fire past its ceiling after removing the
-- source. Its tending task must keep the latch while the reaction pauses.
do
    local player = room_with_burner(305, ETHANOL_VAPOR)
    ignition_room.touch(player, TILE.x, TILE.y)
    local started = ignition_room.run_until(5, 0.25, function()
        return #t.ledger_rows("IgnitionAt") > 0
    end)
    assert(started ~= nil, "the vapor caught inside ethanol's window")
    t.use_self(player)
    t.tick()

    t.set_environment({ sink_k = 1000, insolation = 0 })
    local warmed = ignition_room.run_until(120, 1, function()
        return target_kelvin() > ETHANOL_CEILING_K + 2
    end)
    assert(warmed ~= nil, "the hot environment paused the ethanol reaction")
    t.run_seconds(5)
    assert(target_kelvin() > ETHANOL_CEILING_K, "the fire stayed above its reaction window")
    assert(ignition_room.oxygen_gas(TILE.x, TILE.y) >= ignition_room.OXYGEN_FLOOR_MOL, "air remains")
    assert(ignition_room.ethanol_gas(TILE.x, TILE.y) >= ignition_room.FUEL_FLOOR_MOL, "ethanol vapor remains")
    assert(ignition_room.latched_tiles()[ignition_room.tile_key(TILE.x, TILE.y)], "the established fire stays latched")
end
