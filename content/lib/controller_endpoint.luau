-- Resolve one physical host to the network interface that owns a message.
local controller_endpoint = {}

export type Endpoint = { owner: Handle, handle: Handle, state: LinkState }

local function fitted(owner: Handle): { Endpoint }
    local out: { Endpoint } = {}
    local contents = owner.contents
    if contents ~= nil then
        for _, item in contents do
            local state = sim.link_state(item)
            if item.alive and state ~= nil and state.interface ~= nil then
                out[#out + 1] = { owner = owner, handle = item, state = state }
            end
        end
    end
    return out
end

local function list(owner: Handle): { Endpoint }
    local direct = sim.link_state(owner)
    if direct ~= nil then
        return { { owner = owner, handle = owner, state = direct } }
    end
    return fitted(owner)
end

local function for_event(owner: Handle, interface: string?): Endpoint?
    for _, endpoint in list(owner) do
        if endpoint.state.interface == interface then
            return endpoint
        end
    end
    return nil
end

local function single_parent(owner: Handle): Endpoint?
    local selected: Endpoint? = nil
    local parent: string? = nil
    for _, endpoint in list(owner) do
        local state = endpoint.state
        if state.parent ~= nil and not state.suspended and not state.hardwired then
            if parent ~= nil and parent ~= state.parent then
                return nil
            end
            parent = state.parent
            if selected == nil or state.mac < selected.state.mac then
                selected = endpoint
            end
        end
    end
    return selected
end

controller_endpoint.fitted = fitted
controller_endpoint.list = list
controller_endpoint.for_event = for_event
controller_endpoint.single_parent = single_parent

return table.freeze(controller_endpoint)
