-- Research Server Rack controller: manages 10 independent bay seats,
-- physical-access checks, elastic power demand syncing, thermal dissipation
-- into room air vs E/W pipe ports (never vacuum), dynamic bay overlays, and UI.
local media_drive = require("@lib/media_drive")
local palette = require("@lib/colors/palette")
local server_rack_look = require("@lib/research/server_rack_look")
local server_state = require("@lib/research/server_state")

local server_rack = {}

type ReadNumber = { value: number }
type DeptEntry = {
    read id: string,
    read hex: string,
    read label_key: string,
}
type BayView = {
    read bay: number,
    read occupied: boolean,
    read name: string?,
    read dept: string?,
    read dept_hex: string?,
    read clock: number?,
    read effective_pct: number?,
    read on: boolean?,
    read tripped: boolean?,
    read temp_c: number?,
    read requested_w: number?,
    read delivered_w: number?,
    read led_hex: string?,
    read led_blink: boolean?,
    read heat_throttled: boolean?,
    read power_throttled: boolean?,
}
type RackView = {
    read kind: string,
    read demand_w: number,
    read delivered_w: number,
    read satisfaction: number,
    read powered: boolean,
    read heat_sink: server_state.SinkKind,
    read departments: { DeptEntry },
    read bays: { BayView },
}

local BAY_COUNT = 10
local PASS_SECONDS = 1.0
local WATCH_FIELD = "lunatic/tfs:rack_watching"
local SINK_FIELD = "lunatic/tfs:rack_heat_sink"
local HAND_SEATS = { "left_grasper", "right_grasper" }
local PANEL_KEYS = { "draw_w", "delivered_w", "power_satisfaction" }
local PANEL_ACTIONS: { [string]: number } = {
    move = 8,
    eject = 4,
    insert = 4,
    toggle = 4,
    reset = 4,
    dept = 24,
    clock = 12,
}
table.freeze(PANEL_ACTIONS)

local MESSAGE_KEYS: { string } = table.freeze({
    "lunatic/tfs:research.rack.full",
    "lunatic/tfs:research.rack.access_refused",
})

local DEPT_LIST: { DeptEntry } = {}
for _, dept_id in palette.DEPARTMENT_ORDER do
    local entry = palette.departments[dept_id]
    if entry ~= nil then
        DEPT_LIST[#DEPT_LIST + 1] = table.freeze({
            id = entry.id,
            hex = entry.hex,
            label_key = entry.label_key,
        })
    end
end
table.freeze(DEPT_LIST)

server_rack.BAY_COUNT = BAY_COUNT
server_rack.PASS_SECONDS = PASS_SECONDS
server_rack.WATCH_FIELD = WATCH_FIELD
server_rack.SINK_FIELD = SINK_FIELD
server_rack.PANEL_KEYS = PANEL_KEYS
server_rack.PANEL_ACTIONS = PANEL_ACTIONS

function server_rack.message_keys(): { string }
    return MESSAGE_KEYS
end

local function bay_seat(bay: number): string
    return "bay_" .. tostring(bay)
end

