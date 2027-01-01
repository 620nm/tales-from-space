-- The conveyor's capacitor, panel lamps, side joins and fitted-part play speeds.
local tile_steps = require("@lib/tile_steps")
local stock = require("@lib/vault/stock")

local motion = {}

type Drive = "laser" | "servo" | "capacitor"
type Stroke = { read drive: Drive, read seconds: number }
type Charge = { read joules: number, read watts: number, read tick: number }

motion.IDLE_W = 50
motion.CAPACITY_J = 60000
local CHARGER_W = 10000
local CHARGE = "lunatic/tfs:matter_conveyor_charge"
local TIMER = "lunatic/tfs:matter_conveyor_ready"
local EMPTY: Charge = table.freeze({ joules = 0, watts = 0, tick = 0 })
local LEFT = "matter_conveyor_join_left"
local RIGHT = "matter_conveyor_join_right"
motion.JOINS = table.freeze({ LEFT, RIGHT })

-- The atlas draws a teleport in 1.1 seconds and a trip along the belt in 3.8.
local TELEPORT: Stroke = { drive = "laser", seconds = 1.1 }
local BELT: Stroke = { drive = "servo", seconds = 3.8 }
table.freeze(TELEPORT)
table.freeze(BELT)
local STROKES: { [string]: Stroke } = {}
for _, material in stock.MATERIALS do
    STROKES["import_" .. material] = TELEPORT
    STROKES["store_left_" .. material] = BELT
    STROKES["store_right_" .. material] = BELT
    STROKES["fetch_left_" .. material] = BELT
    STROKES["fetch_right_" .. material] = BELT
    STROKES["export_" .. material] = TELEPORT
end
motion.STROKES = table.freeze(STROKES)

local function efficiency(lift: Handle, kind: Drive): number
    local parts = lift.components
    if parts ~= nil then
        for _, slot in parts do
            if slot.kind == kind then
                return slot.efficiency
            end
        end
    end
    return 0
end

local function has_box(at: TileAddress, dx: number): boolean
    local beside = tile_steps.beside(at, dx, 0)
    return beside ~= nil and sim.query.things({
        center = beside,
        shape = { circle = { radius = 0 } },
        filter = { prototype = "matter_lockbox", placement = "placed" },
        mode = "any",
    }).any == true
end

-- A join is physical even if the box is full or its panel is open.
local function joins(lift: Handle): boolean
    local at = lift.tile
    if at == nil then
        return false
    end
    local layers: { string } = {}
    if has_box(at, -1) then
        layers[1] = LEFT
    end
    if has_box(at, 1) then
        layers[#layers + 1] = RIGHT
    end
    return sim.appearance.set_layers({ subject = lift, layers = layers }) == nil
end

local function joules(charge: Charge, now: number): number
    if charge.watts == 0 then
        return charge.joules
    end
    local total = charge.joules + charge.watts * sim.seconds(now - charge.tick)
    return if total < motion.CAPACITY_J then total else motion.CAPACITY_J
end

local function set_rate(lift: Handle, charge: Charge): boolean
    if sim.field.set({ entity = lift, key = CHARGE, value = charge }) ~= nil then
        return false
    end
    local draw = if charge.watts > 0 then charge.watts else motion.IDLE_W
    if sim.property.set({ subject = lift, values = { draw_w = draw } }) ~= nil then
        -- Never count a charge whose load the cord could not take.
        sim.field.clear({ entity = lift, key = CHARGE })
        return false
    end
    return true
end

-- Settle the old rate before changing the cord draw. Keep a single deadline,
-- so a sweep or another job arriving cannot postpone a refill.
local function refill(lift: Handle, powered: boolean, spent: boolean): boolean
    local old: Charge = sim.field.get(lift, CHARGE) or EMPTY
    local now = sim.tick()
    local stored = if spent then 0 else joules(old, now)
    local full = stored == motion.CAPACITY_J
    local watts = if powered and not full then CHARGER_W * efficiency(lift, "capacitor") else 0
    local changed = spent or watts ~= old.watts
    if not changed and watts == 0 then
        return full
    end
    if changed and not set_rate(lift, { joules = stored, watts = watts, tick = now }) then
        return false
    end
    local deadline: TimerRemainingQuery = { scope = lift, id = TIMER, key = "refill" }
    if watts > 0 then
        if changed or sim.timer.remaining(deadline) == nil then
            -- A refused wake leaves the meter running. The next sweep retries it.
            local refusal = sim.timer.schedule({
                scope = lift,
                id = TIMER,
                key = deadline.key,
                delay_seconds = (motion.CAPACITY_J - stored) / watts,
            })
            if refusal ~= nil then
                return false
            end
        end
    elseif sim.timer.remaining(deadline) ~= nil and sim.timer.cancel({ scope = lift, id = TIMER, key = deadline.key }) ~= nil then
        return false
    end
    return full
end

function motion.register(wake: (Handle) -> ()): ()
    sim.define("entity_field", CHARGE, {
        schema = {
            kind = "record",
            fields = { joules = "float", watts = "float", tick = "int" },
        },
        replicate = "server",
    })
    local timer = sim.define("timer", TIMER, { scope = "entity", keyed = true })
    timer:handle("timer.fire", { kind = "react" }, function(ev: TimerFirePayload)
        local lift = ev.scope_entity
        if lift ~= nil and lift.alive then
            wake(lift)
        end
    end)
end

function motion.charge(lift: Handle): number
    return joules(sim.field.get(lift, CHARGE) or EMPTY, sim.tick())
end

function motion.refresh(lift: Handle, online: boolean, room: boolean, busy: boolean): boolean
    if not lift.alive then
        return false
    end
    local state = lift.state
    local open = state == "panel_open"
    local powered = not open and sim.is_powered(lift)
    local full = refill(lift, powered, false)
    if not joins(lift) then
        return false
    end
    if not open and not busy then
        local rest = if not powered
            then "closed"
            elseif online and room then "idle"
            else "disconnected"
        if state ~= rest and sim.appearance.set_state({ entity = lift, state = rest }) ~= nil then
            return false
        end
    end
    -- A full bank still serves withdrawals.
    return powered and online and full
end

function motion.play(lift: Handle, phase: string, token: number): boolean
    local stroke = STROKES[phase]
    if stroke == nil or not lift.alive or lift.state == "panel_open" then
        return false
    end
    local speed = efficiency(lift, stroke.drive)
    if speed <= 0 or not sim.is_powered(lift) then
        return false
    end
    return sim.rig.play({
        entity = lift,
        state = phase,
        duration_s = stroke.seconds / speed,
        token = token,
    }) == nil
end

function motion.spend(lift: Handle): ()
    if lift.alive then
        refill(lift, lift.state ~= "panel_open" and sim.is_powered(lift), true)
    end
end

return motion
