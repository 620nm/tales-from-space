local media_drive = require("@lib/media_drive")

-- The print queue shared by the copier and the fax. A machine runs its own
-- task: it sleeps out a page's run time, then lands the page with one atomic
-- documents.materialize (the engine's docs/luau-api/documents.md). Durations
-- are seconds of physical time: 4 s a copy, 2 s a fax page (80/40 ticks at
-- this pack's 20 Hz). The queue converts them with sim.ticks once per job,
-- which is exact at every integer rate; nothing here assumes a tick count.
--
-- A machine's busy var holds the sim second its job is due to end. A task the
-- host kills (fuel, watchdog, quarantine) cannot clean up after itself, so a
-- var still set a grace past its deadline is stale: `busy` ignores it and the
-- next `start`, `scan` or `recover` clears it and opens the seat again.
local printing = {
    paper = "paper",
    toner = "toner",
    max_copies = 10,
    copy_seconds = 4,
    fax_seconds = 2,
    stale_grace_seconds = 1,
    -- A pack ledger kind (content/ledger.luau): a job whose task raised.
    failure_kind = "lunatic/tfs:print_job_failed",
}

export type PrintRefusal = "busy" | "offline" | "insufficient_supplies"

-- `busy_key` is the fixture's declared entity field: the sim second the job is
-- due to end, from acceptance until the job settles. `seat` stays locked
-- against insert and eject until then. `stopped` hears why a job ended before
-- its last page. `began_tick` is the tick its clock started, the acceptance
-- tick when omitted.
export type PrintJob = {
    busy_key: string,
    source: DocumentFileSource | DocumentTextSource,
    stem: string,
    color: DocumentColor,
    pages: number,
    seconds: number,
    seat: string?,
    began_tick: number?,
    stopped: ((machine: Handle, reason: string) -> ())?,
}

-- A sheet held in `seat` for `seconds`, then ejected onto the machine's tile
-- whatever happened meanwhile. `finished` hears a scan that ran its course.
export type ScanJob = {
    busy_key: string,
    seconds: number,
    seat: string,
    finished: ((machine: Handle) -> ())?,
    stopped: ((machine: Handle, reason: string) -> ())?,
}

-- Each page is paid for by its own materialize; the queue lists the
-- per-output amount once, so a batch never charges count².
function printing.costs(): { { resource: string, amount: number } }
    return {
        { resource = printing.paper, amount = 1 },
        { resource = printing.toner, amount = 1 },
    }
end

-- The clicks a paper machine's `interaction.use` answers: an empty hand opens
-- the panel; a toner source, a paper source or a sheet is loaded.
function printing.actions(): { { [string]: any } }
    local function loading(
        id: string,
        label: string,
        tag: string,
        item: string
    ): { [string]: any }
        return {
            id = id,
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance." .. label,
            held = { fact = "held.tag", value = tag },
            uses_held = true,
            suggest = true,
            suggest_implement = { item = item },
        }
    end
    return {
        {
            id = "open",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.view_interface",
            held = { fact = "held.present", value = "false" },
        },
        loading("refill_toner", "refill_toner", "toner_source", "toner_cartridge"),
        loading("refill_paper", "refill_paper", "paper_source", "paper_bin"),
        loading("insert_original", "insert_original", "paper", "paper"),
    }
end

local function stock(machine: Handle, id: string): number
    for _, row in ipairs(sim.resources.read(machine)) do
        if row.id == id then
            return row.current
        end
    end
    return 0
end

-- Whether `pages` more outputs are affordable now: a powered machine holding
-- at least that many of every costed resource. Nothing is reserved; each page
-- is checked again when it lands.
function printing.affordable(machine: Handle, pages: number): PrintRefusal?
    if not sim.is_powered(machine) then
        return "offline"
    end
    for _, cost in ipairs(printing.costs()) do
        if stock(machine, cost.resource) < cost.amount * pages then
            return "insufficient_supplies"
        end
    end
    return nil
end

-- Whether a busy var names a live job at `now` (sim seconds): a deadline not
-- yet a grace behind us. Anything else, a missing var included, is not.
function printing.live(deadline: unknown, now: number): boolean
    return type(deadline) == "number" and now <= deadline + printing.stale_grace_seconds
end

function printing.busy(machine: Handle, busy_key: string): boolean
    return printing.live(sim.field.get(machine, busy_key), sim.seconds(sim.tick()))
end

local function unlock(machine: Handle, seat: string)
    sim.seat.lock({ entity = machine, seat = seat, locked = false })
end

-- Clears what a job the host killed left behind: a stale busy field and, when
-- given, its seat lock. A live job, or no job, is left alone. Returns whether
-- it cleared anything; unlocking an open seat is harmless.
function printing.recover(machine: Handle, busy_key: string, seat: string?): boolean
    if sim.field.get(machine, busy_key) == nil or printing.busy(machine, busy_key) then
        return false
    end
    sim.field.clear({ entity = machine, key = busy_key })
    if seat ~= nil then
        unlock(machine, seat)
    end
    return true
end

-- Puts a swallowed raise on the record (content/ledger.luau) as a best-effort
-- command of its own: a refusal must not touch the cleanup buffered before it.
local function record_failure(machine: Handle, stage: string, err: unknown)
    local text = string.sub(tostring(err), 1, 512)
    pcall(function()
        sim.ledger.record({
            kind = printing.failure_kind,
            fields = { machine = machine, stage = stage, error = text },
        })
    end)
end

-- Sleeps until `due`, never less than one tick.
local function sleep_until(due: number)
    sim.sleep(sim.seconds(math.max(1, due - sim.tick())))
end

-- Marks `machine` busy until `deadline` (a tick), holds `seat`, and spawns the
-- task that runs `body`. The body is pcalled and the cleanup is unconditional:
-- a raise would otherwise discard the buffered unlock, and a task ending never
-- releases a seat lock on its own. `body` returns the reason it stopped early,
-- or nil. `ended` hears how the job ended. False when the seat lock is refused
-- (another holds it): nothing starts.
local function enqueue(
    machine: Handle,
    busy_key: string,
    seat: string?,
    eject: boolean,
    started: number,
    deadline: number,
    body: (started: number) -> string?,
    ended: (reason: string?) -> ()
): boolean
    printing.recover(machine, busy_key, seat)
    if seat ~= nil then
        if sim.seat.lock({ entity = machine, seat = seat, locked = true }) ~= nil then
            return false
        end
    end
    sim.field.set({ entity = machine, key = busy_key, value = sim.seconds(deadline) })
    sim.spawn_task(machine, function()
        local ok, stop = pcall(body, started)
        if seat ~= nil then
            unlock(machine, seat)
            if eject then
                media_drive.eject(machine, seat, nil, machine.tile)
            end
        end
        sim.field.clear({ entity = machine, key = busy_key })
        -- What follows is best effort: a raise here would discard the cleanup
        -- above along with it.
        if not ok then
            record_failure(machine, "job", stop)
        end
        local noticed, err = pcall(ended, if ok then stop :: string? else "operation_failed")
        if not noticed then
            record_failure(machine, "notice", err)
        end
    end)
    return true
end

local function land_pages(machine: Handle, job: PrintJob, started: number): string?
    local per_page = sim.ticks(job.seconds)
    for page = 1, job.pages do
        sleep_until(started + page * per_page)
        local refusal = printing.affordable(machine, 1)
        if refusal ~= nil then
            return refusal
        end
        sim.documents.materialize({
            source = job.source,
            output = "paper",
            ext = "md",
            stem = job.stem,
            color = job.color,
            costs = printing.costs(),
        })
    end
    return nil
end

-- Accepts a print job on `machine` at the current tick or names why not. The
-- first page lands `job.seconds` after this tick, the next `job.seconds`
-- later, and a batch that cannot be fully supplied never starts.
function printing.start(machine: Handle, job: PrintJob): PrintRefusal?
    if printing.busy(machine, job.busy_key) then
        return "busy"
    end
    local refusal = printing.affordable(machine, job.pages)
    if refusal ~= nil then
        return refusal
    end
    local started = job.began_tick or sim.tick()
    local deadline = started + job.pages * sim.ticks(job.seconds)
    local enqueued = enqueue(machine, job.busy_key, job.seat, false, started, deadline, function()
        return land_pages(machine, job, started)
    end, function(stop)
        if stop ~= nil and job.stopped ~= nil then
            job.stopped(machine, stop)
        end
    end)
    return if enqueued then nil else "busy"
end

-- Accepts a scan at the current tick: the sheet leaves `job.seconds` later.
function printing.scan(machine: Handle, job: ScanJob): PrintRefusal?
    if printing.busy(machine, job.busy_key) then
        return "busy"
    end
    if not sim.is_powered(machine) then
        return "offline"
    end
    local started = sim.tick()
    local deadline = started + sim.ticks(job.seconds)
    local enqueued = enqueue(machine, job.busy_key, job.seat, true, started, deadline, function()
        sleep_until(deadline)
        return if sim.is_powered(machine) then nil else "offline"
    end, function(stop)
        if stop == nil then
            if job.finished ~= nil then
                job.finished(machine)
            end
        elseif job.stopped ~= nil then
            job.stopped(machine, stop)
        end
    end)
    return if enqueued then nil else "busy"
end

return printing
