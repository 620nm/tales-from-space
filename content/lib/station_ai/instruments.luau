-- Disclosed same-network device status, readings and actor-attributed controls.
local atmos = require("@lib/station_ai/atmos")
local telemetry = require("@lib/station_ai/telemetry")
local controller = require("@lib/controller")
local controller_endpoint = require("@lib/controller_endpoint")
local light_flags = require("@lib/light_flags")
local door_order = require("@lib/station_ai/door_order")
local pipe_controls = require("@lib/station_ai/pipe_controls")
local power = require("@lib/station_ai/power")
local services = require("@lib/station_ai/services")
local ui_label = require("@lib/ui_label")

local instruments = {}

export type UiLabel = ui_label.PackLabel
export type Condition = services.Condition
export type Operation = { id: string, label: UiLabel }
export type Reading = atmos.Reading

local UI = "lunatic/tfs:ui.station_ai."

local function label(key: string): UiLabel
    return ui_label.pack(UI .. key)
end

local function operation(id: string, key: string): Operation
    return { id = id, label = label(key) }
end

local function online(target: Handle, link: LinkState): boolean
    return target.alive and link.state == "online" and not link.suspended
end

local function link_for_mac(target: Handle, mac: string): LinkState?
    for _, endpoint in controller_endpoint.list(target) do
        if endpoint.state.mac == mac then
            return endpoint.state
        end
    end
    return nil
end

local function button_press_available(target: Handle, link: LinkState): boolean
    return online(target, link)
        and target.prototype == "airlock_button"
        and link.class == "control_button"
        and not link.hardwired
        and link.parent ~= nil
end

local function door_motor_available(door: DoorState): boolean
    return door.powered and not door.moving and door.latches.bolted ~= true
end

local function append_reference(
    out: { Reading },
    key: string,
    argument: string,
    reference: string
): ()
    out[#out + 1] = {
        keyed = {
            reference = { pack = UI .. key },
            args = { { name = argument, value = { ref = { pack = UI .. reference } } } },
        },
    }
end

local function static_reading(key: string): Reading
    return { keyed = { reference = { pack = UI .. key }, args = {} } }
end

local function door_readings(out: { Reading }, door: DoorState): ()
    append_reference(
        out,
        "reading.door.state",
        "state",
        if door.open then "value.open" else "value.closed"
    )
    append_reference(
        out,
        "reading.door.power",
        "state",
        if door.powered then "value.powered" else "value.unpowered"
    )
    append_reference(
        out,
        "reading.door.motion",
        "state",
        if door.moving then "value.moving" else "value.still"
    )
    local bolted = door.latches.bolted
    if bolted ~= nil then
        append_reference(
            out,
            "reading.door.bolted",
            "state",
            if bolted then "value.engaged" else "value.released"
        )
    end
    local emergency = door.latches.emergency
    if emergency ~= nil then
        append_reference(
            out,
            "reading.door.emergency",
            "state",
            if emergency then "value.engaged" else "value.released"
        )
    end
end

