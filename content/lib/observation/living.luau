local living_observe = {}
living_observe.PLAN = "room_observer"
living_observe.TRACKED_TAG = "lunatic/tfs:tracked_observer"
living_observe.STEP_TIMER = "lunatic/tfs:living_observe_step"
local CHANNEL = "ghost"
export type Render = (player: Player, choice: "leave" | "return" | "none", status: string?, opening: boolean) -> ()
export type StaffCheck = (player: Player) -> boolean
export type Phase = "offered" | "pending" | "active" | "returning"
export type Trip = { id: number, phase: Phase, body: EntityRef }
export type Request = { id: number, body: EntityRef, at: TileAddress }
type PendingStep =
    | {
        kind: "seat",
        request: Request,
        source: Handle,
        mind: Mind,
        is_staff: StaffCheck,
        render: Render,
    }
    | {
        kind: "confirm_seat",
        request: Request,
        source: Handle,
        mind: Mind,
        is_staff: StaffCheck,
        render: Render,
    }
    | {
        kind: "confirm_recover",
        request: Request,
        source: Handle,
        mind: Mind,
        is_staff: StaffCheck,
        render: Render,
    }
    | {
        kind: "confirm_return",
        mind: Mind,
        prior: Handle,
        trip_id: number,
        render: Render,
    }
type MindTrip = { mind: Mind, trip: Trip }
local requests: { Request } = {}
living_observe.requests = requests
local pending_steps: { [string]: PendingStep } = {}
local trips: { MindTrip } = {}
local next_id = 0
local function reset(): ()
    table.clear(requests)
    table.clear(pending_steps)
    table.clear(trips)
    next_id = 0
end
local function schedule_step(observer: Handle, step: PendingStep): ()
    pending_steps[tostring(observer)] = step
    sim.timer.schedule({
        id = living_observe.STEP_TIMER,
        scope = observer,
        delay_seconds = sim.seconds(1),
    })
end
-- During one sweep the next trip often belongs to the next Mind. A
-- mismatch or removal falls back to the authoritative identity search.
local function read_trip(mind: Mind, hint: number?): (Trip?, number)
    local entry = if hint ~= nil then trips[hint] else nil
    if hint ~= nil and entry ~= nil and entry.mind == mind then
        return entry.trip, hint + 1
    end
    for index, row in trips do
        if row.mind == mind then
            return row.trip, index + 1
        end
    end
    return nil, hint or 1
end
local function clear_trip(mind: Mind): ()
    for index, entry in trips do
        if entry.mind == mind then
            table.remove(trips, index)
            return
        end
    end
end
local function new_trip(phase: Phase, body: EntityRef, id: number?): Trip
    if id == nil then
        next_id += 1
    end
    return { id = id or next_id, phase = phase, body = body }
