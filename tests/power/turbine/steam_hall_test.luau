-- A turbine set in the wall between a sealed steam hall and open space,
-- with a control room beside it (`tests/maps/steam_hall.ron`). The run
-- spends the hall: watts and hall pressure fall together for minutes, and
-- none of the steam or its heat reaches the control room.
t.world_file("steam_hall.ron", 7)
t.join()
t.tick()

local HALL = { x = 5, y = 4 }
local ROOM = { x = 12, y = 6 }
local CORE = { x = 12, y = 4 }

local function watts(): number
    local core = assert(t.structure_at(CORE.x, CORE.y), "the core stands")
    return assert(t.bus_supply(core.entity), "the core feeds a bus")
end
local function hall_pressure(): number
    return assert(t.room_pressure(HALL.x, HALL.y), "the hall holds gas")
end

local room_kpa = assert(t.room_pressure(ROOM.x, ROOM.y), "the control room holds air")
local room_k = assert(t.room_temperature(ROOM.x, ROOM.y), "the control room has a temperature")
local full = hall_pressure()

t.run_seconds(10)
local early = watts()
assert(early > 100000, `a full hall drives the turbine hard: {early} W`)

t.run_seconds(120)
local late = watts()
local spent = hall_pressure()
assert(late > 20000, `the turbine still runs two minutes on: {late} W`)
assert(late < early * 0.8, `watts fall as the hall empties: {early} W to {late} W`)
assert(spent < full * 0.8, `the run spends the hall: {full} kPa to {spent} kPa`)

local kpa = assert(t.room_pressure(ROOM.x, ROOM.y), "the control room still holds air")
local kelvin = assert(t.room_temperature(ROOM.x, ROOM.y), "the control room still has a temperature")
assert(math.abs(kpa - room_kpa) < 1, `the control room keeps its air: {room_kpa} kPa to {kpa} kPa`)
assert(math.abs(kelvin - room_k) < 1, `the control room keeps its temperature: {room_k} K to {kelvin} K`)
