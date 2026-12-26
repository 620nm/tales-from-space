-- Project one controller host's directly joined network onto device records.
local belt = require("@lib/process/belt")
local endpoint = require("@lib/controller_endpoint")
local turbine_service = require("@lib/power/turbine_service")

local controller_network = {}

export type DoorSnapshot = {
    open: boolean,
    powered: boolean,
    moving: boolean,
    bolted: boolean,
    emergency: boolean,
}
export type MemberRow = {
    mac: string,
    kind: string,
    class: string?,
    x: number,
    y: number,
    door: DoorSnapshot?,
    vent: AtmosRead?,
    air: SenseRead?,
    belt: belt.BeltSettings?,
}
export type Members = {
    handles: { [string]: Handle },
    states: { [string]: LinkState },
    rows: { MemberRow },
    directory: { ServiceDescriptor },
    by_mac: { [string]: MemberRow },
}

local DRAIN_CLASS = "drain"
local DIRECTORY_SERVICES = { "fax.print", "fax.send", turbine_service.SERVICE }

local function members(host: Handle): Members
    local handles: { [string]: Handle } = {}
    local states: { [string]: LinkState } = {}
    local rows: { MemberRow } = {}
    local directory: { ServiceDescriptor } = {}
    local by_mac: { [string]: MemberRow } = {}
    local root = sim.link_state(host)
    if root == nil or root.suspended then
        return {
            handles = handles,
            states = states,
            rows = rows,
            directory = directory,
            by_mac = by_mac,
        }
    end
    local reached: { [string]: boolean } = {}
    for _, obj in sim.query.link_reach(host) do
        reached[tostring(obj)] = true
    end
    local visited: { [string]: boolean } = {}
    for _, obj in sim.query.link_members(host) do
        local identity = tostring(obj)
        if visited[identity] or not reached[identity] then
            continue
        end
        local link: endpoint.Endpoint? = nil
        for _, candidate in endpoint.list(obj) do
            if
                candidate.state.parent == root.mac
                and not candidate.state.hardwired
                and not candidate.state.suspended
                and (link == nil or candidate.state.mac < link.state.mac)
            then
                link = candidate
            end
        end
        visited[identity] = true
        local state = if link ~= nil then link.state else nil
        if
            state ~= nil
            and state.class ~= DRAIN_CLASS
            and not state.hardwired
            and not state.suspended
        then
            local leaf = sim.door.state(obj)
            local door: DoorSnapshot? = leaf
                and {
                    open = leaf.open,
                    powered = leaf.powered,
                    moving = leaf.moving,
                    bolted = leaf.latches.bolted == true,
                    emergency = leaf.latches.emergency == true,
                }
            local vent = sim.atmos.read(obj)
            local air = sim.sense.read(obj)
            local kind = door and "door"
                or (
                    vent and "vent"
                    or (
                        state.class == "control_button" and "button"
                        or (state.class == "sensor" and "sensor" or (state.class == belt.CLASS and "belt" or nil))
                    )
                )
            if kind then
                local tile = assert(obj.tile)
                local row: MemberRow = {
                    mac = state.mac,
                    kind = kind,
                    class = state.class,
                    x = tile.x,
                    y = tile.y,
                    door = door,
                    vent = vent,
                    air = air,
                    belt = if kind == "belt" then belt.settings(obj) else nil,
                }
                handles[state.mac] = obj
                states[state.mac] = state
                rows[#rows + 1] = row
                by_mac[state.mac] = row
            end
        end
    end
    for _, service in DIRECTORY_SERVICES do
        local cursor: number? = 0
        local pages = 0
        repeat
            local page = sim.query.link_directory(host, service, cursor)
            if page.rows ~= nil then
                for _, row in page.rows do
                    directory[#directory + 1] = { mac = row.mac, service = row.service, name = row.name }
                end
            end
            cursor = page.next
            pages += 1
        until cursor == nil or pages >= 32
    end
    return {
        handles = handles,
        states = states,
        rows = rows,
        directory = directory,
        by_mac = by_mac,
    }
end

controller_network.members = members

return table.freeze(controller_network)