end
local function append_trip(mind: Mind, trip: Trip): ()
    trips[#trips + 1] = { mind = mind, trip = trip }
end
local function write_trip(mind: Mind, phase: Phase, body: EntityRef, id: number?): Trip
    local trip = new_trip(phase, body, id)
    for _, entry in trips do
        if entry.mind == mind then
            entry.trip = trip
            return trip
        end
    end
    append_trip(mind, trip)
    return trip
end
local function direct_tile(body: Handle): TileAddress?
    return body.tile
end
local function live(read: BodyRead?): boolean
    return read ~= nil and read.animate and read.plan ~= living_observe.PLAN
end
-- The caller read or cleared this Mind's row, with no callback before this write.
local function offer_live(
    mind: Mind,
    body: Handle,
    render: Render,
    opening: boolean,
    current: Trip?
): ()
    local player = mind.player
    if player == nil or player.mind ~= mind then
        return
    end
    local body_ref = body:ref()
    if current == nil then
        append_trip(mind, new_trip("offered", body_ref, nil))
    else
        write_trip(mind, "offered", body_ref, nil)
    end
    render(player, "leave", "living", opening)
end
local function rides(mind: Mind, body: Handle): boolean
    local player = mind.player
    return player ~= nil and body.mind == mind and player.mind == mind and player.body == body
end
local function track(observer: Handle): ()
    sim.tag.add({ entity = observer, tag = living_observe.TRACKED_TAG })
end
local function discard_if_empty(observer: Handle?): ()
    if observer ~= nil and observer.mind == nil then sim.entity.despawn({ entity = observer }) end
end
local function retire(mind: Mind, observer: Handle): ()
    clear_trip(mind)
    sim.body.set_facts({
        entity = observer,
        facts = { animate = false, controllable = false, label = "Dead" },
    })
    local player = mind.player
    if player ~= nil then
        ui.close_participant({ participant = player, channel = CHANNEL })
    end
end
local function pending(mind: Mind, request: Request): boolean
    local trip = read_trip(mind)
    return trip ~= nil and trip.phase == "pending" and trip.id == request.id and trip.body == request.body
end
local function refuse(
    request: Request,
    source: Handle?,
    mind: Mind?,
    observer: Handle?,
    is_staff: StaffCheck,
    render: Render
): ()
    discard_if_empty(observer)
    if mind == nil or not pending(mind, request) then
        return
    end
    local player = mind.player
    if player == nil then
        return
    end
    if source ~= nil and rides(mind, source) and live(sim.body.read(source)) and not is_staff(player) then
        clear_trip(mind)
        render(player, "leave", "refused", false)
    else
        clear_trip(mind)
        ui.close_participant({ participant = player, channel = CHANNEL })
    end
end
local function is_seated(request: Request, source: Handle, mind: Mind, observer: Handle, is_staff: StaffCheck): boolean
    local player = mind.player
    if player == nil then
        return false
    end
    local trip = read_trip(mind)
    local observer_read = sim.body.read(observer)
    local source_read = sim.body.read(source)
    return trip ~= nil
        and trip.id == request.id
        and trip.body == request.body
        and (trip.phase == "pending" or trip.phase == "active")
        and observer.mind == mind
        and player.mind == mind
        and player.body == observer
        and not is_staff(player)
        and mind.prior == source
        and source.mind == nil
        and observer_read ~= nil
        and observer_read.plan == living_observe.PLAN
        and observer_read.animate == true
        and observer_read.controllable == false
        and source_read ~= nil
        and source_read.animate == true
        and direct_tile(source) == request.at
        and direct_tile(observer) == request.at
end
local function prior_is_living(prior: Handle?): boolean
    local read = if prior ~= nil then sim.body.read(prior) else nil
    return read ~= nil and read.animate == true
end
local function retire_if_prior_lost(mind: Mind, observer: Handle): boolean
    if not prior_is_living(mind.prior) then
        retire(mind, observer)
        return true
    end
    return false
end
local function return_to_prior(mind: Mind, observer: Handle, render: Render): ()
    local player = mind.player
    if player == nil then
        return
    end
    local prior = mind.prior
    if prior == nil or not prior_is_living(prior) then
        retire(mind, observer)
        return
    end
    local trip = read_trip(mind)
    if trip == nil or trip.phase ~= "active" or trip.body ~= prior:ref() then
        render(player, "none", "living_waiting", false)
        return
    end
    write_trip(mind, "returning", trip.body, trip.id)
    if not sim.control.seat({ mind = mind, entity = prior }) then
        write_trip(mind, "active", prior:ref(), trip.id)
        render(player, "return", "return_refused", false)
        return
    end
    render(player, "none", "living_waiting", false)
    schedule_step(observer, {
        kind = "confirm_return",
        mind = mind,
        prior = prior,
        trip_id = trip.id,
        render = render,
    })
end
local function recover_bad_seat(
    request: Request,
    source: Handle,
    mind: Mind,
    observer: Handle,
    is_staff: StaffCheck,
    render: Render
): ()
    if mind.player == nil then
        return
    end
    if source.mind ~= nil or not live(sim.body.read(source)) or not sim.control.seat({ mind = mind, entity = source }) then
        retire(mind, observer)
        return
    end
    schedule_step(observer, {
        kind = "confirm_recover",
        request = request,
        source = source,
        mind = mind,
        is_staff = is_staff,
        render = render,
    })
end
function living_observe.on_spawned(ev: EntitySpawnDonePayload, is_staff: StaffCheck, render: Render): ()
    local request = table.remove(requests, 1)
    local observer = ev.entity
    if request == nil then
        discard_if_empty(observer)
        return
    end
    local source = sim.resolve(request.body)
    local mind = if source ~= nil then source.mind else nil
    local player = if mind ~= nil then mind.player else nil
    local source_read = if source ~= nil then sim.body.read(source) else nil
    local observer_read = if observer ~= nil then sim.body.read(observer) else nil
    local valid = ev.result == "done"
        and source ~= nil
        and mind ~= nil
        and player ~= nil
        and pending(mind, request)
        and rides(mind, source)
        and not is_staff(player)
        and source_read ~= nil
        and source_read.animate
        and direct_tile(source) == request.at
        and observer ~= nil
        and observer.mind == nil
        and observer_read ~= nil
        and observer_read.plan == living_observe.PLAN
        and direct_tile(observer) == request.at
    if not valid or source == nil or mind == nil or observer == nil then
        refuse(request, source, mind, observer, is_staff, render)
        return
    end
    sim.body.set_facts({ entity = observer, facts = { controllable = false } })
    schedule_step(observer, {
        kind = "seat",
        request = request,
        source = source,
        mind = mind,
        is_staff = is_staff,
        render = render,
    })
end
function living_observe.on_timer_fire(ev: TimerFirePayload): ()
    if ev.timer ~= living_observe.STEP_TIMER then
        return
    end
    local observer = ev.scope_entity
    if observer == nil then
        return
    end
    local key = tostring(observer)
    local step = pending_steps[key]
    if step == nil then
        return
    end
    pending_steps[key] = nil
    if step.kind == "seat" then
        local mind, source, request = step.mind, step.source, step.request
        local current_player = mind.player
        local current_read = sim.body.read(observer)
        local current_source_read = sim.body.read(source)
        local ready = current_player ~= nil
            and pending(mind, request)
            and source.mind == mind
            and current_player.mind == mind
            and current_player.body == source
            and not step.is_staff(current_player)
            and current_source_read ~= nil
            and current_source_read.animate
            and direct_tile(source) == request.at
            and observer.mind == nil
            and current_read ~= nil
            and current_read.plan == living_observe.PLAN
            and current_read.animate
            and not current_read.controllable
            and direct_tile(observer) == request.at
        if not ready then
            refuse(request, source, mind, observer, step.is_staff, step.render)
            return
        end
        if not sim.control.seat({ mind = mind, entity = observer }) then
            refuse(request, source, mind, observer, step.is_staff, step.render)
            return
        end
        schedule_step(observer, {
            kind = "confirm_seat",
            request = request,
            source = source,
            mind = mind,
            is_staff = step.is_staff,
            render = step.render,
        })
    elseif step.kind == "confirm_seat" then
        local mind, source, request = step.mind, step.source, step.request
        if is_seated(request, source, mind, observer, step.is_staff) then
            write_trip(mind, "active", source:ref(), request.id)
            track(observer)
            local player = mind.player
            if player ~= nil then
                step.render(player, "return", nil, false)
            end
        elseif observer.mind == mind then
            track(observer)
            recover_bad_seat(request, source, mind, observer, step.is_staff, step.render)
        else
            refuse(request, source, mind, observer, step.is_staff, step.render)
        end
    elseif step.kind == "confirm_recover" then
        local mind, source, request = step.mind, step.source, step.request
        local player = mind.player
        if player == nil then
            return
        end
        if source.mind == mind and player.mind == mind and player.body == source
            and mind.prior == nil and observer.mind == nil
        then
            if step.is_staff(player) then
                clear_trip(mind)
                ui.close_participant({ participant = player, channel = CHANNEL })
            else
                write_trip(mind, "offered", request.body, request.id)
                step.render(player, "leave", "refused", false)
            end
            sim.entity.despawn({ entity = observer })
        elseif observer.mind == mind then
            retire(mind, observer)
        else
            discard_if_empty(observer)
            clear_trip(mind)
        end
    elseif step.kind == "confirm_return" then
        local mind, prior = step.mind, step.prior
        local current = mind.player
        if current ~= nil
            and prior.mind == mind
            and current.mind == mind
            and current.body == prior
            and mind.prior == nil
            and observer.mind == nil
        then
            write_trip(mind, "offered", prior:ref())
            sim.entity.despawn({ entity = observer })
            step.render(current, "leave", "living", false)
        elseif observer.mind == mind then
            if retire_if_prior_lost(mind, observer) then
                return
            end
            local current_prior = mind.prior
            if current_prior ~= nil and prior_is_living(current_prior) then
                write_trip(mind, "active", current_prior:ref(), step.trip_id)
            end
            if current ~= nil then
                step.render(current, "return", "return_refused", false)
            end
        end
    end
end
living_observe.reset = reset
living_observe.read_trip = read_trip
living_observe.write_trip = write_trip
living_observe.clear_trip = clear_trip
living_observe.live = live
living_observe.rides = rides
living_observe.direct_tile = direct_tile
living_observe.offer_live = offer_live
living_observe.retire_if_prior_lost = retire_if_prior_lost
living_observe.return_to_prior = return_to_prior

return living_observe
