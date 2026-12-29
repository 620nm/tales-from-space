-- Research Server Rack controller: manages 10 independent bay seats,
-- physical-access checks, elastic power demand syncing, thermal dissipation
-- into room air vs E/W pipe ports (never vacuum), batched point deposits into
-- the linked research core with per-blade fractional carry and AI share split,
-- dynamic bay overlays, and UI.
local core = require("@lib/research/core")
local media_drive = require("@lib/media_drive")
local palette = require("@lib/colors/palette")
local server_rack_look = require("@lib/research/server_rack_look")
local server_state = require("@lib/research/server_state")
local station_ai_hosts = require("@lib/station_ai/hosts")
local tree = require("@lib/research/tree")
local tuning = require("@lib/research/tuning")

local server_rack = {}

export type AiPresenceFn = (rack: Handle, target_core: Handle?) -> boolean
export type AiDepositFn = (
    rack: Handle,
    target_core: Handle,
    currency_id: string,
    amount: number
) -> ()
export type UplinkOrderCheck = (Handle, LinkServiceDeliveryPayload) -> Handle?
export type RackReply = tuning.RackReply
export type BaySummary = {
    read bay: number,
    read occupied: boolean,
    read dept: string?,
    read ai_share: number?,
    read last_changer: string?,
}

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
    read efficiency_pct: number?,
    read ai_share: number?,
    read last_changer: string?,
    read fraction: number?,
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
    read linked_core_mac: string?,
    read departments: { DeptEntry },
    read bays: { BayView },
}

local BAY_COUNT = 10
local PASS_SECONDS = 1.0
local DEPOSIT_PASS_INTERVAL = 2
local WATCH_FIELD = "lunatic/tfs:rack_watching"
local SINK_FIELD = "lunatic/tfs:rack_heat_sink"
local CONSOLE_CHANGER_KEY = "lunatic/tfs:research.rack.changer_console"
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
    share = 12,
}
table.freeze(PANEL_ACTIONS)

local MESSAGE_KEYS: { string } = table.freeze({
    "lunatic/tfs:research.rack.full",
    "lunatic/tfs:research.rack.access_refused",
    tuning.AI_TAMPER_REFUSED_KEY,
})

local DEFAULT_RACK_NAME = "research server rack"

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

local ai_presence_fn: AiPresenceFn? = nil
local ai_deposit_fn: AiDepositFn? = nil
local uplink_order_check: UplinkOrderCheck? = nil
local live_racks: { Handle } = {}

server_rack.PROTOTYPE = tuning.RACK_PROTOTYPE
server_rack.SERVICE = tuning.RACK_SERVICE
server_rack.REPLY_KIND = tuning.RACK_REPLY_KIND
server_rack.BAY_COUNT = BAY_COUNT
server_rack.PASS_SECONDS = PASS_SECONDS
server_rack.DEPOSIT_PASS_INTERVAL = DEPOSIT_PASS_INTERVAL
server_rack.ROUND_SECONDS = server_state.ROUND_SECONDS
server_rack.WATCH_FIELD = WATCH_FIELD
server_rack.SINK_FIELD = SINK_FIELD
server_rack.PANEL_KEYS = PANEL_KEYS
server_rack.PANEL_ACTIONS = PANEL_ACTIONS

function server_rack.message_keys(): { string }
    return MESSAGE_KEYS
end

-- Register an AI network-presence predicate; defaults to false so 100% of
-- points route to the station until an AI presence provider is installed.
function server_rack.set_ai_presence_fn(fn: AiPresenceFn?): ()
    ai_presence_fn = fn
end

-- Register a receiver for batched per-currency AI-share point deposits.
function server_rack.set_ai_deposit_fn(fn: AiDepositFn?): ()
    ai_deposit_fn = fn
end

-- Register the single-use AI uplink order verifier for `research.rack` deliveries.
function server_rack.on_uplink_order(check: UplinkOrderCheck?): ()
    uplink_order_check = check
end

local function bay_seat(bay: number): string
    return "bay_" .. tostring(bay)
end

