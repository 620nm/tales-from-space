-- One reading per hatch, one document and mounted perspective per reader.
local intake = require("@lib/process/intake")
local sonar = require("@lib/process/intake_sonar")

local monitor = {}

type Reader = {
    actor: Handle,
    player: Player?,
    revision: number,
    site: TileAddress?,
    attempt: number?,
    retry: boolean?,
}
type Watch = {
    body: Handle,
    camera: string,
    readers: { [string]: Reader },
}

local CHANNEL = "intake"
local TIMER = "lunatic/tfs:intake.monitor"
local REFRESH_SECONDS = 0.4
local ACTIONS: { [string]: number } = {
    lower = 0,
    raise = 0,
    bottom = 0,
    stow = 0,
    stop = 0,
    start = 0,
    shutdown = 0,
    service = 1,
}
table.freeze(ACTIONS)

local watches: { [string]: Watch } = {}
local sequence = 0

local function serial(): number
    sequence += 1
    return sequence
end

local function participant(actor: Handle): Player?
    local mind = actor.mind
    return if mind then mind.player else nil
end

-- The round timer can retire a watch even if its hatch has been destroyed.
local function schedule(owner: string): boolean
    return sim.timer.schedule({
        scope = "round",
        key = owner,
        id = TIMER,
        delay_seconds = REFRESH_SECONDS,
    }) == nil
end

local function retire_if_empty(owner: string, watch: Watch): ()
    for _ in watch.readers do
        return
    end
    watches[owner] = nil
end

local function camera(watch: Watch, reader: Reader, head: TileAddress?, probe: boolean): ()
    local player = reader.player
    if not player or not head then
        -- Loss of clarity or custody independently retires the engine slot.
        reader.site = nil
        return
    end
    local same = reader.site == head
    if (same or reader.retry) and not probe then
        return
    end
    local token = {
        kind = TIMER,
        owner = tostring(watch.body),
        viewer = tostring(reader.actor),
        attempt = serial(),
    }
    reader.attempt = token.attempt
    local refusal: CameraRefusal?
    if same then
        -- A brief obstruction between readings can have retired the feed.
        -- Same-site moves cost no switch token and preserve the picture.
        refusal = sim.camera.move({ participant = player, key = watch.camera, at = head, token = token })
    else
        refusal = sim.camera.open({
            participant = player,
            key = watch.camera,
            at = head,
            custody_anchor = watch.body,
            custody_channel = CHANNEL,
            color = true,
            sound = false,
            visible_chat = false,
            inspect = false,
            context_menu = false,
            token = token,
        })
    end
    reader.site = if refusal == nil then head else nil
    reader.retry = refusal ~= nil
end

local function publish(watch: Watch, opening: Reader?, probe: boolean): ()
    local body = watch.body
    local owner = tostring(body)
    local view = intake.panel(body)
    local head = intake.head(body)
    local clear = sim.camera.clear(body)
    local optical = if clear then head else nil
    if optical then
        view.camera = watch.camera
    elseif clear == false and head then
        view.sonar = sonar.scan(head)
    end

    local keys: { string } = {}
    if opening then
        keys[1] = tostring(opening.actor)
    else
        for key in watch.readers do
            keys[#keys + 1] = key
        end
        table.sort(keys)
    end
    for _, key in keys do
        local reader = watch.readers[key]
        local actor = reader.actor
        if not actor.alive or participant(actor) ~= reader.player then
            watch.readers[key] = nil
            continue
        end
        reader.revision = serial()
        local token = { kind = TIMER, owner = owner, viewer = key, revision = reader.revision }
        local refusal = if opening then ui.open({
            viewer = actor,
            owner = body,
            channel = CHANNEL,
            actions = ACTIONS,
            view = view,
            token = token,
        }) else ui.update({
            viewer = actor,
            owner = body,
            channel = CHANNEL,
            actions = ACTIONS,
            view = view,
            token = token,
        })
        if refusal then
            watch.readers[key] = nil
        else
            camera(watch, reader, optical, probe)
        end
    end
    retire_if_empty(owner, watch)
end

local function on_timer(ev: TimerFirePayload): ()
    local owner = ev.key
    if not owner then
        return
    end
    local watch = watches[owner]
    if not watch then
        return
    end
    if not watch.body.alive then
        watches[owner] = nil
        return
    end
    publish(watch, nil, true)
    if watches[owner] and not schedule(owner) then
        ui.close_all({ owner = watch.body, channel = CHANNEL })
        watches[owner] = nil
    end
end

local function completed(ev: UiOpenDonePayload | UiUpdateDonePayload | CameraOpenDonePayload | CameraMoveDonePayload): ()
    if ev.result == "done" then
        return
    end
    local token = ev.token
    if type(token) ~= "table" then
        return
    end
    local fields = token :: { [string]: unknown }
    local owner, viewer = fields.owner, fields.viewer
    if fields.kind ~= TIMER or type(owner) ~= "string" or type(viewer) ~= "string" then
        return
    end
    local watch = watches[owner]
    if not watch then
        return
    end
    local reader = watch.readers[viewer]
    if not reader then
        return
    end
    if fields.revision == reader.revision and ev.reason ~= "viewer_disabled" then
        watch.readers[viewer] = nil
        retire_if_empty(owner, watch)
    elseif fields.attempt and fields.attempt == reader.attempt then
        reader.site = nil
        reader.retry = true
    end
end

function monitor.open(body: Handle, actor: Handle): ()
    -- Only crew at the controls can read either instrument. A departed
    -- viewpoint's read-only document range cannot carry the sonar feed.
    if actor.kind ~= "body" then
        return
    end
    local owner, viewer = tostring(body), tostring(actor)
    local watch = watches[owner]
    if not watch then
        if not schedule(owner) then
            return
        end
        watch = { body = body, camera = "intake." .. serial(), readers = {} }
        watches[owner] = watch
    end
    local player = participant(actor)
    local reader = watch.readers[viewer]
    if reader and reader.player == player then
        publish(watch, reader, not reader.retry)
        return
    end
    local opening: Reader = { actor = actor, player = player, revision = 0 }
    watch.readers[viewer] = opening
    publish(watch, opening, true)
end

function monitor.refresh(body: Handle): ()
    local watch = watches[tostring(body)]
    if watch and body.alive then
        publish(watch, nil, false)
    end
end

function monitor.register(): ()
    local timer = sim.define("timer", TIMER, { scope = "round", keyed = true })
    timer:handle("timer.fire", { kind = "react" }, on_timer)
    sim.handle("ui.open.done", { kind = "react" }, completed)
    sim.handle("ui.update.done", { kind = "react" }, completed)
    sim.handle("camera.open.done", { kind = "react" }, completed)
    sim.handle("camera.move.done", { kind = "react" }, completed)
    sim.handle("round.bootstrap", { kind = "react" }, function()
        table.clear(watches)
    end)
end

return monitor
