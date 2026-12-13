-- A bump has one deadline, measured from physical rest even if delivery waited.
-- tg code/game/machinery/doors/windowdoor.dm:143-154,458-461.
local hold = {}

type Deadline = { generation: number, through: number, due: number? }

local DEADLINE = "lunatic/tfs:windoor_deadline"
local TIMER = "lunatic/tfs:windoor_close"
local KEY = "bump"
local AUTOMATIC = "lunatic/tfs:windoor/close/"
local PUBLIC_S, RESTRICTED_S = 8, 5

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
function hold.cancel(leaf: Handle, through: number): ()
    local old = read(leaf)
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

local function attempt(leaf: Handle, generation: number, due: number): ()
    local remaining = due - sim.tick()
    if remaining > 0 then
        schedule(leaf, generation, remaining)
        return
    end
    local door = sim.door.state(leaf)
    if door == nil then
        return
    end
    if door.moving then
        -- A concurrent close may still reopen on obstruction.
        schedule(leaf, generation, 1)
        return
    end
    if not door.open then
        return
    end
    if not door.powered then
        -- A supply outage can outlast the wait. Keep the original deadline.
        schedule(leaf, generation, sim.ticks(1))
        return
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
        attempt(leaf, current.generation, current.due)
    end
end

local function delay(leaf: Handle): number
    local requirements = sim.access.requirement_of(leaf)
    local door = if requirements then requirements.door else nil
    if door ~= nil and not sim.access.check({ requires = door, set = sim.access.empty("station") }).allowed then
        return RESTRICTED_S
    end
    return PUBLIC_S
end

function hold.rest(ev: DoorRestPayload): ()
    local leaf = ev.subject
    if not leaf.alive then
        return
    end
    if not ev.success then
        -- A late obstruction also has a failed order reply. Only that reply retries.
        return
    end
    if ev.origin ~= "bump" or ev.operation ~= "open" then
        hold.cancel(leaf, ev.tick)
        return
    end
    local old = read(leaf)
    if old and old.through >= ev.tick then
        return
    end
    local door = sim.door.state(leaf)
    if door == nil or door.moving or not door.open then
        return
    end
    local generation = if old then old.generation + 1 else 1
    local due = ev.tick + sim.ticks(delay(leaf))
    local refusal = sim.field.set({
        entity = leaf,
        key = DEADLINE,
        value = { generation = generation, through = ev.tick, due = due },
    })
    if refusal == nil then
        attempt(leaf, generation, due)
    end
end

-- An accepted open at rest has a reply but no motor fact. Preserve the
-- cutoff of the wait it acknowledged if the reply itself was delayed.
function hold.opened(leaf: Handle): ()
    local current = read(leaf)
    if current and current.due then
        hold.cancel(leaf, current.through)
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
        hold.cancel(leaf, current.through)
    elseif ev.reason == "blocked" or ev.reason == "unpowered" or ev.reason == "moving" then
        schedule(leaf, current.generation, 1)
    end
end

function hold.register(): ()
    sim.define("entity_field", DEADLINE, {
        schema = {
            kind = "record",
            fields = { generation = "int", through = "int", due = "int?" },
        },
        replicate = "server",
    })
    local timer = sim.define("timer", TIMER, {
        scope = "entity",
        keyed = true,
        payload_schema = "generation:int",
    })
    timer:handle("timer.fire", { kind = "react" }, fire)
end

return hold