local function round1(value: number): number
    local shifted = value * 10.0
    if shifted >= 0.0 then
        return ((shifted + 0.5) // 1) / 10.0
    end
    return -((-shifted + 0.5) // 1) / 10.0
end

local function parse_bay(raw: string?): number?
    if raw == nil then
        return nil
    end
    local num = tonumber(raw)
    if num == nil or num ~= num or num % 1 ~= 0 or num < 1 or num > BAY_COUNT then
        return nil
    end
    return num
end

local function split_pair(raw: string?): (string?, string?)
    if raw == nil then
        return nil, nil
    end
    local sep = string.find(raw, ":", 1, true)
    if sep == nil then
        return nil, nil
    end
    return string.sub(raw, 1, sep - 1), string.sub(raw, sep + 1)
end

local function read_power(rack: Handle): (number, number, number, boolean)
    local props = sim.property.read(rack, PANEL_KEYS)
    if props == nil then
        return 0.0, 0.0, 0.0, false
    end
    local draw_row = props.draw_w :: ReadNumber?
    local delivered_row = props.delivered_w :: ReadNumber?
    local sat_row = props.power_satisfaction :: ReadNumber?
    local draw_w = if draw_row ~= nil then draw_row.value else 0.0
    local delivered_w = if delivered_row ~= nil then delivered_row.value else 0.0
    local sat = if sat_row ~= nil then sat_row.value else 0.0
    if sat < 0.0 then
        sat = 0.0
    elseif sat > 1.0 then
        sat = 1.0
    end
    return draw_w, delivered_w, sat, sat > 0.0
end

local function find_pipe_sink(rack: Handle): ((MatterOwner | Handle)?, MatterRead?)
    local back = rack:matter_port("back")
    local front = rack:matter_port("front")
    local back_read = if back ~= nil then sim.matter_read(back) else nil
    local front_read = if front ~= nil then sim.matter_read(front) else nil
    local back_valid = back ~= nil and server_state.has_matter(back_read)
    local front_valid = front ~= nil and server_state.has_matter(front_read)
    if back_valid and front_valid and back_read ~= nil and front_read ~= nil then
        if front_read.temp_k < back_read.temp_k then
            return front, front_read
        end
        return back, back_read
    elseif back_valid then
        return back, back_read
    elseif front_valid then
        return front, front_read
    end
    return nil, nil
end

local function first_empty_bay(rack: Handle): number?
    for bay = 1, BAY_COUNT do
        if sim.seat.contents(rack, bay_seat(bay))[1] == nil then
            return bay
        end
    end
    return nil
end

local function held_research_server(actor: Handle): Handle?
    for _, seat in HAND_SEATS do
        local item = sim.seat.contents(actor, seat)[1]
        if item ~= nil and item.alive and item.prototype == "research_server" then
            return item
        end
    end
    return nil
end

function server_rack.can_physically_access(actor: Handle, rack: Handle): boolean
    if not actor.alive or not rack.alive then
        return false
    end
    if not sim.entity.in_reach(actor, rack, actor) then
        return false
    end
    local body = sim.body.read(actor)
    if body == nil or body.plan == "observer" or body.plan == "room_observer" then
        return false
    end
    return body.animate and body.controllable and body.grasping
end

local function refuse_access(actor: Handle): ()
    sim.message.send({
        recipient = actor,
        message = sim.msg("lunatic/tfs:research.rack.access_refused", {}),
    })
end

local function build_view_and_looks(
    rack: Handle,
    heat_sink: server_state.SinkKind,
    overrides: { [number]: server_state.ServerReading }?
): (RackView, { server_rack_look.BayAppearance }, number)
    local _draw_w, delivered_w, sat, rack_powered = read_power(rack)
    local bays: { BayView } = {}
    local looks: { server_rack_look.BayAppearance } = {}
    local total_req_w = 0.0
    for bay = 1, BAY_COUNT do
        local item = sim.seat.contents(rack, bay_seat(bay))[1]
        if item == nil or not item.alive then
            bays[#bays + 1] = {
                bay = bay,
                occupied = false,
            }
        else
            local overridden = if overrides ~= nil then overrides[bay] else nil
            local reading = if overridden ~= nil then overridden else server_state.read_server(item)
            local eval = server_state.evaluate(reading, sat, rack_powered)
            total_req_w += eval.requested_w
            looks[#looks + 1] = {
                bay = bay,
                dept = reading.dept,
                led = eval.led,
            }
            bays[#bays + 1] = {
                bay = bay,
                occupied = true,
                name = item.name or item.prototype or "Research Server",
                dept = reading.dept,
                dept_hex = palette.department_hex(reading.dept),
                clock = reading.clock,
                effective_pct = round1(eval.effective_pct),
                on = reading.on,
                tripped = reading.tripped,
                temp_c = round1(server_state.temp_c(reading.temp_k)),
                requested_w = round1(eval.requested_w),
                delivered_w = round1(eval.delivered_w),
                led_hex = if eval.led ~= nil then eval.led.hex else nil,
                led_blink = if eval.led ~= nil then eval.led.blink else false,
                heat_throttled = eval.heat_throttled,
                power_throttled = eval.power_throttled,
            }
        end
    end
    local view: RackView = {
        kind = "server_rack",
        demand_w = round1(total_req_w),
        delivered_w = round1(delivered_w),
        satisfaction = sat,
        powered = rack_powered,
        heat_sink = heat_sink,
        departments = DEPT_LIST,
        bays = bays,
    }
    return view, looks, total_req_w
end

local function read_last_sink(rack: Handle): server_state.SinkKind
    local raw = sim.field.get(rack, SINK_FIELD)
    if raw == "room" or raw == "pipe" then
        return raw
    end
    return "none"
end

local function sync_rack(
    rack: Handle,
    push_ui: boolean,
    sink_override: server_state.SinkKind?,
    overrides: { [number]: server_state.ServerReading }?
): ()
    if not rack.alive then
        return
    end
    local heat_sink = if sink_override ~= nil then sink_override else read_last_sink(rack)
    local view, looks, total_req_w = build_view_and_looks(rack, heat_sink, overrides)
    local draw_w, _del, _sat, _pow = read_power(rack)
    if draw_w - total_req_w > 0.05 or total_req_w - draw_w > 0.05 then
        sim.property.set({ subject = rack, values = { draw_w = total_req_w } })
    end
    server_rack_look.wear(rack, looks)
    if push_ui then
        ui.update_all({
            owner = rack,
            view = view,
            actions = PANEL_ACTIONS,
        })
    end
end

local function step_rack_thermal(rack: Handle, dt: number): ()
    if not rack.alive then
        return
    end
    local _draw_w, _delivered_w, sat, rack_powered = read_power(rack)
    local site = rack.site
    local room_owner: (MatterOwner | Handle)? = if site ~= nil then site.matter else nil
    local room_read = if room_owner ~= nil then sim.matter_read(room_owner) else nil
    local pipe_owner, pipe_read = find_pipe_sink(rack)

    local chosen_sink: server_state.SinkKind = "none"
    local overrides: { [number]: server_state.ServerReading } = {}
    for bay = 1, BAY_COUNT do
        local item = sim.seat.contents(rack, bay_seat(bay))[1]
        if item ~= nil and item.alive then
            local reading = server_state.read_server(item)
            local eval = server_state.evaluate(reading, sat, rack_powered)
            local temp_k = reading.temp_k + (eval.delivered_w * dt) / server_state.HEAT_CAPACITY_J_PER_K
            local sink = server_state.choose_sink(temp_k, room_owner, room_read, pipe_owner, pipe_read, dt)
            if sink.kind ~= "none" and sink.owner ~= nil and sink.joules > 0.0 then
                local refused = sim.matter.add_energy({ owner = sink.owner, joules = sink.joules })
                if refused == nil then
                    temp_k -= sink.joules / server_state.HEAT_CAPACITY_J_PER_K
                    chosen_sink = sink.kind
                    -- Re-read the heated sink so subsequent bays see updated gas temperature.
                    if sink.kind == "room" and room_owner ~= nil then
                        room_read = sim.matter_read(room_owner)
                    elseif sink.kind == "pipe" and pipe_owner ~= nil then
                        pipe_read = sim.matter_read(pipe_owner)
                    end
                end
            end
            if temp_k ~= reading.temp_k then
                sim.field.set({ entity = item, key = server_state.FIELD_TEMP_K, value = temp_k })
            end
            local next_tripped = reading.tripped
            local next_on = reading.on
            if not reading.tripped and server_state.temp_c(temp_k) >= server_state.TRIP_C then
                next_tripped = true
                next_on = false
                sim.field.set({ entity = item, key = server_state.FIELD_TRIPPED, value = true })
                sim.field.set({ entity = item, key = server_state.FIELD_ON, value = false })
            end
            overrides[bay] = {
                dept = reading.dept,
                clock = reading.clock,
                on = next_on,
                temp_k = temp_k,
                tripped = next_tripped,
            }
        end
    end
    if read_last_sink(rack) ~= chosen_sink then
        sim.field.set({ entity = rack, key = SINK_FIELD, value = chosen_sink })
    end
    sync_rack(rack, true, chosen_sink, overrides)
end

local function open_panel(rack: Handle, actor: Handle): ()
    local view, _looks, _req = build_view_and_looks(rack, read_last_sink(rack))
    ui.open({
        viewer = actor,
        owner = rack,
        view = view,
        actions = PANEL_ACTIONS,
        live = { keys = PANEL_KEYS },
    })
end

function server_rack.ensure_watch(rack: Handle): ()
    if not rack.alive or rack.prototype ~= "research_server_rack" then
        return
    end
    if sim.field.get(rack, WATCH_FIELD) == true then
        return
    end
    sim.field.set({ entity = rack, key = WATCH_FIELD, value = true })
    sim.spawn_task(rack, function()
        while rack.alive do
            sim.sleep(PASS_SECONDS)
            if not rack.alive then
                return
            end
            step_rack_thermal(rack, PASS_SECONDS)
        end
    end)
end

function server_rack.on_initialize(ev: EntityInitializeDonePayload): ()
    sync_rack(ev.entity, false)
    server_rack.ensure_watch(ev.entity)
end

function server_rack.on_transfer(ev: EntityTransferDonePayload): ()
    local from_holder = ev.from_holder
    local to_holder = ev.holder
    if from_holder ~= nil and from_holder.alive and from_holder.prototype == "research_server_rack" then
        sync_rack(from_holder, true)
    end
    if to_holder ~= nil and to_holder.alive and to_holder.prototype == "research_server_rack" then
        sync_rack(to_holder, true)
    end
end

function server_rack.on_flow_source(ev: FlowSourceDonePayload): ()
    if ev.subject.alive and ev.subject.prototype == "research_server_rack" then
        sync_rack(ev.subject, true)
    end
end

function server_rack.on_use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    if ev.gesture ~= "primary" then
        return { replaced = false }
    end
    local rack = ev.subject
    local held = ev.implement
    if held ~= nil and held.alive and held.prototype == "research_server" then
        if not server_rack.can_physically_access(ev.actor, rack) then
            refuse_access(ev.actor)
            return true
        end
        local slot = first_empty_bay(rack)
        if slot == nil then
            sim.message.send({
                recipient = ev.actor,
                message = sim.msg("lunatic/tfs:research.rack.full", {}),
            })
            open_panel(rack, ev.actor)
            return true
        end
        sim.entity.transfer({
            entity = held,
            to = { holder = rack, seat = bay_seat(slot) },
            reason = "socket",
        })
        return true
    end
    if held ~= nil then
        return { replaced = false }
    end
    open_panel(rack, ev.actor)
    return true
end

function server_rack.on_act(ev: InteractionActPayload): boolean | { replaced: boolean }
    local rack = ev.subject
    local actor = ev.actor
    local action = ev.action
    if
        action ~= "move"
        and action ~= "eject"
        and action ~= "insert"
        and action ~= "toggle"
        and action ~= "reset"
        and action ~= "dept"
        and action ~= "clock"
    then
        return { replaced = false }
    end
    if not server_rack.can_physically_access(actor, rack) then
        refuse_access(actor)
        return true
    end

    if action == "move" then
        local from_raw, to_raw = split_pair(ev.value)
        local from_bay = parse_bay(from_raw)
        local to_bay = parse_bay(to_raw)
        if from_bay == nil or to_bay == nil or from_bay == to_bay then
            return true
        end
        local src_seat = bay_seat(from_bay)
        local dst_seat = bay_seat(to_bay)
        local src_item = sim.seat.contents(rack, src_seat)[1]
        if src_item == nil or not src_item.alive then
            return true
        end
        local dst_item = sim.seat.contents(rack, dst_seat)[1]
        sim.entity.transfer({
            entity = src_item,
            to = { holder = rack, seat = dst_seat },
            displace_to = if dst_item ~= nil and dst_item.alive
                then { holder = rack, seat = src_seat }
                else nil,
            reason = "reorder",
        })
        return true
    elseif action == "eject" then
        local bay = parse_bay(ev.value)
        if bay == nil then
            return true
        end
        media_drive.eject(rack, bay_seat(bay), actor, nil, nil, "eject")
        return true
    elseif action == "insert" then
        local bay = parse_bay(ev.value)
        local held = held_research_server(actor)
        if bay == nil or held == nil then
            return true
        end
        if sim.seat.contents(rack, bay_seat(bay))[1] ~= nil then
            return true
        end
        sim.entity.transfer({
            entity = held,
            to = { holder = rack, seat = bay_seat(bay) },
            reason = "socket",
        })
        return true
    elseif action == "toggle" then
        local bay = parse_bay(ev.value)
        if bay == nil then
            return true
        end
        local item = sim.seat.contents(rack, bay_seat(bay))[1]
        if item == nil or not item.alive then
            return true
        end
        local reading = server_state.read_server(item)
        if reading.tripped then
            return true
        end
        sim.field.set({ entity = item, key = server_state.FIELD_ON, value = not reading.on })
        local overrides: { [number]: server_state.ServerReading } = {
            [bay] = {
                dept = reading.dept,
                clock = reading.clock,
                on = not reading.on,
                temp_k = reading.temp_k,
                tripped = reading.tripped,
            },
        }
        sync_rack(rack, true, nil, overrides)
        return true
    elseif action == "reset" then
        local bay = parse_bay(ev.value)
        if bay == nil then
            return true
        end
        local item = sim.seat.contents(rack, bay_seat(bay))[1]
        if item == nil or not item.alive then
            return true
        end
        local reading = server_state.read_server(item)
        sim.field.set({ entity = item, key = server_state.FIELD_TRIPPED, value = false })
        sim.field.set({ entity = item, key = server_state.FIELD_ON, value = true })
        local overrides: { [number]: server_state.ServerReading } = {
            [bay] = {
                dept = reading.dept,
                clock = reading.clock,
                on = true,
                temp_k = reading.temp_k,
                tripped = false,
            },
        }
        sync_rack(rack, true, nil, overrides)
        return true
    elseif action == "dept" then
        local bay_raw, dept_id = split_pair(ev.value)
        local bay = parse_bay(bay_raw)
        if bay == nil or dept_id == nil or not palette.is_department(dept_id) then
            return true
        end
        local item = sim.seat.contents(rack, bay_seat(bay))[1]
        if item == nil or not item.alive then
            return true
        end
        local reading = server_state.read_server(item)
        sim.field.set({ entity = item, key = server_state.FIELD_DEPT, value = dept_id })
        local overrides: { [number]: server_state.ServerReading } = {
            [bay] = {
                dept = dept_id,
                clock = reading.clock,
                on = reading.on,
                temp_k = reading.temp_k,
                tripped = reading.tripped,
            },
        }
        sync_rack(rack, true, nil, overrides)
        return true
    elseif action == "clock" then
        local bay_raw, clock_raw = split_pair(ev.value)
        local bay = parse_bay(bay_raw)
        local parsed = if clock_raw ~= nil then tonumber(clock_raw) else nil
        if bay == nil or parsed == nil or parsed ~= parsed then
            return true
        end
        local item = sim.seat.contents(rack, bay_seat(bay))[1]
        if item == nil or not item.alive then
            return true
        end
        local reading = server_state.read_server(item)
        local clamped = server_state.clamp_clock(parsed)
        sim.field.set({
            entity = item,
            key = server_state.FIELD_CLOCK,
            value = clamped,
        })
        local overrides: { [number]: server_state.ServerReading } = {
            [bay] = {
                dept = reading.dept,
                clock = clamped,
                on = reading.on,
                temp_k = reading.temp_k,
                tripped = reading.tripped,
            },
        }
        sync_rack(rack, true, nil, overrides)
        return true
    end
    return { replaced = false }
end

function server_rack.examine_lines(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local rack = ev.subject
    if rack == nil then
        return { lines = lines }
    end
    local occupied = 0
    for bay = 1, BAY_COUNT do
        if sim.seat.contents(rack, bay_seat(bay))[1] ~= nil then
            occupied += 1
        end
    end
    local draw_w, delivered_w, _sat, _pow = read_power(rack)
    lines[#lines + 1] = {
        key = "lunatic/tfs:research.rack.examine_bays",
        message = sim.msg("lunatic/tfs:research.rack.examine_bays", {
            occupied = tostring(occupied),
            total = tostring(BAY_COUNT),
        }),
    }
    lines[#lines + 1] = {
        key = "lunatic/tfs:research.rack.examine_power",
        message = sim.msg("lunatic/tfs:research.rack.examine_power", {
            delivered_w = tostring((delivered_w + 0.5) // 1),
            demand_w = tostring((draw_w + 0.5) // 1),
        }),
    }
    return { lines = lines }
end

return table.freeze(server_rack)
