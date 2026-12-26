local blood_identity = require("@lib/blood_identity")
local vessel = require("@lib/vessel")

export type Mode = "inject" | "draw"
export type FlowConnection = {
    drip: Handle,
    patient: Handle,
    vessel: Handle,
    generation: number,
    current: () -> boolean,
    disconnect: () -> (),
    mode: () -> Mode,
    rate: () -> number,
    set_rate: (number) -> (),
}

type FlowContext = { full_notified: boolean }
type DrawNote = { connection: FlowConnection, context: FlowContext }

local flow = {}

-- Tg runs machines every two seconds and caps IV flow at 5 u/s.
-- One tg unit is 0.025 mol (code/controllers/subsystem/machines.dm:7,149;
-- code/game/machinery/iv_drip.dm:5-8; docs/CHEMISTRY.md §4).
local MOL_PER_UNIT = 0.025
local MAX_RATE_UNITS_PER_SECOND = 5
local STROKE_SECONDS = 2.0

-- Match the vessel gesture's 1 mL full cutoff (content/lib/vessel.luau:58-60).
local FULL_HEADSPACE_L = 0.001

-- Blood occupies 0.4 L/mol at 400 g/mol and 1 g/mL
-- (content/substances/blood.luau:6-11,31-34).
local BLOOD_MOLES_PER_LITER = 2.5

-- Tg's SAFE fraction is 476/560, and its drip beeps with prob(5) below it
-- (code/__DEFINES/mobs.dm:16-25; code/game/machinery/iv_drip.dm:262-265).
local SAFE_BLOOD_FRACTION = 476 / 560
local BEEP_CHANCE = 5 / 100
local FULL_MESSAGE = "lunatic/tfs:iv_drip.full"
local BEEPS_MESSAGE = "lunatic/tfs:iv_drip.beeps"

-- Tg uses sound/machines/beep/twobeep_high.ogg
-- (code/game/machinery/iv_drip.dm:265).
local BEEPS_SOUND = "twobeep_high"
-- Match the pack's nearby broadcast pattern as a local range judgment;
-- it does not claim tg hearing fidelity (content/lib/controller.luau:186-190).
local ROOM_MESSAGE_RADIUS = 5
local INJECT_PHASES: { "solid" | "liquid" | "gas" | "suspended" } = { "liquid", "solid" }
local DRAW_PHASES: { "solid" | "liquid" | "gas" | "suspended" } = { "liquid" }
-- Draw strokes carry an integer token so `matter.transfer.done` matches
-- its exact bag/context without a FIFO queue.
local next_draw_id = 0
local pending_draws: { [number]: DrawNote } = {}

local function placed(entity: Handle): boolean
    return entity.tile ~= nil
end

local function disconnect_if_current(connection: FlowConnection): ()
    if connection.current() then
        connection.disconnect()
    end
end

local function notify_patient(connection: FlowConnection, key: string): ()
    if not connection.current() then
        return
    end
    local mind = connection.patient.mind
    if mind ~= nil then
        sim.message.notify({ audience = mind, message = sim.msg(key, {}) })
    end
end

local function notify_room(connection: FlowConnection, key: string): ()
    local at = connection.drip.tile
    if not connection.current() or at == nil then
        return
    end
    sim.message.broadcast({
        at = at,
        radius = ROOM_MESSAGE_RADIUS,
        message = sim.msg(key, {}),
    })
end

-- Handle.tile returns nil when an entity has no placed Position.
local function live_body(connection: FlowConnection): BodyRead?
    if not connection.current() then
        return nil
    end
    if not connection.drip.alive or not connection.patient.alive or not connection.vessel.alive then
        disconnect_if_current(connection)
        return nil
    end
    if not placed(connection.drip) or not placed(connection.patient) then
        disconnect_if_current(connection)
        return nil
    end
    local body = sim.body.read(connection.patient)
    if body == nil then
        disconnect_if_current(connection)
        return nil
    end
    local docked = connection.drip:docked()
    if docked == nil or docked ~= connection.vessel then
        disconnect_if_current(connection)
        return nil
    end
    return body
end

local function patient_in_room_broadcast(connection: FlowConnection): boolean
    local drip_tile = connection.drip.tile
    local patient_tile = connection.patient.tile
    if drip_tile == nil or patient_tile == nil then
        return false
    end
    if drip_tile.instance ~= patient_tile.instance or drip_tile.z ~= patient_tile.z then
        return false
    end
    local dx = drip_tile.x - patient_tile.x
    if dx < 0 then
        dx = -dx
    end
    local dy = drip_tile.y - patient_tile.y
    if dy < 0 then
        dy = -dy
    end
    return dx <= ROOM_MESSAGE_RADIUS and dy <= ROOM_MESSAGE_RADIUS
end

