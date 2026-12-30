-- Sheet resource declarations and shared lockbox capacity, in whole sheets.
local stock = {}

type Store = { capacity: number, initial: number, spill_as: string }

local MATERIALS: { string } =
    table.freeze({ "metal", "glass", "plasteel", "titanium", "plastic_sheet" })
local SHEETS_PER_BIN = 25
stock.MATERIALS = MATERIALS
stock.BOX_CAP = 300 -- Four bins at the top of the stock_parts efficiency ladder.
stock.ENDPOINT_CAP = 100 -- Per material.
stock.RESERVE = 5

local ACCEPTED: { [string]: true } = {}
for _, id in MATERIALS do
    ACCEPTED[id] = true
end
table.freeze(ACCEPTED)

function stock.valid(id: string): boolean
    return ACCEPTED[id] == true
end

function stock.stores(capacity: number): { [string]: Store }
    local stores: { [string]: Store } = {}
    for _, id in MATERIALS do
        stores[id] = { capacity = capacity, initial = 0, spill_as = id }
    end
    return stores
end

function stock.read(entity: Handle): { [string]: number }
    local counts: { [string]: number } = {}
    for _, id in MATERIALS do
        counts[id] = 0
    end
    for _, row in sim.resources.read(entity) do
        if ACCEPTED[row.id] then
            counts[row.id] = row.current
        end
    end
    return counts
end

function stock.count(entity: Handle, material: string): number
    return stock.read(entity)[material] or 0
end

-- Pool fractional bin contributions before rounding down to complete sheets.
function stock.capacity(box: Handle): number
    local parts = box.components
    if parts == nil then
        return 0
    end
    local efficiency = 0
    for _, part in parts do
        if part.kind == "bin" then
            efficiency += part.efficiency
        end
    end
    return math.clamp((efficiency * SHEETS_PER_BIN) // 1, 0, stock.BOX_CAP)
end

return stock
