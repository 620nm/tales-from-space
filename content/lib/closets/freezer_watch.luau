-- Preserves loose organs and dead corpses' seated organic organs inside a shut,
-- powered freezer (`code/modules/surgery/organs/_organ.dm:159-171`).
-- Losing power releases preservation immediately while keeping the watch armed
-- so restored power re-preserves the contents.
local data = require("@lib/closets/data")
local preserved_organ = require("@lib/medical/preserved_organ")

local freezer_watch = {}
freezer_watch.WATCH_TIMER = "lunatic/tfs:freezer_watch"
freezer_watch.PRUNE_TIMER = "lunatic/tfs:freezer_prune"

local PASS_SECONDS = 1.0
local PRUNE_SECONDS = 5.0

type FreezerWatch = {
    key: string,
    freezer: Handle,
    held: { Handle },
}

type FreezerContents = {
    organs: { Handle },
    has_living: boolean,
}

local watches: { [string]: FreezerWatch } = {}

local function has_watches(): boolean
    for _ in watches do
        return true
    end
    return false
end

local function contains_handle(list: { Handle }, wanted: Handle): boolean
    for _, entry in list do
        if entry == wanted then
            return true
        end
    end
    return false
end

local function collect_corpse_organs(body: Handle, out: { Handle }): ()
    if body.alive ~= true then
        return
    end
    local sockets = sim.sockets(body)
    if sockets == nil then
        return
    end
    local ids: { string } = {}
    for id in sockets do
        ids[#ids + 1] = id
    end
    table.sort(ids)
    for _, id in ids do
        local sock = sockets[id]
        local seated = sock.seated
        if seated ~= false and preserved_organ.can_preserve_tags(sock.tags) then
            out[#out + 1] = seated
        end
    end
end

local function read_contents(freezer: Handle): FreezerContents
    local reading: FreezerContents = { organs = {}, has_living = false }
    for _, item in freezer.contents or {} do
        local organ = sim.organ(item)
        if organ ~= nil then
            if preserved_organ.can_preserve(organ) then
                reading.organs[#reading.organs + 1] = item
            end
        else
            local body = sim.body.read(item)
            if body ~= nil then
                if body.animate == true then
                    reading.has_living = true
                else
                    collect_corpse_organs(item, reading.organs)
                end
            end
        end
    end
    return reading
end

local function hold_organs(watch: FreezerWatch, wanted: { Handle }): ()
    for index = #watch.held, 1, -1 do
        local organ = watch.held[index]
        if not contains_handle(wanted, organ) then
            preserved_organ.release(watch.key, organ)
            table.remove(watch.held, index)
        end
    end
    for _, organ in wanted do
        if not contains_handle(watch.held, organ) then
            preserved_organ.acquire(watch.key, organ)
            watch.held[#watch.held + 1] = organ
        end
    end
end

local function release_all(watch: FreezerWatch): ()
    hold_organs(watch, {})
end

local function forget(watch: FreezerWatch): ()
    if watches[watch.key] == watch then
        watches[watch.key] = nil
    end
end

local function pass(watch: FreezerWatch): boolean
    local freezer = watch.freezer
    if freezer.alive ~= true or freezer.state == data.open_state then
        release_all(watch)
        forget(watch)
        return false
    end
    local reading = read_contents(freezer)
    if sim.is_powered(freezer) then
        hold_organs(watch, reading.organs)
    else
        release_all(watch)
    end
    local keep = #reading.organs > 0 or reading.has_living
    if not keep then
        forget(watch)
    end
    return keep
end

local function watch_of(freezer: Handle): FreezerWatch
    local key = tostring(freezer)
    local existing = watches[key]
    if existing ~= nil then
        return existing
    end
    local watch: FreezerWatch = {
        key = key,
        freezer = freezer,
        held = {},
    }
    watches[key] = watch
    return watch
end

local function schedule_prune(): ()
    if not has_watches() then
        return
    end
    if sim.timer.remaining({ scope = "round", id = freezer_watch.PRUNE_TIMER }) == nil then
        sim.timer.schedule({
            id = freezer_watch.PRUNE_TIMER,
            scope = "round",
            delay_seconds = PRUNE_SECONDS,
        })
    end
end

local function prune_dead(): ()
    local dead: { string } = {}
    for key, watch in watches do
        if watch.freezer.alive ~= true then
            dead[#dead + 1] = key
        end
    end
    table.sort(dead)
    for _, key in dead do
        local watch = watches[key]
        if watch ~= nil then
            release_all(watch)
            forget(watch)
        end
    end
    if has_watches() then
        sim.timer.schedule({
            id = freezer_watch.PRUNE_TIMER,
            scope = "round",
            delay_seconds = PRUNE_SECONDS,
        })
    end
end

function freezer_watch.start(freezer: Handle): ()
    if freezer.alive ~= true then
        return
    end
    watch_of(freezer)
    sim.timer.schedule({
        id = freezer_watch.WATCH_TIMER,
        scope = freezer,
        delay_seconds = sim.seconds(1),
    })
    schedule_prune()
end

function freezer_watch.on_close_done(ev: ContainerCloseDonePayload): ()
    local freezer = ev.self
    if ev.result ~= "done" or freezer == nil then
        return
    end
    freezer_watch.start(freezer)
end

function freezer_watch.on_open_done(ev: ContainerOpenDonePayload): ()
    local freezer = ev.subject
    if ev.result ~= "done" or freezer == nil then
        return
    end
    local watch = watches[tostring(freezer)]
    if watch ~= nil then
        release_all(watch)
        forget(watch)
    end
    sim.timer.cancel({ scope = freezer, id = freezer_watch.WATCH_TIMER })
end

function freezer_watch.on_timer_fire(ev: TimerFirePayload): ()
    if ev.timer == freezer_watch.PRUNE_TIMER then
        prune_dead()
        return
    end
    if ev.timer ~= freezer_watch.WATCH_TIMER then
        return
    end
    local freezer = ev.scope_entity
    if freezer == nil then
        return
    end
    local watch = watches[tostring(freezer)]
    if watch == nil then
        return
    end
    if pass(watch) then
        sim.timer.schedule({
            id = freezer_watch.WATCH_TIMER,
            scope = freezer,
            delay_seconds = PASS_SECONDS,
        })
    end
end

function freezer_watch.on_despawn(_ev: EntityDespawnDonePayload): ()
    prune_dead()
end

function freezer_watch.reset(): ()
    table.clear(watches)
end

return freezer_watch
