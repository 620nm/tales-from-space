-- Physical tower joins, conveyor ownership and whole transfers for a single live scan.
local tile_steps = require("@lib/tile_steps")
local stock = require("@lib/vault/stock")

local banks = {}

-- All three lists use the same nearest-first order. Refresh the scan after any wait.
export type Bank = {
    boxes: { Handle },
    stock: { { [string]: number } },
    space: { number },
    used: number,
    room: number,
    capacity: number,
}
export type Array = { left: Bank, right: Bank }
export type Leg = { box: Handle, amount: number }
export type Plan = { side: string, legs: { Leg } }
type Neighbor = "none" | "box" | "lift" | "unknown"

local MAX_BOXES = 16 -- Reach in tiles on each side of a conveyor.

local function neighbor(at: TileAddress?): (Neighbor, Handle?)
    if at ~= nil then
        local box = sim.query.things({
            center = at,
            shape = { circle = { radius = 0 } },
            filter = { prototype = "matter_lockbox", placement = "placed" },
            mode = "nearest",
        })
        if box.cut_short then
            return "unknown", nil
        elseif box.nearest ~= nil then
            return "box", box.nearest
        end
        local lift = sim.query.things({
            center = at,
            shape = { circle = { radius = 0 } },
            filter = { prototype = "matter_conveyor", placement = "placed" },
            mode = "any",
        }).any
        if lift == nil then
            return "unknown", nil
        elseif lift then
            return "lift", nil
        end
    end
    return "none", nil
end

local function append(bank: Bank, box: Handle): ()
    local counts = stock.read(box)
    local used = 0
    for _, amount in counts do
        used += amount
    end
    -- A downgrade can leave the box over capacity. Those sheets remain available to export.
    local capacity = stock.capacity(box)
    local room = math.max(0, capacity - used)
    bank.capacity += capacity
    local i = #bank.boxes + 1
    bank.boxes[i] = box
    bank.stock[i] = counts
    bank.space[i] = room
    bank.used += used
    bank.room += room
end

local function scan_side(at: TileAddress?, dx: number): Bank
    local bank: Bank = { boxes = {}, stock = {}, space = {}, used = 0, room = 0, capacity = 0 }
    if at == nil then
        return bank
    end
    local x, y, z = at.x, at.y, at.z
    local boxes: { Handle } = {}
    local reach = MAX_BOXES
    -- A second conveyor can contest the last box from twice our reach. Split an
    -- uninterrupted run at the midpoint, giving a tie to the western conveyor.
    for distance = 1, 2 * MAX_BOXES do
        local kind, box = neighbor(sim.map_tile(at, x + dx * distance, y, z))
        if box == nil then
            if kind == "unknown" then
                return bank -- Another conveyor could own the boxes on this side.
            elseif kind == "lift" then
                reach = if dx > 0 then distance // 2 else (distance - 1) // 2
            end
            break
        elseif distance <= MAX_BOXES then
            boxes[distance] = box
        end
    end
    for i, box in boxes do
        if i > reach then
            break
        end
        if box.state ~= "panel_open" then
            append(bank, box)
        end
    end
    return bank
end

local function supplied(bank: Bank, material: string): number
    local total = 0
    for _, counts in bank.stock do
        total += counts[material] or 0
    end
    return total
end

local function allocate(
    legs: { Leg },
    bank: Bank,
    importing: boolean,
    material: string,
    remaining: number
): number
    for i, box in bank.boxes do
        local limit = if importing then bank.space[i] else bank.stock[i][material]
        if limit > 0 then
            local take = math.min(limit, remaining)
            legs[#legs + 1] = { box = box, amount = take }
            remaining -= take
            if remaining == 0 then
                break
            end
        end
    end
    return remaining
end

function banks.scan(lift: Handle): Array
    local at = lift.tile
    return { left = scan_side(at, -1), right = scan_side(at, 1) }
end

-- Joins describe the immediate hardware, including open panels and other banks.
function banks.tag(box: Handle): string
    local at = box.tile
    if at == nil then
        return "standalone"
    end
    local left = neighbor(tile_steps.beside(at, -1, 0))
    local right = neighbor(tile_steps.beside(at, 1, 0))
    if left == "lift" then
        return if right == "lift" then "between"
            elseif right == "box" then "inner_right"
            else "right"
    elseif left == "box" then
        return if right == "lift" then "inner_left"
            elseif right == "box" then "middle"
            else "end_right"
    end
    return if right == "lift" then "left" elseif right == "box" then "end_left" else "standalone"
end

function banks.available(array: Array, material: string): number
    return supplied(array.left, material) + supplied(array.right, material)
end

-- Prefer the less occupied side for deposits and the fuller side for withdrawals.
-- Split only when neither side can serve the complete request on its own.
function banks.plan(
    array: Array, importing: boolean, material: string, amount: number, side: string?
): Plan?
    if not stock.valid(material) or amount <= 0 or amount % 1 ~= 0 then
        return nil
    end
    local left, right = array.left, array.right
    local west = if importing then left.room else supplied(left, material)
    local east = if importing then right.room else supplied(right, material)
    if west + east < amount then
        return nil
    end
    local prefer_left = if importing then left.used <= right.used else left.used >= right.used
    -- Honor a belt already in motion while that bank can still serve it.
    if side then
        prefer_left = side == "left"
    end
    if (west >= amount) ~= (east >= amount) then
        prefer_left = west >= amount
    end
    local first = if prefer_left then left else right
    local second = if prefer_left then right else left
    local legs: { Leg } = {}
    local remaining = allocate(legs, first, importing, material, amount)
    if remaining > 0 then
        allocate(legs, second, importing, material, remaining)
    end
    return { side = if prefer_left then "left" else "right", legs = legs }
end

return banks