local function actor_changer_label(actor: Handle): string
    if actor.alive then
        local mind = actor.mind
        if mind ~= nil and mind.name ~= "" then
            return server_state.sanitize_changer(mind.name)
        end
        if actor.name ~= nil and actor.name ~= "" then
            return server_state.sanitize_changer(actor.name)
        end
    end
    return CONSOLE_CHANGER_KEY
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
    overrides: { [number]: server_state.ServerReading }?,
    core_resolved: boolean?,
    resolved_core_mac: string?
): (RackView, { server_rack_look.BayAppearance }, number)
    local _draw_w, delivered_w, sat, rack_powered = read_power(rack)
    local linked_core_mac = resolved_core_mac
    if not core_resolved then
        local _target_core, mac = core.find_on_network(rack)
        linked_core_mac = mac
    end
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
            local eff = server_state.round1(eval.effective_pct)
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
                effective_pct = eff,
                efficiency_pct = eff,
                ai_share = reading.ai_share,
                last_changer = reading.last_changer,
                fraction = server_state.round2(reading.fraction + reading.ai_fraction),
                on = reading.on,
                tripped = reading.tripped,
                temp_c = server_state.round1(server_state.temp_c(reading.temp_k)),
                requested_w = server_state.round1(eval.requested_w),
                delivered_w = server_state.round1(eval.delivered_w),
                led_hex = if eval.led ~= nil then eval.led.hex else nil,
                led_blink = if eval.led ~= nil then eval.led.blink else false,
                heat_throttled = eval.heat_throttled,
                power_throttled = eval.power_throttled,
            }
        end
    end
    local view: RackView = {
        kind = "server_rack",
        demand_w = server_state.round1(total_req_w),
        delivered_w = server_state.round1(delivered_w),
        satisfaction = sat,
        powered = rack_powered,
        heat_sink = heat_sink,
        linked_core_mac = linked_core_mac,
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
    overrides: { [number]: server_state.ServerReading }?,
    core_resolved: boolean?,
    resolved_core_mac: string?
): ()
    if not rack.alive then
        return
    end
    local heat_sink = if sink_override ~= nil then sink_override else read_last_sink(rack)
    local view, looks, total_req_w = build_view_and_looks(
        rack,
        heat_sink,
        overrides,
        core_resolved,
        resolved_core_mac
    )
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

-- Update a socketed blade's AI point share (0..100%) and record `last_changer`.
function server_rack.set_ai_share(
    rack: Handle,
    bay: number,
    pct: number,
    changer_label: string?
): boolean
    if not rack.alive or rack.prototype ~= "research_server_rack" then
        return false
    end
    if bay % 1 ~= 0 or bay < 1 or bay > BAY_COUNT then
        return false
    end
    if pct ~= pct or pct == math.huge or pct == -math.huge then
        return false
    end
    local item = sim.seat.contents(rack, bay_seat(bay))[1]
    if item == nil or not item.alive then
        return false
    end
    local reading = server_state.read_server(item)
    local clamped = server_state.clamp_ai_share(pct)
    local changer = server_state.sanitize_changer(changer_label)
    sim.field.set({ entity = item, key = server_state.FIELD_AI_SHARE, value = clamped })
    sim.field.set({ entity = item, key = server_state.FIELD_LAST_CHANGER, value = changer })
    local overrides: { [number]: server_state.ServerReading } = {
        [bay] = server_state.patch_reading(reading, {
            ai_share = clamped,
            last_changer = changer,
        }),
    }
    sync_rack(rack, true, nil, overrides)
    return true
end