local function door_operations(door: DoorState): { Operation }
    local out: { Operation } = {}
    if door_motor_available(door) then
        if door.open then
            out[#out + 1] = operation("door.close", "operation.door.close")
        else
            out[#out + 1] = operation("door.open", "operation.door.open")
        end
    end
    if not door.moving then
        local bolted = door.latches.bolted
        if bolted ~= nil then
            out[#out + 1] = if bolted
                then operation("door.unbolt", "operation.door.unbolt")
                else operation("door.bolt", "operation.door.bolt")
        end
        local emergency = door.latches.emergency
        if emergency ~= nil then
            out[#out + 1] = if emergency
                then operation("door.emergency.off", "operation.door.emergency_off")
                else operation("door.emergency.on", "operation.door.emergency_on")
        end
    end
    return out
end

-- Returns one localized condition label and its typed device condition.
function instruments.status(
    target: Handle,
    link: LinkState
): (UiLabel, Condition, number?)
    if not online(target, link) then
        return label("device.offline"), "alert", nil
    end
    local atmos_label, atmos_alert = atmos.status(target, link)
    if atmos_label ~= nil then
        return atmos_label, if atmos_alert then "alert" else "healthy", nil
    end
    local door = sim.door.state(target)
    if door ~= nil then
        if not door.powered then
            return label("door.unpowered"), "alert", nil
        elseif door.moving then
            return label("door.moving"), "healthy", nil
        elseif door.latches.bolted == true then
            return label("door.bolted"), "healthy", nil
        elseif door.open then
            return label("door.open"), "healthy", nil
        end
        return label("door.closed"), "healthy", nil
    end
    if sim.tag.has({ entity = target, tag = light_flags.TAG }) then
        local socket = light_flags.socket_of(target)
        if socket ~= "ok" then
            local instruction = if socket == "empty" then "repair.fit_tube" else "repair.replace_tube"
            return label("light.socket." .. socket), { instruction = label(instruction) }, nil
        end
        local light = sim.light.read(target)
        if light == nil then
            return label("light.off"), "healthy", nil
        elseif light.enabled and not light.lit then
            return label("light.unpowered"), "alert", nil
        elseif light.enabled then
            return label("light.on"), "healthy", nil
        end
        return label("light.off"), "healthy", nil
    end
    local power_label, power_alert = power.status(target, link)
    if power_label ~= nil then
        return power_label, if power_alert then "alert" else "healthy", nil
    end
    local service_label, service_condition, powered_transceiver_sockets = services.status(target, link)
    if service_label ~= nil then
        return service_label, service_condition, powered_transceiver_sockets
    end
    return label("device.online"), "healthy", nil
end

-- Returns numeric atmospheric measurements and supported safe live operations.
function instruments.detail(
    target: Handle,
    link: LinkState,
    uplink: Handle,
    uplink_link: LinkState,
    powered_transceiver_sockets: number?
): ({ Reading }, { Operation })
    local readings = atmos.detail(target, link)
    local operations = atmos.operations(target, link)
    if not online(target, link) then
        return readings, operations
    end
    local power_readings, power_operations = power.detail(target, link, uplink, uplink_link)
    for _, reading in power_readings do
        table.insert(readings, reading)
    end
    for _, setting in power_operations do
        operations[#operations + 1] = setting
    end
    for _, reading in services.detail(target, link, powered_transceiver_sockets) do
        table.insert(readings, reading)
    end
    if button_press_available(target, link) then
        operations[#operations + 1] = operation("button.press", "operation.button.press")
    end
    if link.class == "atmos" then
        local metrics, settings = pipe_controls.inspect(target)
        for _, reading in metrics do
            table.insert(readings, reading)
        end
        for _, setting in settings do
            table.insert(operations, setting)
        end
    end
    local door = sim.door.state(target)
    if door ~= nil then
        door_readings(readings, door)
        for _, op in door_operations(door) do
            operations[#operations + 1] = op
        end
        return readings, operations
    end
    if sim.tag.has({ entity = target, tag = light_flags.TAG }) then
        local socket = light_flags.socket_of(target)
        local light = sim.light.read(target)
        if light ~= nil then
            append_reference(
                readings,
                "reading.light.enabled",
                "state",
                if light.enabled then "value.on" else "value.off"
            )
            append_reference(
                readings,
                "reading.light.emission",
                "state",
                if light.lit then "value.lit" else "value.dark"
            )
        end
        append_reference(readings, "reading.light.socket", "state", "light.socket." .. socket)
        if socket == "ok" and light ~= nil then
            operations[#operations + 1] = operation("light.toggle", "operation.light.toggle")
        elseif socket ~= "ok" then
            readings[#readings + 1] = static_reading("reading.light.physical_repair")
        end
    end
    return readings, operations
end

-- Dispatch only an operation present in the same fresh reading that supplies its target value.
function instruments.operate_turbine(
    uplink: Handle,
    rotor: Handle,
    op: string,
    authorize: () -> Handle?
): boolean
    if rotor.prototype ~= "steam_core" then
        return false
    end
    local status = telemetry.read(uplink, rotor)
    if status == nil then
        return false
    end
    for _, available in power.turbine_operations(status) do
        if available.id == op then
            if op == "turbine.start" then
                return telemetry.operate(uplink, rotor, "start", nil, authorize)
            elseif op == "turbine.stop" then
                return telemetry.operate(uplink, rotor, "stop", nil, authorize)
            elseif op == "turbine.increase" or op == "turbine.decrease" then
                local delta = if op == "turbine.increase" then 0.05 else -0.05
                local intake = math.clamp(status.intake + delta, 0.01, 1)
                return telemetry.operate(uplink, rotor, "set_intake", intake, authorize)
            end
        end
    end
    return false
end

-- Uses the selected reachable interface for authorization and the physical target for its action.
function instruments.operate(actor: Handle, target: Handle, selected: LinkState, op: string): boolean
    if not actor.alive or not target.alive then
        return false
    end
    if atmos.operate(actor, target, op) then
        return true
    end
    local link = link_for_mac(target, selected.mac)
    if link == nil or not online(target, link) then
        return false
    end
    if op == "power.open" or op == "power.close" then
        return power.operate(target, link, op)
    end
    if op == "button.press" then
        return button_press_available(target, link) and controller.press_button(target, actor)
    end
    if link.class == "atmos" and string.sub(op, 1, 5) == "pipe." then
        return pipe_controls.operate(target, op)
    end
    local door = sim.door.state(target)
    if door ~= nil then
        if op == "door.open" and door_motor_available(door) and not door.open then
            return door_order.motor(target, actor, "open", door_order.OPEN)
        elseif op == "door.close" and door_motor_available(door) and door.open then
            return door_order.motor(target, actor, "close", door_order.CLOSE)
        elseif op == "door.bolt" and not door.moving and door.latches.bolted == false then
            return door_order.latch(target, actor, "bolted", true, door_order.LATCH)
        elseif op == "door.unbolt" and not door.moving and door.latches.bolted == true then
            return door_order.latch(target, actor, "bolted", false, door_order.LATCH)
        elseif op == "door.emergency.on" and not door.moving and door.latches.emergency == false then
            return door_order.latch(target, actor, "emergency", true, door_order.LATCH)
        elseif op == "door.emergency.off" and not door.moving and door.latches.emergency == true then
            return door_order.latch(target, actor, "emergency", false, door_order.LATCH)
        end
        return false
    end
    local light = if sim.tag.has({ entity = target, tag = light_flags.TAG })
        then sim.light.read(target)
        else nil
    if op == "light.toggle" and light ~= nil then
        return light_flags.switch(target, not light.enabled)
    end
    return false
end

return instruments
