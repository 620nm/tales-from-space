-- The panes of one reader of a camera console or `camera_monitor.app`, and the
-- live feed behind each: opening, moving, switching and closing it.
local camera_console_view = require("@lib/security/camera_console_view")
local camera_network = require("@lib/security/camera_network")

local camera_panes = {}

type PaneState = camera_console_view.PaneState
type ReaderSession = camera_console_view.ReaderSession
type Watch = camera_console_view.Watch

camera_panes.FEED_TOKEN = "camera_console_feed"

function camera_panes.close_feed(session: ReaderSession, pane: PaneState): ()
    if pane.camera ~= nil then
        local old_camera = pane.camera
        pane.camera = nil
        camera_network.remove_watcher(old_camera)
    end
    pane.mac = nil
    pane.label = nil
    if session.participant ~= nil then
        sim.camera.close({
            participant = session.participant,
            key = pane.key,
        })
    end
end

function camera_panes.find(session: ReaderSession, pane_id: number): (PaneState?, number?)
    for i = 1, #session.panes do
        local pane = session.panes[i]
        if pane.pane_id == pane_id then
            return pane, i
        end
    end
    return nil, nil
end

local function feed_token(
    watch: Watch,
    session: ReaderSession,
    pane: PaneState,
    reopened: boolean
): { [string]: unknown }
    return {
        kind = camera_panes.FEED_TOKEN,
        console = tostring(watch.console),
        reader = tostring(session.viewer),
        gen = session.gen,
        pane = pane.pane_id,
        reopened = reopened,
    }
end

-- Put `pane`'s switches on the feed it already has. A feed the engine closed
-- by itself answers `unknown_camera` to `on_feed_done`.
function camera_panes.apply_switches(
    watch: Watch,
    session: ReaderSession,
    pane: PaneState,
    reopened: boolean
): CameraRefusal?
    if pane.camera == nil or session.participant == nil then
        return nil
    end
    return sim.camera.move({
        participant = session.participant,
        key = pane.key,
        target = pane.camera,
        label = pane.label,
        color = pane.color,
        sound = pane.sound,
        visible_chat = pane.visible_chat,
        inspect = pane.inspect,
        context_menu = pane.context_menu,
        token = feed_token(watch, session, pane, reopened),
    })
end

function camera_panes.show(
    watch: Watch,
    session: ReaderSession,
    pane: PaneState,
    entry: camera_network.CameraEntry
): boolean
    local participant = session.participant
    if participant == nil then
        return false
    end
    local prev_camera = pane.camera
    if prev_camera == nil then
        local refusal = sim.camera.open({
            participant = participant,
            key = pane.key,
            target = entry.entity,
            label = entry.name,
            custody_anchor = watch.console,
            custody_channel = watch.channel,
            color = pane.color,
            sound = pane.sound,
            visible_chat = pane.visible_chat,
            inspect = pane.inspect,
            context_menu = pane.context_menu,
            token = feed_token(watch, session, pane, false),
        })
        if refusal ~= nil then
            return false
        end
        pane.mac = entry.mac
        pane.label = entry.name
        pane.camera = entry.entity
        camera_network.add_watcher(entry.entity)
        return true
    end
    local refusal = sim.camera.move({
        participant = participant,
        key = pane.key,
        target = entry.entity,
        label = entry.name,
        color = pane.color,
        sound = pane.sound,
        visible_chat = pane.visible_chat,
        inspect = pane.inspect,
        context_menu = pane.context_menu,
        token = feed_token(watch, session, pane, false),
    })
    if refusal ~= nil then
        camera_panes.close_feed(session, pane)
        return false
    end
    if prev_camera ~= entry.entity then
        camera_network.remove_watcher(prev_camera)
        camera_network.add_watcher(entry.entity)
    end
    pane.mac = entry.mac
    pane.label = entry.name
    pane.camera = entry.entity
    return true
end

function camera_panes.set_switch(pane: PaneState, name: string, value: boolean): boolean
    if name == "color" then
        pane.color = value
    elseif name == "sound" then
        pane.sound = value
    elseif name == "visible_chat" then
        pane.visible_chat = value
    elseif name == "inspect" then
        pane.inspect = value
    elseif name == "context_menu" then
        pane.context_menu = value
    else
        return false
    end
    return true
end

function camera_panes.get_switch(pane: PaneState, name: string): boolean?
    if name == "color" then
        return pane.color
    elseif name == "sound" then
        return pane.sound
    elseif name == "visible_chat" then
        return pane.visible_chat
    elseif name == "inspect" then
        return pane.inspect
    elseif name == "context_menu" then
        return pane.context_menu
    end
    return nil
end

function camera_panes.split_pair(raw: string?): (number?, string?)
    if type(raw) ~= "string" then
        return nil, nil
    end
    local sep = string.find(raw, ":", 1, true)
    if sep == nil then
        return nil, nil
    end
    local pane_id = tonumber(string.sub(raw, 1, sep - 1))
    if pane_id == nil or pane_id < 1 or math.floor(pane_id) ~= pane_id then
        return nil, nil
    end
    return pane_id, string.sub(raw, sep + 1)
end

return table.freeze(camera_panes)