local function step_rack_thermal(rack: Handle, dt: number, deposit_round: boolean): ()
    if not rack.alive then
        return
    end
    local _draw_w, _delivered_w, sat, rack_powered = read_power(rack)
    local site = rack.site
    local room_owner: (MatterOwner | Handle)? = if site ~= nil then site.matter else nil
    local room_read = if room_owner ~= nil then sim.matter_read(room_owner) else nil
    local pipe_owner, pipe_read = find_pipe_sink(rack)
    local target_core, core_mac = core.find_on_network(rack)
    local check_ai = ai_presence_fn
    local ai_present = target_core ~= nil
        and check_ai ~= nil
        and check_ai(rack, target_core) == true

    local chosen_sink: server_state.SinkKind = "none"
    local overrides: { [number]: server_state.ServerReading } = {}
    local station_batch: { [string]: number } = {}
    local ai_batch: { [string]: number } = {}
    local now_tick = sim.tick()
    local ticks_per_sec = sim.tick_hz()

    for bay = 1, BAY_COUNT do
        local item = sim.seat.contents(rack, bay_seat(bay))[1]
        if item ~= nil and item.alive then
            local reading = server_state.read_server(item)
            local effective_dt = server_state.step_elapsed_seconds(
                reading.last_step_tick, now_tick, ticks_per_sec, dt
            )
            local next_step_tick = reading.last_step_tick
            if now_tick > reading.last_step_tick then
                next_step_tick = now_tick
                sim.field.set({ entity = item, key = server_state.FIELD_LAST_STEP_TICK, value = now_tick })
            end
            local eval = server_state.evaluate(reading, sat, rack_powered)
            local temp_k = reading.temp_k
                + (eval.delivered_w * effective_dt) / server_state.HEAT_CAPACITY_J_PER_K
            local sink = server_state.choose_sink(
                temp_k, room_owner, room_read, pipe_owner, pipe_read, effective_dt
            )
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

            local next_fraction = reading.fraction
            local next_ai_fraction = reading.ai_fraction
            if target_core ~= nil then
                local earned = 0.0
                local ai_earned = 0.0
                if not next_tripped and eval.effective_pct > 0.0 and effective_dt > 0.0 then
                    earned = server_state.points_per_second(reading.dept, eval.effective_pct) * effective_dt
                    ai_earned = server_state.base_points_per_second(eval.effective_pct) * effective_dt
                end
                local step = server_state.accumulate_points(
                    reading.fraction,
                    reading.ai_fraction,
                    earned,
                    reading.ai_share,
                    ai_present,
                    deposit_round,
                    ai_earned
                )
                next_fraction = step.station_fraction
                next_ai_fraction = step.ai_fraction
                if next_fraction ~= reading.fraction then
                    sim.field.set({
                        entity = item,
                        key = server_state.FIELD_FRACTION,
                        value = next_fraction,
                    })
                end
                if next_ai_fraction ~= reading.ai_fraction then
                    sim.field.set({
                        entity = item,
                        key = server_state.FIELD_AI_FRACTION,
                        value = next_ai_fraction,
                    })
                end
                if step.station_whole > 0 or step.ai_whole > 0 then
                    local research_dept = server_state.research_department(reading.dept)
                    if step.station_whole > 0 then
                        station_batch[research_dept] = (station_batch[research_dept] or 0)
                            + step.station_whole
                    end
                    if step.ai_whole > 0 then
                        ai_batch[research_dept] = (ai_batch[research_dept] or 0) + step.ai_whole
                    end
                end
            end

            overrides[bay] = server_state.patch_reading(reading, {
                on = next_on,
                temp_k = temp_k,
                tripped = next_tripped,
                fraction = next_fraction,
                ai_fraction = next_ai_fraction,
                last_step_tick = next_step_tick,
            })
        end
    end

    if deposit_round and target_core ~= nil then
        local deposit_ai = ai_deposit_fn
        local ai_total = 0
        for _, dept in tree.CURRENCY_ORDER do
            local currency_id = tree.CURRENCY_IDS[dept]
            local station_amt = station_batch[dept]
            if station_amt ~= nil and station_amt >= 1 then
                core.deposit_points(target_core, currency_id, station_amt)
            end
            local ai_amt = ai_batch[dept]
            if ai_amt ~= nil and ai_amt >= 1 then
                ai_total += ai_amt
            end
        end
        if ai_total >= 1 and deposit_ai ~= nil then
            deposit_ai(rack, target_core, tuning.AI_CURRENCY_ID, ai_total)
        end
    end

    if read_last_sink(rack) ~= chosen_sink then
        sim.field.set({ entity = rack, key = SINK_FIELD, value = chosen_sink })
    end
    sync_rack(rack, true, chosen_sink, overrides, true, core_mac)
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
    local now_tick = sim.tick()
    for bay = 1, BAY_COUNT do
        local item = sim.seat.contents(rack, bay_seat(bay))[1]
        if item ~= nil and item.alive then
            server_state.stamp_step_tick(item, now_tick)
        end
    end
    sim.field.set({ entity = rack, key = WATCH_FIELD, value = true })
    sim.spawn_task(rack, function()
        local pass_count = 0
        while rack.alive do
            sim.sleep(PASS_SECONDS)
            if not rack.alive then
                return
            end
            pass_count += 1
            step_rack_thermal(rack, PASS_SECONDS, pass_count % DEPOSIT_PASS_INTERVAL == 0)
        end
    end)
