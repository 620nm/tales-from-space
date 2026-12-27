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

-- The belts in range of `control`, nearest first. A hub listing names no class,
-- so a tile in range is what tells a belt from an access point.
function belt.hubs_for(control: Handle, actor: Handle): { LinkHub }
    local at = control.tile
    local belts: { LinkHub } = {}
    if at == nil then
        return belts
    end
    local macs: { [string]: boolean } = {}
    for _, tile in sim.query.range(at, belt.CONTROL_RADIUS, { prototype = belt.ID }) do
        local link = sim.link_state(tile)
        if link ~= nil then
            macs[link.mac] = true
        end
    end
    for _, hub in sim.query.link_hubs(control, actor) do
        if macs[hub.mac] then
            belts[#belts + 1] = hub
        end
    end
    return belts
end

-- `control` shows what its belt is set to, and `stopped` with no belt.
function belt.repaint(control: Handle): ()
    local node = belt.of_control(control)
    local settings = if node ~= nil then belt.settings(node) else nil
    local position = if settings ~= nil then belt.position(settings.running, settings.reversed) else belt.STOPPED
    if control.state ~= position then
        sim.appearance.set_state({ entity = control, state = position })
    end
end

-- `conveyance.run.done`: whoever switched the run, its controls agree.
function belt.on_run(ev: ConveyanceRunDonePayload): ()
    show(ev.subject, belt.position(ev.running, ev.reversed))
end

return belt
