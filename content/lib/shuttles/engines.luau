-- What a trip sounds like: engines starting, the launch, the arrival.
-- tgstation/code/modules/shuttle/mobile_port/mobile_port.dm:660-703. Each
-- moment has a loud clip for the berth and a muffled one for whoever is past
-- its reach (`beyond` in sounds.luau).
local berths = require("@lib/shuttles/berths")

local engines = {}
engines.BEGIN = "engines_begin"
engines.LAUNCH = "engines_launch"
engines.ARRIVE = "engines_arrive"

local CLIPS: { [string]: { near: string, far: string } } = {
    [engines.BEGIN] = { near = "shuttle_begin", far = "shuttle_begin_far" },
    [engines.LAUNCH] = { near = "shuttle_launch", far = "shuttle_launch_far" },
    [engines.ARRIVE] = { near = "shuttle_arrive", far = "shuttle_arrive_far" },
}
table.freeze(CLIPS)

function engines.owns(key: string?): boolean
    return key ~= nil and CLIPS[key] ~= nil
end

-- Runs at a berth console or at the cabin panel. A trip that has changed its
-- plan since the cue was set stays silent.
local function play(key: string, at: TileAddress): ()
    local clips = CLIPS[key]
    sim.sound.play({ sound = clips.near, at = at })
    sim.sound.play({ sound = clips.far, at = at })
end

engines.play = play

function engines.fire(ev: TimerFirePayload): ()
    local source = ev.scope_entity
    local at = if source then source.tile else nil
    local route = if source then berths.route(source) else nil
    local flight = if route then berths.flight(route) else nil
    local key = ev.key
    if not at or not flight or not key or not engines.owns(key) or flight.serial ~= ev.payload.serial then
        return
    end
    play(key, at)
end

return table.freeze(engines)
