-- The Mind keeps its job and fixed body while the Cyborg is deployed.
-- tgstation code/modules/mob/living/silicon/ai/ai.dm:998-1044,1064-1069.
local ai_tree = require("@lib/research/ai_tree")
local join_board = require("@lib/crew/join_board")
local camera_network = require("@lib/security/camera_network")
local door_order = require("@lib/station_ai/door_order")
local instruments = require("@lib/station_ai/instruments")
local network = require("@lib/station_ai/network")
local panel = require("@lib/station_ai/panel")
local shell = require("@lib/station_ai/shell")
local telemetry = require("@lib/station_ai/telemetry")
local turbine_service = require("@lib/power/turbine_service")
local ui_label = require("@lib/ui_label")

local console = {}
local CAMERA = "station_ai.watch"
local active: panel.Screen? = nil
local playing = false

local function authorized(player: Player): Handle?
    local mind = player.mind
    local core = player.body
    if not playing or mind == nil or core == nil or not core.alive
        or core.mind ~= mind or not mind.animate or join_board.role_of(mind) ~= "ai" then
        return nil
    end
    local body = sim.body.read(core)
    if body == nil or body.plan ~= "station_ai" or not body.viable or not body.animate or table.find(body.thresholds, "crit") then
        return nil
    end
    return core
end

local function close_camera(screen: panel.Screen): ()
    local previous = screen.watching
    if previous == nil then
        return
    end
    screen.watching = nil
    sim.camera.close({ participant = screen.player, key = CAMERA })
    local target = sim.resolve(previous.entity)
    if target ~= nil then
        camera_network.remove_watcher(target)
    end
end

local function watch(screen: panel.Screen, node: network.Node, uplink: Handle): boolean
    if not node.camera then
        return false
    end
    close_camera(screen)
    if sim.camera.open({
        participant = screen.player,
        key = CAMERA,
        token = CAMERA .. "/" .. node.link.mac,
        target = node.target,
        custody_anchor = uplink,
        custody_peer = node.target,
        label = node.name,
        color = true,
        sound = false,
        visible_chat = false,
        inspect = false,
        context_menu = false,
    }) ~= nil then
        return false
    end
    screen.watching = network.address(node)
    camera_network.add_watcher(node.target)
    return true
end

local function end_session(): ()
    local screen = active
    if screen ~= nil then
        active = nil
        telemetry.reset()
        close_camera(screen)
        shell.recall(screen.player)
        ui.close_participant({ participant = screen.player, channel = panel.CHANNEL })
    end
end

local function refresh_network(screen: panel.Screen, core: Handle): network.Directory
    local directory = network.read(core)
    local uplink = directory.uplink
    local previous = screen.uplink
    if (previous ~= nil and sim.resolve(previous) ~= uplink) or screen.host ~= directory.mac then
        close_camera(screen)
        shell.recall(screen.player)
        screen.selected = nil
        table.clear(screen.visible)
        table.clear(screen.faults_seen)
        screen.cleared = nil
        telemetry.reset()
        screen.uplink = if uplink then uplink:ref() else nil
        screen.host = directory.mac
    end
    local watched = network.resolve(directory, screen.watching)
    if watched == nil or not watched.camera then
        close_camera(screen)
    end
    return directory
end

local function send(screen: panel.Screen, directory: network.Directory): ()
    local pilot = shell.reconcile(screen.player, directory)
    panel.send(screen, directory, pilot)
end

local function show_console(player: Player, core: Handle, reopen: boolean): ()
    local screen = active
    if screen == nil or screen.player.key ~= player.key or sim.resolve(screen.core) ~= core then
        end_session()
        screen = panel.new(player, core)
        active = screen
    elseif reopen then
        screen.player = player
        screen.opened = false
    end
    local current = assert(screen)
    send(current, refresh_network(current, core))
end

local function open_or_refresh(player: Player, reopen: boolean): ()
    local core = authorized(player)
    local screen = active
    if core == nil then
        if screen ~= nil and screen.player.key == player.key then
            end_session()
        end
        return
    end
    show_console(player, core, reopen)
end

local function parse_tab(value: string): panel.Tab?
    if value == "alerts" then
        return "alerts"
    elseif value == "cameras" then
        return "cameras"
    elseif value == "network" then
        return "network"
    elseif value == "laws" then
        return "laws"
    elseif value == "research" then
        return "research"
    end
    return nil
end

local function select_tab(screen: panel.Screen, value: string): boolean
    local tab = parse_tab(value)
    if tab == nil then
        return false
    end
    screen.selected = nil
    screen.page = 1
    screen.tab = tab
    return true
end

local function try_ai_unlock(screen: panel.Screen, core: Handle, value: string): boolean
    local ok, refusal = ai_tree.try_unlock(core, value)
    if not ok and refusal ~= nil and string.sub(refusal, 1, 12) == "lunatic/tfs:" then
        screen.note = ui_label.pack(refusal)
        return false
    end
    return ok
end

