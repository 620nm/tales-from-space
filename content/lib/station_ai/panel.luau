-- A rendered row carries a device address, never a simulation handle.
local ai_tree = require("@lib/research/ai_tree")
local areas = require("@lib/areas")
local instruments = require("@lib/station_ai/instruments")
local network = require("@lib/station_ai/network")
local services = require("@lib/station_ai/services")
local shell = require("@lib/station_ai/shell")
local telemetry = require("@lib/station_ai/telemetry")
local ui_label = require("@lib/ui_label")

local panel = {}
local PAGE_SIZE = 8
local TITLE = "lunatic/tfs:ui.ai.title"
local ACTIONS: { [string]: number } = {
    refresh = 4, toggle = 4, tab = 12, page = 4, select = 40,
    operate = 96, deploy = 96, recall = 4, stop_watch = 4,
    ai_unlock = 64,
}
table.freeze(ACTIONS)
panel.CHANNEL = "station_ai"

export type Tab = "alerts" | "cameras" | "network" | "laws" | "research"

type FaultSeen = {
    address: network.Address,
    first_tick: number,
    previous: instruments.UiLabel,
    report_tick: number?,
}

export type Screen = {
    player: Player,
    core: EntityRef,
    uplink: EntityRef?,
    host: string?,
    minimized: boolean,
    tab: Tab,
    page: number,
    pages: number,
    visible: { [string]: network.Address },
    faults_seen: { [string]: FaultSeen },
    cleared: FaultSeen?,
    clear_until: number,
    selected: network.Address?,
    watching: network.Address?,
    note: ui_label.PackLabel?,
    opened: boolean,
    next_input: number,
}

type Row = {
    mac: string,
    name: string,
    area: string?,
    x: number?,
    y: number?,
    z: number?,
    status: instruments.UiLabel,
    previous: instruments.UiLabel?,
    report_tick: number?,
    alert: boolean,
    details: { instruments.Reading }?,
    actions: { instruments.Operation }?,
}

function panel.new(player: Player, core: Handle): Screen
    return {
        player = player,
        core = core:ref(),
        uplink = nil,
        host = nil,
        minimized = false,
        tab = "alerts",
        page = 1,
        pages = 1,
        visible = {},
        faults_seen = {},
        cleared = nil,
        clear_until = 0,
        selected = nil,
        watching = nil,
        note = nil,
        opened = false,
        next_input = 0,
    }
end

function panel.label(key: string): ui_label.PackLabel
    return ui_label.pack("lunatic/tfs:ui.ai." .. key)
end

local function row(node: network.Node, positions: network.TileObservations?): Row
    local at = network.tile(node, positions)
    local area = if at then areas.name(at) else nil
    return {
        mac = node.link.mac,
        name = node.name,
        area = area,
        x = if at then at.x else nil,
        y = if at then at.y else nil,
        z = if at then at.z else nil,
        status = node.status,
        alert = node.alert,
        details = nil,
        actions = nil,
    }
end

