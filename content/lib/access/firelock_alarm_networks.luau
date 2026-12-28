-- Per-side network evidence for a two-interface firelock.
local profile = require("@lib/access/firelock_profile")
local endpoint = require("@lib/controller_endpoint")
local firelock_program = require("@lib/access/firelock_program")

local firelock_alarm_networks = {}

export type Survey = { networks: { firelock_program.Network }, cards: { Handle? }, danger_leaf: Handle? }
export type Order = { parent: string, motion: DoorMotion?, current: boolean }
type Cards = { [string]: endpoint.Endpoint }
type ConfiguredSides = { [string]: string }

firelock_alarm_networks.ORDER = "lunatic/tfs:air_alarm_firelocks"
firelock_alarm_networks.SIDES = "lunatic/tfs:firelock_network_sides"

function firelock_alarm_networks.is_leaf_prototype(id: string?): boolean
    return id == "firelock" or id == "firelock_edge"
end

function firelock_alarm_networks.is_leaf(member: Handle): boolean
    return firelock_alarm_networks.is_leaf_prototype(member.base or member.prototype)
end

-- Index by the fitted slot, independent of contents order and missing cards.
local function cards_of(leaf: Handle): Cards
    local cards: Cards = {}
    for _, card in endpoint.list(leaf) do
        local side = card.state.interface
        if side ~= nil then
            cards[side] = card
        end
    end
    return cards
end

-- Remember each parent through a power outage or missing card. Only an
-- explicit release of the fitted MAC decommissions a side.
local function configured_sides(leaf: Handle, cards: Cards): ConfiguredSides
    local prior: ConfiguredSides? = sim.field.get(leaf, firelock_alarm_networks.SIDES)
    local slots: ConfiguredSides = if prior ~= nil then table.clone(prior) else {}
    local changed = false
    for side, card in cards do
        local parent = card.state.parent
        if parent ~= nil and slots[side] ~= parent then
            slots[side] = parent
            changed = true
        end
    end
    if changed then
        sim.field.set({ entity = leaf, key = firelock_alarm_networks.SIDES, value = slots })
    end
    return slots
end

function firelock_alarm_networks.observe(leaf: Handle): ()
    configured_sides(leaf, cards_of(leaf))
end

function firelock_alarm_networks.accepted(leaf: Handle, mac: string): boolean
    local cards = cards_of(leaf)
    for _, card in cards do
        if card.state.mac == mac and card.state.parent ~= nil then
            configured_sides(leaf, cards)
            return true
        end
    end
    return false
end

function firelock_alarm_networks.released(leaf: Handle, mac: string): boolean
    local slots: ConfiguredSides? = sim.field.get(leaf, firelock_alarm_networks.SIDES)
    if slots == nil then
        return false
    end
    for side, card in cards_of(leaf) do
        if card.state.mac == mac and card.state.parent == nil and slots[side] ~= nil then
            local remaining = table.clone(slots)
            remaining[side] = nil
            if next(remaining) == nil then
                sim.field.clear({ entity = leaf, key = firelock_alarm_networks.SIDES })
            else
                sim.field.set({ entity = leaf, key = firelock_alarm_networks.SIDES, value = remaining })
            end
            return true
        end
    end
    return false
end

function firelock_alarm_networks.listens(leaf: Handle, parent: string): boolean
    for _, card in endpoint.list(leaf) do
        if card.state.parent == parent and not card.state.suspended then
            return true
        end
    end
    return false
end

local function report(alarm: Handle, parent: string): string
    local link = sim.link_state(alarm)
    if link == nil or link.parent ~= parent or link.suspended or not sim.is_powered(alarm) then
        return "unknown"
    end
    local order: Order? = sim.field.get(alarm, firelock_alarm_networks.ORDER)
    if order == nil or order.parent ~= parent or not order.current then
        return "unknown"
    end
    return order.motion or "abstain"
end

-- A live close wins even if another alarm has fallen silent. Opening
-- requires affirmative clearance from every alarm on the same hub.
local function read_network(network: firelock_program.Network, parent: string, hub: Handle): Handle?
    local members = sim.query.link_members(hub)
    local close = false
    local pending = false
    for _, member in members do
        if (member.base or member.prototype) == "air_alarm" then
            local motion = report(member, parent)
            network.alarms[tostring(member)] = motion
            close = close or motion == "close"
            pending = pending or motion ~= "open"
        end
    end
    if not close then
        network.status = if pending or next(network.alarms) == nil then "unknown" else "clear"
        return nil
    end
    network.status = "danger"
    -- Choose a stable, live siren even when a suspended leaf remains listed.
    local source: Handle? = nil
    for _, member in members do
        if
            firelock_alarm_networks.is_leaf(member)
            and (source == nil or tostring(member) < tostring(source))
            and sim.is_powered(member)
            and firelock_alarm_networks.listens(member, parent)
        then
            source = member
        end
    end
    return source
end

function firelock_alarm_networks.survey(leaf: Handle): Survey
    local cards = cards_of(leaf)
    local slots = configured_sides(leaf, cards)
    local networks: { firelock_program.Network } = {}
    local handles: { Handle? } = {}
    local source: Handle? = nil
    for index, side in profile.INTERFACES do
        local card = cards[side.id]
        local parent = slots[side.id]
        local network: firelock_program.Network = {
            id = side.id,
            name = side.name,
            parent = parent,
            status = if parent == nil then "unconfigured" else "unknown",
            alarms = {},
        }
        networks[index] = network
        if card == nil then
            continue
        end
        handles[index] = card.handle
        local link = card.state
        local hub = link.parent_entity
        if parent ~= nil and link.parent == parent and hub ~= nil and not link.suspended then
            local candidate = read_network(network, parent, hub)
            if candidate ~= nil and (source == nil or tostring(candidate) < tostring(source)) then
                source = candidate
            end
        end
    end
    return { networks = networks, cards = handles, danger_leaf = source }
end

return table.freeze(firelock_alarm_networks)
