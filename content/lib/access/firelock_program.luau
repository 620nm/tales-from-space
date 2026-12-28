-- A firelock's guest chooses whether its remembered alarm seal closes or opens.
local program_slot = require("@lib/program_slot")

local firelock_program = {}

export type NetworkStatus = "danger" | "clear" | "unknown" | "unconfigured"
export type Motion = "open" | "close" | "hold"
export type Network = {
    id: string,
    name: string,
    status: NetworkStatus,
    alarms: { [string]: string },
    parent: string?,
}
export type CardHandles = { Handle? }

type GuestNetwork = {
    id: string,
    name: string,
    status: NetworkStatus,
    alarms: { [string]: string },
    parent: string?,
    mem: DislMem?,
}

local SLOT = "firelock"
local STOCK_NAME = "firelock"
local STOCK_EXT = "disl"
local stock: DislProgram? = nil

-- Store-cap refusals from the host API must not escape a leaf's recheck.
local function memory_for(owner: Handle): DislMem?
    local ok, capsule = pcall(function()
        return sim.disl.mem(owner)
    end)
    if not ok then
        return nil
    end
    return capsule :: DislMem
end

-- The compiled seed identity lets stock programs run without opening stores.
function firelock_program.remember_stock(leaf: Handle): ()
    if stock ~= nil then
        return
    end
    for _, file in sim.documents.list(leaf) or {} do
        if file.name == STOCK_NAME and file.ext == STOCK_EXT then
            local page = sim.documents.read(leaf, file.uid)
            if page == nil then
                return
            end
            local compiled = sim.disl.compile(page.body)
            if type(compiled) == "table" then
                return
            end
            stock = compiled
            return
        end
    end
end

-- A throttled or absent slot has no answer. A broken or malformed answer holds
-- the current alarm seal so a guest fault cannot release a hazardous door.
function firelock_program.decide(
    leaf: Handle,
    networks: { Network },
    cards: CardHandles?
): Motion?
    local program = sim.disl.slot_program(leaf, SLOT)
    if program == nil then
        return nil
    end
    if stock == nil then
        firelock_program.remember_stock(leaf)
    end
    local stock_program = stock ~= nil and program == stock

    local env: { [string]: unknown }
    if stock_program then
        env = { networks = networks }
    else
        local guest_networks: { GuestNetwork } = {}
        env = { networks = guest_networks }
        local machine_memory = memory_for(leaf)
        if machine_memory == nil then
            return "hold"
        end
        env.mem = machine_memory

        for index, network in networks do
            local row: GuestNetwork = {
                id = network.id,
                name = network.name,
                status = network.status,
                alarms = network.alarms,
                parent = network.parent,
                mem = nil,
            }
            if cards ~= nil then
                local card = cards[index]
                if card ~= nil then
                    local card_memory = memory_for(card)
                    if card_memory == nil then
                        return "hold"
                    end
                    row.mem = card_memory
                end
            end
            guest_networks[#guest_networks + 1] = row
        end
    end

    local outcome = program_slot.run(leaf, SLOT, env)
    if outcome.outcome == "throttled" or outcome.outcome == "empty" then
        return nil
    elseif outcome.outcome ~= "ran" then
        return "hold"
    end

    local answer = outcome.value
    if answer == nil then
        return nil
    elseif answer == "open" then
        return "open"
    elseif answer == "close" then
        return "close"
    elseif answer == "hold" then
        return "hold"
    end
    return "hold"
end

return firelock_program
