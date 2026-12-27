-- A bump has one deadline, measured from physical rest even if delivery waited.
-- tg code/game/machinery/doors/windowdoor.dm:143-154,458-461, door.dm:753-756.
-- Power cut and restored before a pending close keeps its original time;
-- tg's overriding 6 s timer can make it earlier (door.dm:686). Deliberate.
local hold = {}

-- `dark` marks a deadline that came due while the motor had no power.
type Deadline = { generation: number, through: number, due: number?, dark: boolean? }

local DEADLINE = "lunatic/tfs:windoor_deadline"
-- tg's sticky `autoclose`: set by a bump open or a new leaf
-- (windowdoor.dm:146, windoor_assembly.dm:397), cleared only by a hand
-- (windowdoor.dm:458-461); a crowbar pry leaves it (:476-480).
local AUTOCLOSE = "lunatic/tfs:windoor_autoclose"
local TIMER = "lunatic/tfs:windoor_close"
local KEY = "bump"
local AUTOMATIC = "lunatic/tfs:windoor/close/"
local PUBLIC_S, RESTRICTED_S = 8, 5
local RETRY_S = 1
-- tg door.dm:2,753-756: power coming back closes a held leaf after
-- DOOR_CLOSE_WAIT (60 deciseconds). Seen by the next 1 s retry.
local POWER_RETURN_S = 6

local function read(leaf: Handle): Deadline?
    return sim.field.get(leaf, DEADLINE)
end

local function schedule(leaf: Handle, generation: number, ticks: number): ()
    local refusal = sim.timer.schedule({
        scope = leaf,
        id = TIMER,
        key = KEY,
        delay_seconds = sim.seconds(ticks),
        payload = { generation = generation },
    })
    if refusal ~= nil then
        sim.ledger.record({ kind = "lunatic/tfs:windoor_timer_refused", fields = { reason = refusal } })
    end
end

-- The cutoff also invalidates an older bump fact still waiting in the FIFO.
local function cancel_deadline(leaf: Handle, old: Deadline?, through: number): ()
    if old and old.through > through then
        return
    end
    if old and old.due and sim.timer.remaining({ scope = leaf, id = TIMER, key = KEY }) then
        sim.timer.cancel({ scope = leaf, id = TIMER, key = KEY })
    end
    sim.field.set({
        entity = leaf,
        key = DEADLINE,
        value = { generation = if old then old.generation + 1 else 1, through = through },
    })
end

function hold.cancel(leaf: Handle, through: number): ()
    cancel_deadline(leaf, read(leaf), through)
end

-- Rewrites the current deadline with `due` and `dark`; false when refused.
local function rewrite(leaf: Handle, current: Deadline, due: number, dark: boolean?): boolean
    local value: Deadline = { generation = current.generation, through = current.through, due = due, dark = dark }
    return sim.field.set({ entity = leaf, key = DEADLINE, value = value }) == nil
end

local function attempt(leaf: Handle, current: Deadline, due: number): ()
    local generation = current.generation
    local now = sim.tick()
    local remaining = due - now
    if remaining > 0 then
        schedule(leaf, generation, remaining)
        return
    end
    local door = sim.door.state(leaf)
    if door == nil or (not door.open and not door.moving) then
        return
    end
    if not door.powered and current.dark ~= true then
        rewrite(leaf, current, due, true)
    end
    if door.moving or not door.powered then
        -- The deadline survives both a power outage and a close that
        -- might still reopen on obstruction.
        schedule(leaf, generation, sim.ticks(RETRY_S))
        return
    end
    if current.dark == true then
        local wait = sim.ticks(POWER_RETURN_S)
        if rewrite(leaf, current, now + wait, nil) then
            schedule(leaf, generation, wait)
            return
        end
    end
    sim.door.close({ subject = leaf, request_id = AUTOMATIC .. generation })
end

local function fire(ev: TimerFirePayload): ()
    local leaf = ev.scope_entity
    if leaf == nil or not leaf.alive then
        return
    end
    local current = read(leaf)
    if current and current.due and ev.payload.generation == current.generation then
        attempt(leaf, current, current.due)
    end
end

local function delay(leaf: Handle): number
    local requirements = sim.access.requirement_of(leaf)
    local door = if requirements then requirements.door else nil
    if door ~= nil and not sim.access.check({ requires = door, set = sim.access.empty(door.realm) }).allowed then
        return RESTRICTED_S
    end
    return PUBLIC_S
