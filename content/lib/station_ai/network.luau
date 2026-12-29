-- A fresh directory is also the authority for one console action. Never
-- resolve a client address by scanning the world or following a cached link.
local camera_network = require("@lib/security/camera_network")
local controller_endpoint = require("@lib/controller_endpoint")
local hosts = require("@lib/station_ai/hosts")
local instruments = require("@lib/station_ai/instruments")

local network = {}

export type Node = {
    target: Handle,
    link: LinkState,
    name: string,
    status: instruments.UiLabel,
    instruction: instruments.UiLabel?,
    alert: boolean,
    camera: boolean,
    powered_transceiver_sockets: number?,
}

export type Directory = {
    uplink: Handle?,
    uplink_link: LinkState?,
    mac: string?,
    devices: { Node },
    by_mac: { [string]: Node },
    relays: { Handle },
    repairs: { Node },
    faults: number,
}

export type Address = { mac: string, entity: EntityRef }

-- One panel send, keyed by unique directory MAC. False records an unplaced target.
export type TileObservations = { [string]: TileAddress | false }

function network.address(node: Node): Address
    return { mac = node.link.mac, entity = node.target:ref() }
end

function network.tile(node: Node, observations: TileObservations?): TileAddress?
    local mac = node.link.mac
    if observations ~= nil then
        local observed = observations[mac]
        if observed ~= nil then
            return observed or nil
        end
    end
    local tile = node.target.tile
    if observations ~= nil then
        observations[mac] = tile or false
    end
    return tile
end

function network.resolve(directory: Directory, address: Address?): Node?
    if address == nil then
        return nil
    end
    local node = directory.by_mac[address.mac]
    if node ~= nil and sim.resolve(address.entity) == node.target then
        return node
    end
    return nil
end

local function host(core: Handle): Handle?
    local tile = core.tile
    if tile == nil then
        return nil
    end
    return hosts.sole_box(tile)
end

-- Return the sole fitted network box (`access_point` or `apn`) hosting `core`.
function network.host(core: Handle): Handle?
    return host(core)
end

local function online(link: LinkState?): boolean
    return link ~= nil and link.state == "online" and not link.suspended and link.mac ~= ""
end

-- The tree names owners, so a fitted interface must match a live parent MAC from that exact tree.
local function reachable_interface(target: Handle, parents: { [string]: boolean }): LinkState?
    local selected: LinkState? = nil
    for _, endpoint in controller_endpoint.fitted(target) do
        local link = endpoint.state
        local parent = link.parent
        if online(link) and parent ~= nil and parents[parent]
            and (selected == nil or link.mac < selected.mac)
        then
            selected = link
        end
    end
    return selected
end

local function insert(
    directory: Directory,
    target: Handle,
    cameras: { [string]: Handle },
    known_link: LinkState?,
    parents: { [string]: boolean }
): ()
    if not target.alive then
        return
    end
    local link = known_link
    if link == nil then
        link = reachable_interface(target, parents)
    end
    if link == nil or not online(link) or directory.by_mac[link.mac] ~= nil then
        return
    end
    local status, condition, powered_transceiver_sockets = instruments.status(target, link)
    local alert = condition ~= "healthy"
    local instruction = if condition == "healthy" or condition == "alert" then nil else condition.instruction
    local is_camera = cameras[link.mac] == target
    local node: Node = {
        target = target,
        link = link,
        name = if is_camera then camera_network.camera_label(target) else target.name or target.prototype or link.mac,
        status = status,
        instruction = instruction,
        alert = alert,
        camera = is_camera,
        powered_transceiver_sockets = powered_transceiver_sockets,
    }
    directory.by_mac[link.mac] = node
    table.insert(directory.devices, node)
    if alert then
        directory.faults += 1
    end
    if instruction ~= nil then
        table.insert(directory.repairs, node)
    end
    -- The console and a shell need two distinct endpoints for remote control.
    if link.mac ~= directory.mac and hosts.is_network_box(target.prototype) then
        table.insert(directory.relays, target)
    end
end

function network.by_name(a: Node, b: Node): boolean
    if a.name ~= b.name then
        return a.name < b.name
    end
    return a.link.mac < b.link.mac
end

function network.read(core: Handle): Directory
    local directory: Directory = {
        uplink = nil,
        uplink_link = nil,
        mac = nil,
        devices = {},
        by_mac = {},
        relays = {},
        repairs = {},
        faults = 0,
    }
    local uplink = host(core)
    if uplink == nil then
        return directory
    end
    local root = sim.link_state(uplink)
    if root == nil or root.role ~= "hub" or root.parent == nil or not online(root) then
        return directory
    end
    directory.uplink = uplink
    directory.uplink_link = root
    directory.mac = root.mac
    local cameras: { [string]: Handle } = {}
    camera_network.visit_cameras(
        uplink,
        root,
        function(mac: string, _advertised_name: string?, camera: Handle): ()
            cameras[mac] = camera
        end
    )
    local tree = sim.query.link_tree(uplink)
    local parents: { [string]: boolean } = { [root.mac] = true }
    local links = table.create(#tree) :: { [number]: LinkState? }
    for index, target in tree do
        if target ~= uplink then
            local link = sim.link_state(target)
            links[index] = link
            if link ~= nil and online(link) then
                parents[link.mac] = true
            end
        end
    end
    insert(directory, uplink, cameras, root, parents)
    -- Several cards can put the same physical host in this tree.
    local fitted: { [string]: boolean }? = nil
    for index, target in tree do
        if target == uplink then
            continue
        end
        local link = links[index]
        if link == nil then
            local identity = tostring(target)
            if fitted == nil then
                fitted = { [identity] = true }
            elseif fitted[identity] then
                continue
            else
                fitted[identity] = true
            end
        end
        insert(directory, target, cameras, link, parents)
    end
    table.sort(directory.devices, network.by_name)
    return directory
end

return network