-- Only a fresh, healthy reading from the same address and entity proves
-- recovery. Losing a link or replacing a device must not dismiss its fault.
local function recently_cleared(
    screen: Screen,
    directory: network.Directory,
    choices: { network.Node }
): (Row?, network.TileObservations?)
    local now = sim.tick()
    local previous = screen.faults_seen
    local current: { [string]: FaultSeen } = {}
    local collect_alerts = screen.tab == "alerts"
    local collect_cameras = screen.tab == "cameras"
    for _, node in directory.devices do
        local mac = node.link.mac
        local seen: FaultSeen? = previous[mac]
        if seen and network.resolve(directory, seen.address) ~= node then
            seen = nil
        end
        if node.alert then
            local first_tick = if seen then seen.first_tick else now
            current[mac] = {
                address = if seen then seen.address else network.address(node),
                first_tick = first_tick,
                previous = node.status,
                report_tick = if node.instruction ~= nil then first_tick else nil,
            }
            if collect_alerts then
                choices[#choices + 1] = node
            end
        elseif seen then
            screen.cleared = seen
            screen.clear_until = now + sim.ticks(45)
        end
        if collect_cameras and node.camera then
            choices[#choices + 1] = node
        end
    end
    screen.faults_seen = current
    local cleared_seen = screen.cleared
    if cleared_seen == nil then
        return nil, nil
    end
    local cleared = network.resolve(directory, cleared_seen.address)
    if cleared == nil or cleared.alert or now >= screen.clear_until then
        screen.cleared = nil
        return nil, nil
    end
    local positions: network.TileObservations? = nil
    local selected = screen.selected
    if screen.tab == "network" or (screen.tab == "cameras" and cleared.camera)
        or (selected ~= nil and selected.mac == cleared.link.mac) then
        positions = {}
    end
    local recovered = row(cleared, positions)
    recovered.previous = cleared_seen.previous
    recovered.report_tick = cleared_seen.report_tick
    return recovered, positions
end

local function reading(key: string, value: string): instruments.Reading
    return {
        keyed = {
            reference = { pack = "lunatic/tfs:ui.ai." .. key },
            args = { { name = "value", value = { plain = value } } },
        },
    }
end

local function focus(
    node: network.Node,
    uplink: Handle,
    uplink_link: LinkState,
    positions: network.TileObservations?
): Row
    local selected = row(node, positions)
    local details, operations = instruments.detail(
        node.target,
        node.link,
        uplink,
        uplink_link,
        node.powered_transceiver_sockets
    )
    if node.camera then
        table.insert(operations, { id = "watch", label = panel.label("watch") })
    end
    if node.target.alive and node.target.prototype == "research_server_rack" then
        for _, op in services.rack_operations(node.target, node.link) do
            operations[#operations + 1] = op
        end
    end
    local parent = node.link.parent
    if parent ~= nil then
        table.insert(details, reading("parent", parent))
    else
        table.insert(details, reading("members", tostring(node.link.members)))
    end
    selected.details = details
    selected.actions = operations
    return selected
end

local function list(
    screen: Screen,
    choices: { network.Node },
    positions: network.TileObservations?
): { Row }
    if screen.tab == "alerts" then
        table.sort(choices, function(a: network.Node, b: network.Node): boolean
            local a_seen = screen.faults_seen[a.link.mac]
            local b_seen = screen.faults_seen[b.link.mac]
            if a_seen.first_tick ~= b_seen.first_tick then
                return a_seen.first_tick > b_seen.first_tick
            end
            return network.by_name(a, b)
        end)
    end
    screen.pages = math.max(1, math.ceil(#choices / PAGE_SIZE))
    screen.page = math.clamp(screen.page, 1, screen.pages)
    local rows: { Row } = {}
    local selected = screen.selected
    local cleared = screen.cleared
    table.clear(screen.visible)
    for i = 1 + (screen.page - 1) * PAGE_SIZE, math.min(screen.page * PAGE_SIZE, #choices) do
        local node = choices[i]
        local mac = node.link.mac
        screen.visible[mac] = network.address(node)
        local reuse = positions ~= nil and (node.instruction ~= nil
            or (selected ~= nil and selected.mac == mac)
            or (cleared ~= nil and cleared.address.mac == mac))
        table.insert(rows, row(node, if reuse then positions else nil))
    end
    return rows
end

function panel.send(screen: Screen, directory: network.Directory, pilot: shell.Pilot?): ()
    local choices: { network.Node } = if screen.tab == "network" then directory.devices else {}
    local cleared, positions = recently_cleared(screen, directory, choices)
    if positions == nil and screen.selected ~= nil then
        positions = {}
    end
    if positions == nil and pilot == nil and #choices > 0 and #directory.relays > 0 and #directory.repairs > 0 then
        positions = {}
    end
    local devices = list(screen, choices, positions)
    local selected = network.resolve(directory, screen.selected)
    if selected == nil then
        screen.selected = nil
    end
    local uplink = directory.uplink
    local uplink_link = directory.uplink_link
    if selected == nil or selected.target.prototype ~= "steam_core" or uplink == nil then
        telemetry.reset()
    end
    local camera = network.resolve(directory, screen.watching)
    local view = {
        kind = "station_ai",
        online = directory.uplink ~= nil,
        host = directory.mac,
        minimized = screen.minimized,
        count = #directory.devices,
        faults = directory.faults,
        cleared = cleared,
        tab = screen.tab,
        page = screen.page,
        pages = screen.pages,
        devices = devices,
        focus = if selected and uplink and uplink_link then focus(selected, uplink, uplink_link, positions) else nil,
        shells = if pilot == nil then shell.list(directory, positions) else {},
        pilot = pilot,
        watching = if camera then camera.name else nil,
        note = screen.note,
        palette = ai_tree.palette_hexes(),
    }
    local unlock_feed: UiUnlockFeed? = nil
    if screen.tab == "research" then
        local player_body = screen.player.body or sim.resolve(screen.core)
        if player_body ~= nil and player_body.alive then
            ai_tree.ensure_attached(player_body)
            unlock_feed = ai_tree.feed_for_owner(player_body)
        end
    end
    if screen.opened then
        local refusal = ui.update_participant({
            participant = screen.player,
            channel = panel.CHANNEL,
            view = view,
            actions = ACTIONS,
            unlock_feed = unlock_feed,
        })
        screen.opened = refusal == nil
    else
        local refusal = ui.open_participant({
            participant = screen.player,
            channel = panel.CHANNEL,
            title = sim.msg(TITLE, {}),
            view = view,
            actions = ACTIONS,
            unlock_feed = unlock_feed,
        })
        screen.opened = refusal == nil
    end
end

function panel.register(): ()
    sim.define("message", TITLE, { placeholders = {} })
end

return panel