end

local function prune_dead_racks(): ()
    local write_idx = 1
    for read_idx = 1, #live_racks do
        local entry = live_racks[read_idx]
        if entry.alive then
            if write_idx ~= read_idx then
                live_racks[write_idx] = entry
            end
            write_idx += 1
        end
    end
    for idx = write_idx, #live_racks do
        live_racks[idx] = nil
    end
end

local function register_rack(rack: Handle): ()
    prune_dead_racks()
    if table.find(live_racks, rack) == nil then
        live_racks[#live_racks + 1] = rack
    end
end

local function sync_advertisement(rack: Handle): ()
    if not rack.alive or sim.link_state(rack) == nil then
        return
    end
    local _draw_w, _del, _sat, powered = read_power(rack)
    if powered or sim.is_powered(rack) then
        sim.link.advertise({ subject = rack, service = tuning.RACK_SERVICE, name = rack.name or DEFAULT_RACK_NAME })
    else
        sim.link.advertise({ subject = rack })
    end
end

local function find_link_sender(rack: Handle, mac: string): (Handle?, LinkState?)
    for _, node in sim.query.link_tree(rack) do
        if node.alive then
            local state = sim.link_state(node)
            if state ~= nil and state.mac == mac then
                return node, state
            end
        end
    end
    return nil, nil
end

server_rack.valid_request = tuning.valid_rack_request
server_rack.sanitize_reply = tuning.sanitize_rack_reply

local function live_bay_item(rack: Handle, bay: number): Handle?
    local item = sim.seat.contents(rack, bay_seat(bay))[1]
    return if item ~= nil and item.alive then item else nil
end

local function sync_bay(
    rack: Handle,
    bay: number,
    reading: server_state.ServerReading,
    patch: server_state.ReadingPatch
): ()
    sync_rack(rack, true, nil, { [bay] = server_state.patch_reading(reading, patch) })
end

-- Read bounded per-bay occupancy and AI share summaries for Station AI network inspection.
function server_rack.bay_summaries(rack: Handle): { BaySummary }
    local out: { BaySummary } = {}
    if not rack.alive or rack.prototype ~= tuning.RACK_PROTOTYPE then
        return out
    end
    for bay = 1, BAY_COUNT do
        local item = live_bay_item(rack, bay)
        if item == nil then
            out[#out + 1] = { bay = bay, occupied = false }
        else
            local reading = server_state.read_server(item)
            out[#out + 1] = {
                bay = bay,
                occupied = true,
                dept = reading.dept,
                ai_share = reading.ai_share,
                last_changer = reading.last_changer,
            }
        end
    end
    return out
end

-- Addressed `research.rack` delivery handler: validates same-tree live AI host and single-use order.
function server_rack.on_delivery(ev: LinkServiceDeliveryPayload): ()
    local rack = ev.self
    if ev.service ~= tuning.RACK_SERVICE or not rack.alive or rack.prototype ~= tuning.RACK_PROTOTYPE then
        return
    end
    local payload: unknown = ev.payload
    local op = if type(payload) == "table" and tuning.RACK_OPS[tostring((payload :: { [string]: unknown }).op)]
        then (payload :: { [string]: unknown }).op :: string
        else "status"
    local correlation = ev.reply
    local function reply(ok: boolean, reason: string?, bay: number?, ai_share: number?, changer: string?): ()
        if correlation ~= nil then
            sim.link.reply({
                subject = rack,
                correlation = correlation,
                payload = {
                    kind = tuning.RACK_REPLY_KIND, op = op, ok = ok,
                    reason = reason, bay = bay, ai_share = ai_share, last_changer = changer,
                },
            })
        end
    end
    local _draw_w, _del, _sat, powered = read_power(rack)
    if not powered and not sim.is_powered(rack) then
        reply(false, "unpowered")
        return
    end
    local own = sim.link_state(rack)
    if own == nil or own.suspended or own.state ~= "online" or own.parent == nil or ev.from == own.mac then
        reply(false, "unreachable")
        return
    end
    local sender, sender_state = find_link_sender(rack, ev.from)
    if sender == nil or sender_state == nil or sender_state.suspended or sender_state.state ~= "online" then
        reply(false, "unreachable")
        return
    end
    local ai_body, ai_mind = station_ai_hosts.hosted_ai(sender)
    if ai_body == nil or ai_mind == nil then
        reply(false, "unauthorized")
        return
    end
    if not tuning.valid_rack_request(payload) then
        reply(false, "bad_request")
        return
    end
    if op == "status" then
        reply(true)
        return
    end
    local check = uplink_order_check
    local authorized = if check ~= nil and ev.result == "done" and correlation ~= nil
        then check(sender, ev)
        else nil
    if authorized == nil or authorized ~= ai_body then
        reply(false, "unauthorized")
        return
    end
    local req = payload :: { op: string, bay: number, pct: number }
    local clamped = server_state.clamp_ai_share(req.pct)
    if live_bay_item(rack, req.bay) == nil then
        reply(false, "empty_bay", req.bay)
        return
    end
    local ok = server_rack.set_ai_share(rack, req.bay, clamped, sender_state.mac)
    reply(ok, if ok then nil else "bad_request", req.bay, clamped, sender_state.mac)
end

function server_rack.reset(): ()
    table.clear(live_racks)
end

function server_rack.on_despawn(ev: EntityDespawnDonePayload): ()
    if ev.result == "done" then
        prune_dead_racks()
    end
end

function server_rack.on_changed(ev: StructureChangedPayload): ()
    if ev.structure.alive and ev.structure.prototype == tuning.RACK_PROTOTYPE then
        sync_rack(ev.structure, true)
        sync_advertisement(ev.structure)
    end
end

function server_rack.on_directory_changed(): ()
    prune_dead_racks()
    for _, rack in live_racks do
        sync_advertisement(rack)
    end
end

function server_rack.on_initialize(ev: EntityInitializeDonePayload): ()
    register_rack(ev.entity)
    sync_rack(ev.entity, false)
    sync_advertisement(ev.entity)
    server_rack.ensure_watch(ev.entity)
end

function server_rack.on_transfer(ev: EntityTransferDonePayload): ()
    local from_holder = ev.from_holder
    local to_holder = ev.holder
    if from_holder ~= nil and from_holder.alive and from_holder.prototype == "research_server_rack" then
        sync_rack(from_holder, true)
    end
    if to_holder ~= nil and to_holder.alive and to_holder.prototype == "research_server_rack" then
        if ev.result == "done" then
            local now_tick = sim.tick()
            if ev.entity.alive and ev.entity.prototype == "research_server" then
                server_state.stamp_step_tick(ev.entity, now_tick)
            end
            if ev.displaced ~= nil and ev.displaced.alive and ev.displaced.prototype == "research_server" then
                server_state.stamp_step_tick(ev.displaced, now_tick)
            end
        end
        sync_rack(to_holder, true)
        sync_advertisement(to_holder)
    end
end

function server_rack.on_flow_source(ev: FlowSourceDonePayload): ()
    if ev.subject.alive and ev.subject.prototype == "research_server_rack" then
        sync_rack(ev.subject, true)
        sync_advertisement(ev.subject)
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
    if PANEL_ACTIONS[action] == nil then
        return { replaced = false }
    end
    if not server_rack.can_physically_access(actor, rack) then
        refuse_access(actor)
        return true
    end

    if action == "move" then
        local from_raw, to_raw = server_state.split_pair(ev.value)
        local from_bay = server_state.parse_bay(from_raw, BAY_COUNT)
        local to_bay = server_state.parse_bay(to_raw, BAY_COUNT)
        if from_bay == nil or to_bay == nil or from_bay == to_bay then
            return true
        end
        local src_item = live_bay_item(rack, from_bay)
        if src_item == nil then
            return true
        end
        local src_seat, dst_seat = bay_seat(from_bay), bay_seat(to_bay)
        local dst_item = live_bay_item(rack, to_bay)
        sim.entity.transfer({
            entity = src_item,
            to = { holder = rack, seat = dst_seat },
            displace_to = if dst_item ~= nil then { holder = rack, seat = src_seat } else nil,
            reason = "reorder",
        })
        return true
    elseif action == "eject" then
        local bay = server_state.parse_bay(ev.value, BAY_COUNT)
        if bay ~= nil then
            media_drive.eject(rack, bay_seat(bay), actor, nil, nil, "eject")
        end
        return true
    elseif action == "insert" then
        local bay = server_state.parse_bay(ev.value, BAY_COUNT)
        local held = held_research_server(actor)
        if bay ~= nil and held ~= nil and sim.seat.contents(rack, bay_seat(bay))[1] == nil then
            sim.entity.transfer({ entity = held, to = { holder = rack, seat = bay_seat(bay) }, reason = "socket" })
        end
        return true
    elseif action == "toggle" then
        local bay = server_state.parse_bay(ev.value, BAY_COUNT)
        local item = if bay ~= nil then live_bay_item(rack, bay) else nil
        if bay == nil or item == nil then
            return true
        end
        local reading = server_state.read_server(item)
        if not reading.tripped then
            sim.field.set({ entity = item, key = server_state.FIELD_ON, value = not reading.on })
            sync_bay(rack, bay, reading, { on = not reading.on })
        end
        return true
    elseif action == "reset" then
        local bay = server_state.parse_bay(ev.value, BAY_COUNT)
        local item = if bay ~= nil then live_bay_item(rack, bay) else nil
        if bay ~= nil and item ~= nil then
            local reading = server_state.read_server(item)
            sim.field.set({ entity = item, key = server_state.FIELD_TRIPPED, value = false })
            sim.field.set({ entity = item, key = server_state.FIELD_ON, value = true })
            sync_bay(rack, bay, reading, { on = true, tripped = false })
        end
        return true
    elseif action == "dept" then
        local bay_raw, dept_id = server_state.split_pair(ev.value)
        local bay = server_state.parse_bay(bay_raw, BAY_COUNT)
        local item = if bay ~= nil then live_bay_item(rack, bay) else nil
        if bay ~= nil and item ~= nil and dept_id ~= nil and palette.is_department(dept_id) then
            local reading = server_state.read_server(item)
            sim.field.set({ entity = item, key = server_state.FIELD_DEPT, value = dept_id })
            local next_frac: number? = nil
            if server_state.research_department(reading.dept) ~= server_state.research_department(dept_id) then
                next_frac = 0.0
                if reading.fraction ~= 0.0 then
                    sim.field.set({ entity = item, key = server_state.FIELD_FRACTION, value = 0.0 })
                end
            end
            sync_bay(rack, bay, reading, { dept = dept_id, fraction = next_frac })
        end
        return true
    elseif action == "clock" then
        local bay_raw, clock_raw = server_state.split_pair(ev.value)
        local bay = server_state.parse_bay(bay_raw, BAY_COUNT)
        local parsed = if clock_raw ~= nil then tonumber(clock_raw) else nil
        local item = if bay ~= nil then live_bay_item(rack, bay) else nil
        if bay ~= nil and item ~= nil and parsed ~= nil and parsed == parsed then
            local reading = server_state.read_server(item)
            local clamped = server_state.clamp_clock(parsed)
            sim.field.set({ entity = item, key = server_state.FIELD_CLOCK, value = clamped })
            sync_bay(rack, bay, reading, { clock = clamped })
        end
        return true
    elseif action == "share" then
        local bay_raw, share_raw = server_state.split_pair(ev.value)
        local bay = server_state.parse_bay(bay_raw, BAY_COUNT)
        local parsed = if share_raw ~= nil then tonumber(share_raw) else nil
        if bay ~= nil and parsed ~= nil and parsed == parsed and parsed ~= math.huge and parsed ~= -math.huge then
            server_rack.set_ai_share(rack, bay, parsed, actor_changer_label(actor))
        end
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
