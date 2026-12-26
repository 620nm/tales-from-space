-- Preserves loose organs and dead corpses' seated organs inside a shut,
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

type HeldOrgan = {
    handle: Handle,
    slot: string,
}

type FreezerWatch = {
    key: string,
    freezer: Handle,
    organs: { HeldOrgan },
    bodies: { Handle },
}

type FreezerContents = {
    organs: { HeldOrgan },
    bodies: { Handle },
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

local function contains_organ(list: { HeldOrgan }, wanted: Handle): boolean
    for _, entry in list do
        if entry.handle == wanted then
            return true
        end
    end
    return false
end

local function set_organ_preserved(organ: HeldOrgan, held: boolean): ()
    if organ.handle.alive ~= true then
        return
    end
    sim.component.set_condition({
        host = organ.handle,
        selector = organ.slot,
        condition = preserved_organ.condition,
        held = held,
    })
end

local function set_body_preserved(body: Handle, held: boolean): ()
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
        sim.component.set_condition({
            host = body,
            selector = id,
            condition = preserved_organ.condition,
            held = held,
        })
    end
end

local function read_contents(freezer: Handle): FreezerContents
    local reading: FreezerContents = { organs = {}, bodies = {} }
    for _, item in freezer.contents or {} do
        local organ = sim.organ(item)
        if organ ~= nil then
            reading.organs[#reading.organs + 1] = { handle = item, slot = organ.slot }
        else
            local body = sim.body.read(item)
            if body ~= nil and body.animate ~= true then
                reading.bodies[#reading.bodies + 1] = item
            end
        end
    end
    return reading
end

local function hold_organs(watch: FreezerWatch, wanted: { HeldOrgan }): ()
    for index = #watch.organs, 1, -1 do
        local entry = watch.organs[index]
        if not contains_organ(wanted, entry.handle) then
            set_organ_preserved(entry, false)
            table.remove(watch.organs, index)
        end
    end
    for _, entry in wanted do
        if not contains_organ(watch.organs, entry.handle) then
            set_organ_preserved(entry, true)
            watch.organs[#watch.organs + 1] = entry
        end
    end
end

local function hold_bodies(watch: FreezerWatch, wanted: { Handle }): ()
    for index = #watch.bodies, 1, -1 do
        local body = watch.bodies[index]
        if not contains_handle(wanted, body) then
            set_body_preserved(body, false)
            table.remove(watch.bodies, index)
        end
    end
    for _, body in wanted do
        if not contains_handle(watch.bodies, body) then
            set_body_preserved(body, true)
            watch.bodies[#watch.bodies + 1] = body
        end
    end
end

local function release_all(watch: FreezerWatch): ()
    hold_organs(watch, {})
    hold_bodies(watch, {})
end

local function forget(watch: FreezerWatch): ()
    if watches[watch.key] == watch then
        watches[watch.key] = nil
    end
end

local function pass(watch: FreezerWatch): boolean
    local freezer = watch.freezer
    if freezer.alive ~= true then
        release_all(watch)
        forget(watch)
        return false
    end
    if freezer.state == data.open_state then
        release_all(watch)
        return false
    end
    local reading = read_contents(freezer)
    if sim.is_powered(freezer) then
        hold_organs(watch, reading.organs)
        hold_bodies(watch, reading.bodies)
    else
        release_all(watch)
    end
    return #reading.organs > 0 or #reading.bodies > 0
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
        organs = {},
        bodies = {},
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
    end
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
    watches = {}
end

return freezer_watch
