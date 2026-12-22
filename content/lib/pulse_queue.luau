-- A short animation per event, never more than one behind: a push while a
-- pulse plays queues one more play, and further pushes are dropped.
--
-- One queue is a family of named pulses on an entity, all of one length.
-- The roster file declares it and says what a play looks like; this module
-- only decides when one starts and when the entity falls idle.
local pulse_queue = {}

-- One playing pulse on one entity.
type PulsePlay = {
    pulse: string,
    queued: boolean,
}

export type PulseSpec = {
    -- Owner-qualified id; the queue's entity field and timer hang off it.
    id: string,
    -- How long one play lasts.
    seconds: number,
    -- A play of `pulse` begins now, the first one or a queued one.
    on_start: (entity: Handle, pulse: string) -> (),
    -- `pulse` ended with nothing behind it, or with no power to go on.
    on_idle: (entity: Handle, pulse: string) -> (),
}

export type PulseQueue = {
    read spec: PulseSpec,
    read plays_key: string,
    read timer_id: string,
}

-- "started" and "queued" plays will each be seen; a dropped one never is.
export type PulsePush = "started" | "queued" | "dropped"

-- The most pulses one entity plays at once.
local MAX_PULSES = 32

local function plays_on(queue: PulseQueue, entity: Handle): { PulsePlay }
    return sim.field.get(entity, queue.plays_key) or {}
end

-- `plays` with `pulse`'s row replaced by `row`, or removed when it is nil.
local function with_play(plays: { PulsePlay }, pulse: string, row: PulsePlay?): { PulsePlay }
    local out: { PulsePlay } = {}
    for _, play in plays do
        if play.pulse ~= pulse then
            out[#out + 1] = play
        end
    end
    if row ~= nil then
        out[#out + 1] = row
    end
    return out
end

local function store(queue: PulseQueue, entity: Handle, plays: { PulsePlay }): EntityFieldRefusal?
    if #plays == 0 then
        return sim.field.clear({ entity = entity, key = queue.plays_key })
    end
    return sim.field.set({ entity = entity, key = queue.plays_key, value = plays })
end

local function play_of(plays: { PulsePlay }, pulse: string): PulsePlay?
    for _, play in plays do
        if play.pulse == pulse then
            return play
        end
    end
    return nil
end

local function start(queue: PulseQueue, entity: Handle, plays: { PulsePlay }, pulse: string): ()
    store(queue, entity, with_play(plays, pulse, { pulse = pulse, queued = false }))
    sim.timer.schedule({
        id = queue.timer_id,
        scope = entity,
        key = pulse,
        delay_seconds = queue.spec.seconds,
    })
    queue.spec.on_start(entity, pulse)
end

-- Whether `pulse` is playing on `entity`. Reads the world.
function pulse_queue.playing(queue: PulseQueue, entity: Handle, pulse: string): boolean
    return play_of(plays_on(queue, entity), pulse) ~= nil
end

-- Play `pulse` on `entity`, now or once the running play ends. Writes the
-- world and calls `on_start` when it starts now.
function pulse_queue.push(queue: PulseQueue, entity: Handle, pulse: string): PulsePush
    local plays = plays_on(queue, entity)
    local running = play_of(plays, pulse)
    if running == nil then
        if #plays >= MAX_PULSES then
            return "dropped"
        end
        start(queue, entity, plays, pulse)
        return "started"
    end
    if running.queued then
        return "dropped"
    end
    store(queue, entity, with_play(plays, pulse, { pulse = pulse, queued = true }))
    return "queued"
end

-- Stop every pulse on `entity` and forget what was queued, calling nothing
-- back: whoever clears repaints.
function pulse_queue.clear(queue: PulseQueue, entity: Handle): ()
    local plays = plays_on(queue, entity)
    if #plays == 0 then
        return
    end
    for _, play in plays do
        sim.timer.cancel({ id = queue.timer_id, scope = entity, key = play.pulse })
    end
    store(queue, entity, {})
end

local function on_timer_fire(queue: PulseQueue, ev: TimerFirePayload): ()
    local entity, pulse = ev.scope_entity, ev.key
    if entity == nil or pulse == nil or not entity.alive then
        return
    end
    local plays = plays_on(queue, entity)
    local ended = play_of(plays, pulse)
    if ended == nil then
        return
    end
    -- Nothing tells a pack that a cord died, so a queued play asks here.
    if ended.queued and sim.is_powered(entity) then
        start(queue, entity, plays, pulse)
        return
    end
    store(queue, entity, with_play(plays, pulse, nil))
    queue.spec.on_idle(entity, pulse)
end

-- Declare a queue's field and timer. A roster file calls it once at load.
function pulse_queue.define(spec: PulseSpec): PulseQueue
    local queue: PulseQueue = table.freeze({
        spec = spec,
        plays_key = spec.id .. "_plays",
        timer_id = spec.id .. "_timer",
    })
    sim.define("entity_field", queue.plays_key, {
        schema = {
            kind = "list",
            item = {
                kind = "record",
                fields = { pulse = "str", queued = "bool" },
            },
            max_len = MAX_PULSES,
        },
    })
    local timer = sim.define("timer", queue.timer_id, { scope = "entity", keyed = true })
    timer:handle("timer.fire", { kind = "react" }, function(ev: TimerFirePayload)
        on_timer_fire(queue, ev)
    end)
    return queue
end

return pulse_queue
