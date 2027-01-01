-- Disposable playtest entry. Each press grants only the next console action.
local android_shell = require("@lib/remote/android_shell")
local ui_label = require("@lib/ui_label")

local console = {}

local CHANNEL = "perspectives"
local PULSE = "lunatic/tfs:perspective_sound"

-- The console has no physical actor. Each site emits its own sound.
local function pulse(ev: TimerFirePayload): ()
    local marker = assert(ev.scope_entity)
    local at = assert(marker.tile)
    local sound = if ev.payload.step == 1 then "crowbar_pickup"
        elseif ev.payload.step == 2 then "wrench_pickup"
        else "screwdriver_pickup"
    assert(not sim.sound.play({ sound = sound, at = at }))
end

local function cue(site: Handle, step: number): ()
    assert(not sim.timer.schedule({
        id = PULSE,
        scope = site,
        key = tostring(step),
        delay_seconds = 0.1,
        payload = { step = step },
    }))
end

local function offer(player: Player, action: string, label: string): ()
    local view: JsonObjectInput = { labels = { [action] = ui_label.pack("lunatic/tfs:" .. label) } }
    local actions = { [action] = 0 }
    if action == "open" then
        assert(not ui.open_participant({
            participant = player,
            channel = CHANNEL,
            title = sim.msg("lunatic/tfs:observe.title", {}),
            view = view,
            actions = actions,
        }))
    else
        assert(not ui.update_participant({
            participant = player,
            channel = CHANNEL,
            view = view,
            actions = actions,
        }))
    end
end

-- The perspective map has one spawn and two lights, one per work area.
local function far_light(): Handle
    for _, light in sim.query.things({ filter = { prototype = "light" } }).rows do
        local tile = light.tile
        if tile and tile.x > 32 then
            return light
        end
    end
    error("missing distant light")
end

local function clear_shell(near: TileAddress): ()
    for _, entity in sim.query.things({
        center = near,
        shape = { circle = { radius = 1 } },
        filter = { kind = "body", placement = "placed" },
    }).rows do
        if android_shell.is_android(entity) then
            assert(not sim.entity.despawn({ entity = entity }))
            return
        end
    end
    error("missing shell at spawn")
end

local function open(player: Player, key: string, lens: string, site: TileAddress): ()
    assert(not sim.camera.open({ participant = player, key = key, lens = lens, at = site, label = key }))
end

local function advance(ev: UiActionPayload): ()
    if ev.channel ~= CHANNEL then
        return
    end
    local player = ev.participant
    assert(not player.body)
    local spawn = sim.query.things({ filter = { prototype = "player_spawn" }, limit = 1 }).rows[1]
    local light = far_light()
    local near = assert(spawn.tile)
    local far = assert(light.tile)
    if ev.action == "open" then
        open(player, "eyes", "organic", near)
        open(player, "left", "monitor", near)
        open(player, "silent", "surveillance", far)
        open(player, "right", "monitor", near)
        offer(player, "listen", "entity.wrench.name")
    elseif ev.action == "listen" then
        -- Leave an empty tile for comparison with the opening frame.
        clear_shell(near)
        cue(light, 1)
        cue(spawn, 2)
        offer(player, "move", "ui.staff.move")
    elseif ev.action == "move" then
        assert(not sim.camera.move({ participant = player, key = "right", at = far, lens = "monitor" }))
        offer(player, "finish", "entity.screwdriver.name")
    elseif ev.action == "finish" then
        cue(spawn, 2)
        cue(light, 3)
        assert(not sim.camera.close({ participant = player, key = "eyes" }))
        assert(not ui.close_participant({ participant = player, channel = CHANNEL }))
    end
end

function console.install(behavior: Definition, role_id: string?): ()
    if role_id ~= nil then
        return
    end
    local timer = sim.define("timer", PULSE, { scope = "entity", keyed = true, payload_schema = "step:int" })
    timer:handle("timer.fire", { kind = "react" }, pulse)
    behavior:handle("round.playtest_assign", { kind = "transform", route = "lifecycle" }, function()
        return { assignments = {} }
    end)
    behavior:handle("participant.join.done", { kind = "react" }, function(ev: ParticipantJoinDonePayload)
        assert(not ev.participant.body)
        offer(ev.participant, "open", "ui.pipe.open")
    end)
    behavior:handle("ui.action", { kind = "react" }, advance)
end

return console
