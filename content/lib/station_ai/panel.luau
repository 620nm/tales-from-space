-- A rendered row carries a device address, never a simulation handle.
local instruments = require("@lib/station_ai/instruments")
local network = require("@lib/station_ai/network")
local shell = require("@lib/station_ai/shell")
local telemetry = require("@lib/station_ai/telemetry")
local ui_label = require("@lib/ui_label")

local panel = {}
local PAGE_SIZE = 8
local TITLE = "lunatic/tfs:ui.ai.title"
local ACTIONS = {
    refresh = 4, toggle = 4, tab = 12, page = 4, select = 40,
    operate = 96, deploy = 96, recall = 4, stop_watch = 4,
}
panel.CHANNEL = "station_ai"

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
    tab: string,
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

local function row(node: network.Node): Row
    local at = node.target.tile
    return {
        mac = node.link.mac,
        name = node.name,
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
local function recently_cleared(screen: Screen, directory: network.Directory): Row?
    local now = sim.tick()
    local previous = screen.faults_seen
    local current: { [string]: FaultSeen } = {}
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
        elseif seen then
            screen.cleared = seen
            screen.clear_until = now + sim.ticks(45)
        end
    end
    screen.faults_seen = current
    local cleared_seen = screen.cleared
    if cleared_seen == nil then
        return nil
    end
    local cleared = network.resolve(directory, cleared_seen.address)
    if cleared == nil or cleared.alert or now >= screen.clear_until then
        screen.cleared = nil
        return nil
    end
    local recovered = row(cleared)
    recovered.previous = cleared_seen.previous
    recovered.report_tick = cleared_seen.report_tick
    return recovered
end

local function reading(key: string, value: string): instruments.Reading
    return {
        keyed = {
            reference = { pack = "lunatic/tfs:ui.ai." .. key },
            args = { { name = "value", value = { plain = value } } },
        },
    }
end

local function focus(node: network.Node, uplink: Handle, uplink_link: LinkState): Row
    local selected = row(node)
    local details, operations = instruments.detail(node.target, node.link, uplink, uplink_link)
    if node.camera then
        table.insert(operations, { id = "watch", label = panel.label("watch") })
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

local function list(screen: Screen, directory: network.Directory): { Row }
    local choices: { network.Node }
    if screen.tab == "network" then
        choices = directory.devices
    else
        choices = {}
        if screen.tab == "alerts" then
            for _, node in directory.devices do
                if node.alert then
                    choices[#choices + 1] = node
                end
            end
        elseif screen.tab == "cameras" then
            for _, node in directory.devices do
                if node.camera then
                    choices[#choices + 1] = node
                end
            end
        end
    end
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
    table.clear(screen.visible)
    for i = 1 + (screen.page - 1) * PAGE_SIZE, math.min(screen.page * PAGE_SIZE, #choices) do
        local node = choices[i]
        screen.visible[node.link.mac] = network.address(node)
        table.insert(rows, row(node))
    end
    return rows
end

function panel.send(screen: Screen, directory: network.Directory, pilot: shell.Pilot?): ()
    local cleared = recently_cleared(screen, directory)
    local devices = list(screen, directory)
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
        focus = if selected and uplink and uplink_link then focus(selected, uplink, uplink_link) else nil,
        shells = if pilot == nil then shell.list(directory) else {},
        pilot = pilot,
        watching = if camera then camera.name else nil,
        note = screen.note,
    }
    if screen.opened then
        local refusal = ui.update_participant({
            participant = screen.player,
            channel = panel.CHANNEL,
            view = view,
            actions = ACTIONS,
        })
        screen.opened = refusal == nil
    else
        local refusal = ui.open_participant({
            participant = screen.player,
            channel = panel.CHANNEL,
            title = sim.msg(TITLE, {}),
            view = view,
            actions = ACTIONS,
        })
        screen.opened = refusal == nil
    end
end

function panel.register(): ()
    sim.define("message", TITLE, { placeholders = {} })
end

return panel
