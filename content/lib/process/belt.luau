-- The conveyor belt's numbers and the questions its tiles, controls and
-- controllers share. The engine joins tiles into a run that is one device:
-- one address, one plug, one set of settings (its docs/construction/runs.md).
-- tg code/modules/recycling/conveyor.dm.
local belt = {}

belt.ID = "conveyor_belt"
-- The words a belt and its controls wear on the device network. A belt takes
-- no other device.
belt.CLASS = "conveyor"
belt.CONTROL_CLASS = "belt_control"
-- How far a control may stand from the nearest tile of its belt, in tiles. tg
-- links by name at any distance; this is one screen.
belt.CONTROL_RADIUS = 7
belt.MAX_CONTROLS = 16
-- Seconds a tile, as belts are made, and the span a lever may set
-- (conveyor.dm:35, 565).
belt.STOCK_SECONDS = 0.2
belt.FASTEST_SECONDS = 0.2
belt.SLOWEST_SECONDS = 20

belt.STOPPED = "stopped"
belt.FORWARD = "forward"
belt.REVERSE = "reverse"

-- One repaint owed to an entity, a control or a belt tile, once the engine has
-- settled whose controls are whose.
belt.REFRESH_TIMER = "lunatic/tfs:belt_refresh"
-- Past the next device pass (0.2 s), which is when a new address first answers.
local REFRESH_SECONDS = 0.3

local RUNNING = "conveyance.running"
local REVERSED = "conveyance.reversed"
local PACE = "conveyance.seconds_per_tile"

export type BeltPosition = "stopped" | "forward" | "reverse"
export type BeltSettings = { running: boolean, reversed: boolean, seconds: number }

-- What a script may read and write on a belt, for its prototype.
function belt.properties(): { [string]: { read: { string }, write: { string } } }
    local out = {}
    for _, key in { RUNNING, REVERSED, PACE } do
        out[key] = { read = { "script" }, write = { "script" } }
    end
    return out
end

-- The whole run's settings, read off any of its tiles. `running` is what a
-- control asked for; a belt without power stands still and keeps it.
function belt.settings(tile: Handle): BeltSettings?
    local read = sim.property.read(tile, { RUNNING, REVERSED, PACE })
    if read == nil then
        return nil
    end
    local running, reversed, pace = read[RUNNING], read[REVERSED], read[PACE]
    return {
        running = running ~= nil and running.value == true,
        reversed = reversed ~= nil and reversed.value == true,
        seconds = if pace ~= nil and type(pace.value) == "number" then pace.value else belt.STOCK_SECONDS,
    }
end

function belt.position(running: boolean, reversed: boolean): BeltPosition
    if not running then
        return "stopped"
    end
    return if reversed then "reverse" else "forward"
end

-- Every control on the belt shows `position` (conveyor.dm:505-512).
local function show(node: Handle, position: BeltPosition): ()
    for _, member in sim.query.link_members(node) do
        local link = sim.link_state(member)
        if link ~= nil and link.class == belt.CONTROL_CLASS and member.state ~= position then
            sim.appearance.set_state({ entity = member, state = position })
        end
    end
end

-- Switches the run `node` answers for. Its controls follow in the same order.
function belt.order(node: Handle, running: boolean, reversed: boolean): ()
    if sim.property.set({ subject = node, values = { [RUNNING] = running, [REVERSED] = reversed } }) == nil then
        show(node, belt.position(running, reversed))
    end
end

function belt.set_pace(node: Handle, seconds: number): boolean
    return sim.property.set({ subject = node, values = { [PACE] = seconds } }) == nil
end

-- The belt `control` is joined to, powered or not. The tree is bounded by the
-- network's node ceiling.
function belt.of_control(control: Handle): Handle?
    local own = sim.link_state(control)
    local parent = if own ~= nil then own.parent else nil
    if parent == nil then
        return nil
    end
    for _, node in sim.query.link_tree(control) do
        local link = sim.link_state(node)
        if link ~= nil and link.mac == parent then
            return if link.class == belt.CLASS then node else nil
        end
    end
    return nil
end

function belt.refresh_later(entity: Handle): ()
    sim.timer.schedule({ id = belt.REFRESH_TIMER, scope = entity, delay_seconds = REFRESH_SECONDS })
end

-- `timer.fire`: a belt tile repaints its run's controls, a control asks the
-- belt it is joined to and shows `stopped` with none.
function belt.on_refresh(ev: TimerFirePayload): ()
    local entity = ev.scope_entity
    if entity == nil or not entity.alive then
        return
    end
    local is_belt = entity.prototype == belt.ID
    local node = if is_belt then entity else belt.of_control(entity)
    local settings = if node ~= nil then belt.settings(node) else nil
    if node ~= nil and settings ~= nil then
        show(node, belt.position(settings.running, settings.reversed))
    elseif not is_belt and entity.state ~= belt.STOPPED then
        sim.appearance.set_state({ entity = entity, state = belt.STOPPED })
    end
end

-- `conveyance.run.done`: whoever switched the run, its controls agree.
function belt.on_run(ev: ConveyanceRunDonePayload): ()
    show(ev.subject, belt.position(ev.running, ev.reversed))
end

function belt.register(): ()
    local refresh = sim.define("timer", belt.REFRESH_TIMER, { scope = "entity" })
    refresh:handle("timer.fire", { kind = "react" }, belt.on_refresh)
end

return belt