local function warn_full(connection: FlowConnection, context: FlowContext): ()
    if not connection.current() then
        return
    end
    if connection.rate() ~= 0 then
        connection.set_rate(0)
    end
    if not context.full_notified then
        context.full_notified = true
        notify_room(connection, FULL_MESSAGE)
        if not patient_in_room_broadcast(connection) then
            notify_patient(connection, FULL_MESSAGE)
        end
    end
end

local function beep(connection: FlowConnection): ()
    if not connection.current() then
        return
    end
    notify_room(connection, BEEPS_MESSAGE)
    if not patient_in_room_broadcast(connection) then
        notify_patient(connection, BEEPS_MESSAGE)
    end
    local at = connection.drip.tile
    if at ~= nil then
        sim.sound.play({ sound = BEEPS_SOUND, at = at })
    end
end

local function stroke(
    connection: FlowConnection,
    context: FlowContext,
    body: BodyRead,
    mode: Mode,
    rate: number,
    headspace_l: number
): boolean
    local amount = rate * STROKE_SECONDS * MOL_PER_UNIT
    local donor: number? = nil
    local receiver: number? = nil
    local phases: { "solid" | "liquid" | "gas" | "suspended" }
    local from: Handle
    local to: Handle

    if mode == "inject" then
        phases = INJECT_PHASES
        local available = vessel.moles(connection.vessel)
        if available == nil then
            disconnect_if_current(connection)
            return false
        end
        if available <= 0 then
            return true
        end
        donor = blood_identity.type_of(connection.vessel)
        receiver = blood_identity.type_of(connection.patient)
        from = connection.vessel
        to = connection.patient
    else
        phases = DRAW_PHASES
        local blood, normal = body.fluid, body.fluid_normal
        if
            type(blood) ~= "number"
            or type(normal) ~= "number"
            or blood ~= blood
            or normal ~= normal
            or normal <= 0
        then
            return true
        end

        if blood < normal * SAFE_BLOOD_FRACTION then
            if sim.random_for("iv_drip.beeps", connection.drip) < BEEP_CHANCE then
                beep(connection)
            end
        end

        local max_draw = headspace_l * BLOOD_MOLES_PER_LITER
        if max_draw < amount then
            amount = max_draw
        end
        from = connection.patient
        to = connection.vessel
    end

    if amount <= 0 then
        return true
    end

    if mode == "draw" then
        next_draw_id += 1
        local draw_id = next_draw_id
        if
            sim.matter.transfer({
                from = from,
                to = to,
                amount = amount,
                phases = phases,
                token = draw_id,
            }) ~= nil
        then
            disconnect_if_current(connection)
            return false
        end
        pending_draws[draw_id] = { connection = connection, context = context }
        return true
    end

    if
        sim.matter.transfer({
            from = from,
            to = to,
            amount = amount,
            phases = phases,
            token = blood_identity.transfusion_token(donor, receiver),
        }) ~= nil
    then
        disconnect_if_current(connection)
        return false
    end
    return true
end

local function run(connection: FlowConnection, context: FlowContext): ()
    while true do
        sim.sleep(STROKE_SECONDS)
        local body = live_body(connection)
        if body == nil then
            return
        end

        local mode = connection.mode()
        local headspace = vessel.headspace_l(connection.vessel)
        if headspace == nil then
            disconnect_if_current(connection)
            return
        end
        if headspace > FULL_HEADSPACE_L then
            context.full_notified = false
        elseif mode == "draw" then
            warn_full(connection, context)
            continue
        end

        local rate = connection.rate()
        if rate ~= rate or rate <= 0 then
            continue
        end
        if rate > MAX_RATE_UNITS_PER_SECOND then
            rate = MAX_RATE_UNITS_PER_SECOND
        end
        if not stroke(connection, context, body, mode, rate, headspace) then
            return
        end
    end
end

function flow.start(connection: FlowConnection): Task
    local context: FlowContext = { full_notified = false }
    return sim.spawn_task(connection.vessel, function()
        local ok = pcall(run, connection, context)
        if not ok and connection.current() then
            connection.disconnect()
        end
    end)
end

function flow.on_transfer_done(ev: MatterTransferDonePayload): ()
    local token = ev.token
    if type(token) == "number" then
        local note = pending_draws[token]
        pending_draws[token] = nil
        if note == nil or ev.result ~= "done" then
            return
        end
        local connection = note.connection
        if live_body(connection) == nil or connection.mode() ~= "draw" then
            return
        end
        local headspace = vessel.headspace_l(connection.vessel)
        if headspace == nil then
            disconnect_if_current(connection)
            return
        end
        if headspace > FULL_HEADSPACE_L or not connection.current() then
            return
        end
        warn_full(connection, note.context)
        return
    end
    if ev.result ~= "done" then
        return
    end
    blood_identity.settle_transfusion(ev.to, ev.moved, token)
end

function flow.reset(): ()
    next_draw_id = 0
    pending_draws = {}
end

return flow