local function act(
    screen: panel.Screen,
    directory: network.Directory,
    core: Handle,
    action: string,
    value: string
): boolean
    if action == "refresh" then
        return true
    elseif action == "toggle" then
        screen.minimized = not screen.minimized
        return true
    elseif action == "tab" then
        return select_tab(screen, value)
    elseif action == "page" and (value == "prev" or value == "next") then
        screen.selected = nil
        screen.page += if value == "next" then 1 else -1
        return true
    elseif action == "recall" then
        shell.recall(screen.player)
        return true
    elseif action == "stop_watch" then
        close_camera(screen)
        return true
    elseif action == "ai_unlock" then
        return try_ai_unlock(screen, core, value)
    end

    local uplink = directory.uplink
    if uplink == nil then
        return false
    end
    if action == "deploy" then
        if shell.deploy(screen.player, directory, value) then
            close_camera(screen)
            return true
        end
    elseif action == "select" then
        local selected = network.resolve(directory, screen.visible[value])
        if selected ~= nil then
            screen.selected = network.address(selected)
            return true
        end
    elseif action == "operate" then
        local node = network.resolve(directory, screen.selected)
        if node == nil then
            return false
        end
        local prefix = node.link.mac .. "/"
        if string.sub(value, 1, #prefix) ~= prefix then
            return false
        end
        local op = string.sub(value, #prefix + 1)
        if op == "watch" then
            return watch(screen, node, uplink)
        elseif node.target.alive and node.target.prototype == "research_server_rack" then
            return ai_tree.operate_rack(core, node.link.mac, op)
        elseif node.target.prototype == "steam_core" then
            local rotor = node.target
            return instruments.operate_turbine(uplink, rotor, op, function(): Handle?
                if active ~= screen or authorized(screen.player) ~= core then
                    return nil
                end
                local live = network.read(core)
                local focus = network.resolve(live, screen.selected)
                if live.uplink ~= uplink or live.mac ~= screen.host or focus == nil or focus.target ~= rotor then
                    return nil
                end
                return core
            end)
        end
        return instruments.operate(core, node.target, node.link, op)
    end
    return false
end

local function on_action(ev: UiActionPayload): ()
    local screen = active
    if screen == nil or ev.channel ~= panel.CHANNEL or screen.player.key ~= ev.participant.key then
        return
    end
    local core = authorized(ev.participant)
    if core == nil or sim.resolve(screen.core) ~= core then
        end_session()
        return
    end
    local tick = sim.tick()
    if tick < screen.next_input and ev.action ~= "recall" and ev.action ~= "stop_watch" then
        return
    end
    screen.next_input = tick + math.max(1, math.floor(sim.tick_hz() / 10))
    local directory = refresh_network(screen, core)
    screen.note = nil
    local accepted = act(screen, directory, core, ev.action, ev.value or "")
    if not accepted and screen.note == nil then
        screen.note = panel.label("refused")
    end
    send(screen, directory)
end

function console.on_second(ai_minds: { Mind }?): ()
    if not playing then
        return
    end
    local minds = ai_minds or sim.query.minds({ current = true })
    for _, mind in minds do
        local player = mind.player
        if player ~= nil and (ai_minds ~= nil or join_board.role_of(mind) == "ai") then
            local core = authorized(player)
            if core ~= nil then
                show_console(player, core, false)
                return
            end
        end
    end
    end_session()
end

function console.install(behavior: Definition): ()
    camera_network.on_unavailable(function(mac: string)
        local screen = active
        if screen ~= nil and screen.watching ~= nil and screen.watching.mac == mac then
            close_camera(screen)
        end
    end)
    sim.handle("camera.open.done", { kind = "react" }, function(ev: CameraOpenDonePayload)
        local screen = active
        if ev.result == "done" or screen == nil or screen.watching == nil then
            return
        end
        if ev.token == CAMERA .. "/" .. screen.watching.mac then
            close_camera(screen)
            screen.note = panel.label("refused")
        end
    end)
    turbine_service.on_uplink_order(telemetry.take_order)
    door_order.register()
    door_order.listen(function(leaf: Handle)
        local screen = active
        local selected = if screen ~= nil then screen.selected else nil
        if screen ~= nil and selected ~= nil and sim.resolve(selected.entity) == leaf then
            screen.note = panel.label("refused")
        end
    end)
    shell.register()
    panel.register()
    behavior:handle("entity.spawn.done", { kind = "react" }, function(ev: EntitySpawnDonePayload)
        local mind = ev.seat
        local player = if mind then mind.player else nil
        if player then
            open_or_refresh(player, false)
        end
    end)
    behavior:handle("body.threshold.done", { kind = "react" }, function()
        console.on_second()
    end)
    sim.handle("control.remote.ended", { kind = "react" }, function(ev: ControlRemoteEndedPayload)
        if shell.ended(ev) then
            open_or_refresh(ev.participant, false)
        end
    end)
end

function console.install_mode(behavior: Definition): ()
    behavior:handle("round.bootstrap", { kind = "react" }, function()
        playing = false
        active = nil
        telemetry.reset()
        shell.reset()
    end)
    behavior:handle("round.start", { kind = "react" }, function()
        playing = true
        console.on_second()
    end)
    behavior:handle("clock.second", { kind = "react" }, function(ev: ClockSecondPayload)
        local minds = join_board.on_second(ev, "ai")
        if minds then
            console.on_second(minds)
        end
    end)
    behavior:handle("player.join.done", { kind = "react" }, function(ev: PlayerJoinDonePayload)
        local body = ev.body
        local mind = if body ~= nil then body.mind else nil
        local player = if mind ~= nil then mind.player else nil
        if ev.result == "done" and player ~= nil then
            open_or_refresh(player, false)
        end
    end)
    behavior:handle("participant.join.done", { kind = "react" }, function(ev: ParticipantJoinDonePayload)
        open_or_refresh(ev.participant, true)
    end)
    behavior:handle("ui.action", { kind = "react" }, on_action)
    behavior:handle("round.end", { kind = "react" }, function()
        playing = false
        end_session()
        shell.reset()
    end)
end

return console
