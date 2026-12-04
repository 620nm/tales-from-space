local living_observe = {}
living_observe.PLAN = "room_observer"
living_observe.STATE = "lunatic/tfs:living_observe_state"
living_observe.TRACKED = "lunatic/tfs:living_observe_tracked"
local CHANNEL = "ghost"
export type Render = (player: Player, choice: "leave" | "return" | "none", status: string?, opening: boolean) -> ()
export type StaffCheck = (player: Player) -> boolean
export type Phase = "offered" | "pending" | "active" | "returning"
export type Trip = { id: number, phase: Phase, body: EntityRef }
export type Request = { id: number, body: EntityRef, at: TileAddress }
local requests: { Request } = {}
living_observe.requests = requests
local next_id = 0
local function prepare_round(): ()
    if sim.var("mod", living_observe.TRACKED) == nil then
        table.clear(requests)
        sim.script_var.set({ scope = "mod", key = living_observe.TRACKED, value = {} })
    end
end
local function read_trip(mind: Mind): Trip?
    local value = mind.vars[living_observe.STATE]
    if type(value) ~= "table" then
        return nil
    end
    local trip = value :: any
    if type(trip.id) ~= "number"
        or trip.body == nil
        or (trip.phase ~= "offered" and trip.phase ~= "pending" and trip.phase ~= "active" and trip.phase ~= "returning")
    then
        return nil
    end
    return trip :: Trip
end
local function write_trip(mind: Mind, phase: Phase, body: EntityRef, id: number?): Trip
    if id == nil then
        next_id += 1
    end
    local trip: Trip = { id = id or next_id, phase = phase, body = body }
    mind.vars[living_observe.STATE] = trip
    return trip
end
local function direct_tile(body: Handle): TileAddress?
    return body.tile
end
local function live(body: Handle): boolean
    local read = sim.body.read(body)
    return read ~= nil and read.animate and read.controllable and read.plan ~= living_observe.PLAN
end
local function offer_live(mind: Mind, body: Handle, render: Render, opening: boolean): ()
    local player = mind.player
    if player == nil then
        return
    end
    local trip = read_trip(mind)
    local ref = body:ref()
    if trip == nil or trip.phase ~= "offered" or trip.body ~= ref then
        write_trip(mind, "offered", ref)
        render(player, "leave", "living", opening)
    elseif opening then
        render(player, "leave", "living", true)
    end
end
local function rides(mind: Mind, body: Handle): boolean
    local player = mind.player
    return player ~= nil and body.mind == mind and player.mind == mind and player.body == body
end
local function tracked(): { any } return (sim.var("mod", living_observe.TRACKED) :: { any }?) or {} end
local function track(observer: Handle): ()
    local list = tracked()
    table.insert(list, observer:ref())
    sim.script_var.set({ scope = "mod", key = living_observe.TRACKED, value = list })
end
local function discard_if_empty(observer: Handle?): ()
    if observer ~= nil and observer.mind == nil then sim.entity.despawn({ entity = observer }) end
end
local function retire(mind: Mind, observer: Handle): ()
    mind.vars[living_observe.STATE] = nil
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
    if source ~= nil and rides(mind, source) and live(source) and not is_staff(player) then
        mind.vars[living_observe.STATE] = nil
        render(player, "leave", "refused", false)
    else
        mind.vars[living_observe.STATE] = nil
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
    sim.spawn_task(observer, function()
        sim.sleep(1 / sim.tick_hz())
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
            render(current, "leave", "living", false)
        elseif observer.mind == mind then
            if retire_if_prior_lost(mind, observer) then
                return
            end
            local current_prior = mind.prior
            if current_prior ~= nil and prior_is_living(current_prior) then
                write_trip(mind, "active", current_prior:ref(), trip.id)
            end
            if current ~= nil then
                render(current, "return", "return_refused", false)
            end
        end
    end)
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
    if source.mind ~= nil or not live(source) or not sim.control.seat({ mind = mind, entity = source }) then
        retire(mind, observer)
        return
    end
    sim.spawn_task(observer, function()
        sim.sleep(1 / sim.tick_hz())
        local player = mind.player
        if player == nil then
            return
        end
        if source.mind == mind and player.mind == mind and player.body == source
            and mind.prior == nil and observer.mind == nil
        then
            if is_staff(player) then
                mind.vars[living_observe.STATE] = nil
                ui.close_participant({ participant = player, channel = CHANNEL })
            else
                write_trip(mind, "offered", request.body, request.id)
                render(player, "leave", "refused", false)
            end
            sim.entity.despawn({ entity = observer })
        elseif observer.mind == mind then
            retire(mind, observer)
        else
            discard_if_empty(observer)
            mind.vars[living_observe.STATE] = nil
        end
    end)
end
function living_observe.on_spawned(ev: EntitySpawnDonePayload, is_staff: StaffCheck, render: Render): ()
    prepare_round()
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
    local valid = ev.outcome == "completed"
        and source ~= nil
        and mind ~= nil
        and player ~= nil
        and pending(mind, request)
        and rides(mind, source)
        and not is_staff(player)
        and source_read ~= nil
        and source_read.animate
        and source_read.controllable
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
    sim.spawn_task(observer, function()
        sim.sleep(1 / sim.tick_hz())
        local current_player = mind.player
        local current_read = sim.body.read(observer)
        local current_source_read = sim.body.read(source)
        local ready = current_player ~= nil
            and pending(mind, request)
            and source.mind == mind
            and current_player.mind == mind
            and current_player.body == source
            and not is_staff(current_player)
            and current_source_read ~= nil
            and current_source_read.animate
            and current_source_read.controllable
            and direct_tile(source) == request.at
            and observer.mind == nil
            and current_read ~= nil
            and current_read.plan == living_observe.PLAN
            and current_read.animate
            and not current_read.controllable
            and direct_tile(observer) == request.at
        if not ready then
            refuse(request, source, mind, observer, is_staff, render)
            return
        end
        if not sim.control.seat({ mind = mind, entity = observer }) then
            refuse(request, source, mind, observer, is_staff, render)
            return
        end
        sim.spawn_task(observer, function()
            sim.sleep(1 / sim.tick_hz())
            if is_seated(request, source, mind, observer, is_staff) then
                write_trip(mind, "active", source:ref(), request.id)
                track(observer)
                local player = mind.player
                if player ~= nil then
                    render(player, "return", nil, false)
                end
            elseif observer.mind == mind then
                track(observer)
                recover_bad_seat(request, source, mind, observer, is_staff, render)
            else
                refuse(request, source, mind, observer, is_staff, render)
            end
        end)
    end)
end
living_observe.prepare_round = prepare_round
living_observe.read_trip = read_trip
living_observe.write_trip = write_trip
living_observe.live = live
living_observe.rides = rides
living_observe.direct_tile = direct_tile
living_observe.offer_live = offer_live
living_observe.retire_if_prior_lost = retire_if_prior_lost
living_observe.return_to_prior = return_to_prior

return living_observe