end

-- A leaf forced open in the dark with autoclose still set waits for power
-- like an overdue bump: power back closes it 6 s later (door.dm:681-683).
local function arm_dark(leaf: Handle, tick: number): ()
    if sim.field.get(leaf, AUTOCLOSE) ~= true then
        return
    end
    local door = sim.door.state(leaf)
    local old = read(leaf)
    if door == nil or not door.open or door.powered or old == nil then
        return
    end
    local current: Deadline = { generation = old.generation + 1, through = tick, due = tick, dark = true }
    if sim.field.set({ entity = leaf, key = DEADLINE, value = current }) == nil then
        schedule(leaf, current.generation, sim.ticks(RETRY_S))
    end
end

function hold.rest(ev: DoorRestPayload): ()
    local leaf = ev.subject
    if not leaf.alive then
        return
    end
    if not ev.success then
        -- A failed close leaves the wait intact. Automatic orders retry on reply.
        return
    end
    if ev.origin ~= "bump" or ev.operation ~= "open" then
        hold.cancel(leaf, ev.tick)
        if ev.operation == "open" then
            arm_dark(leaf, ev.tick)
        end
        return
    end
    local old = read(leaf)
    if old and old.through >= ev.tick then
        return
    end
    local door = sim.door.state(leaf)
    if door == nil or not door.open then
        return
    end
    sim.field.set({ entity = leaf, key = AUTOCLOSE, value = true })
    local due = ev.tick + sim.ticks(delay(leaf))
    local current: Deadline = { generation = if old then old.generation + 1 else 1, through = ev.tick, due = due }
    if sim.field.set({ entity = leaf, key = DEADLINE, value = current }) == nil then
        attempt(leaf, current, due)
    end
end

-- A hand activation accepted on the leaf, powered or not: the wait and the
-- sticky autoclose both end (windowdoor.dm:458-461).
function hold.manual(leaf: Handle, through: number): ()
    hold.cancel(leaf, through)
    sim.field.clear({ entity = leaf, key = AUTOCLOSE })
end

-- A leaf that stands open and should close now, as a finished frame's new
-- leaf does (tg windoor_assembly.dm:375-398: autoclose set, then close()).
-- A dark leaf keeps the wait and closes once power returns; the first
-- retry gives a feed still settling on the new leaf one second.
function hold.close_now(leaf: Handle): ()
    local old = read(leaf)
    local now = sim.tick()
    local current: Deadline = { generation = if old then old.generation + 1 else 1, through = now, due = now }
    if sim.field.set({ entity = leaf, key = DEADLINE, value = current }) ~= nil then
        return
    end
    sim.field.set({ entity = leaf, key = AUTOCLOSE, value = true })
    local door = sim.door.state(leaf)
    if door and not door.powered then
        schedule(leaf, current.generation, sim.ticks(RETRY_S))
    else
        attempt(leaf, current, now)
    end
end

-- An accepted open at rest has a reply but no motor fact. Preserve the
-- cutoff of the wait it acknowledged if the reply itself was delayed.
function hold.opened(leaf: Handle): ()
    local current = read(leaf)
    if current and current.due then
        cancel_deadline(leaf, current, current.through)
    end
end

function hold.reply(ev: DoorOperationDonePayload): ()
    local leaf = ev.subject
    if not leaf.alive or ev.operation ~= "close" then
        return
    end
    local current = read(leaf)
    if current == nil or current.due == nil or ev.request_id ~= AUTOMATIC .. current.generation then
        return
    end
    if ev.success then
        cancel_deadline(leaf, current, current.through)
    elseif ev.reason == "blocked" or ev.reason == "unpowered" or ev.reason == "moving" then
        schedule(leaf, current.generation, sim.ticks(RETRY_S))
    end
end

function hold.register(): ()
    sim.define("entity_field", DEADLINE, {
        schema = {
            kind = "record",
            fields = { generation = "int", through = "int", due = "int?", dark = "bool?" },
        },
        replicate = "server",
    })
    sim.define("entity_field", AUTOCLOSE, { schema = "bool", replicate = "server" })
    local timer = sim.define("timer", TIMER, {
        scope = "entity",
        keyed = true,
        payload_schema = "generation:int",
    })
    timer:handle("timer.fire", { kind = "react" }, fire)
end

return hold
