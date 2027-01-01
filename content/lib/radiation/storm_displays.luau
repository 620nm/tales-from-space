-- Each map owes only its latest storm notice. A clear can outlive the weather.
local displays = {}

export type Notice = "warning" | "active" | "clear"
type Refresh = {
    instance: MapInstance,
    notice: Notice,
    requested: number,
    after: QueryCursor?,
    rows: { Handle }?,
    first: number,
}

-- Two pages per invocation, including a partly written page. At most two queries
-- and 256 field changes leave room for weather, timers and crew announcements.
local PAGE_SIZE = 64
local PAGES_PER_SEGMENT = 2
local SPARE_FUEL = 0.1

local LINE1 = "lunatic/tfs:display_line1"
local LINE2 = "lunatic/tfs:display_line2"
local LINES: { string } = table.freeze({ LINE1, LINE2 })
-- Uppercase ASCII, at most 40 characters (fixtures/status_display.luau).
local TITLE = "RADIATION STORM"
local WARNING = "SEEK SHELTER"
local ACTIVE = "STORM IN PROGRESS"

local pending: { [string]: Refresh } = {}
local last_slot: string? = nil

local function update(display: Handle, job: Refresh, deferred: boolean): ()
    -- Even a newly delivered cursor row can have moved since the scan began.
    if deferred then
        local at = if display.alive then display.tile else nil
        if at == nil or at.instance ~= job.instance then
            return
        end
    end
    local lines = sim.field.read(display, LINES)
    local title, text = lines[LINE1], lines[LINE2]
    if job.notice == "clear" then
        -- A crew member can edit either line while a clear is waiting.
        if title == TITLE then
            sim.field.clear({ entity = display, key = LINE1 })
        end
        if text == WARNING or text == ACTIVE then
            sim.field.clear({ entity = display, key = LINE2 })
        end
        return
    end
    -- A fresh warning or onset replaces existing text on every page.
    local message = if job.notice == "warning" then WARNING else ACTIVE
    if title ~= TITLE then
        local refusal = sim.field.set({ entity = display, key = LINE1, value = TITLE })
        if refusal ~= nil then
            return
        end
    end
    if text ~= message then
        sim.field.set({ entity = display, key = LINE2, value = message })
    end
end

local function read_page(job: Refresh): ThingPage
    local cursor = job.after
    if cursor ~= nil then
        return sim.query.things({ after = cursor, limit = PAGE_SIZE })
    end
    return sim.query.things({
        shape = { instance = job.instance },
        filter = { prototype = "status_display" },
        order = "oldest",
        limit = PAGE_SIZE,
    })
end

-- Return the page allowance still available to other maps in this invocation.
local function advance(slot: string, pages: number): number
    local job = pending[slot]
    if not job or not job.instance.alive then
        pending[slot] = nil
        return pages
    end
    -- A timer and the clock can run in different callbacks on the same tick.
    local deferred = job.rows ~= nil or job.after ~= nil or job.requested ~= sim.tick()
    for page_index = 1, pages do
        local rows: { Handle }
        local pending_rows = job.rows
        if pending_rows then
            rows = pending_rows
        else
            if sim.headroom() < SPARE_FUEL then
                return 0
            end
            local page = read_page(job)
            rows = page.rows
            job.after = page.next_cursor
            job.first = 1
            if page.cut_short then
                -- The cursor starts AFTER these rows. Save both before yielding
                -- and spend none of the query's return reserve on field writes.
                job.rows = if #rows > 0 then rows else nil
                if not job.rows and not job.after then
                    pending[slot] = nil
                end
                return 0
            end
        end
        for i = job.first, #rows do
            if sim.headroom() < SPARE_FUEL then
                job.rows, job.first = rows, i
                return 0
            end
            update(rows[i], job, deferred)
        end
        job.rows = nil
        if job.after == nil then
            pending[slot] = nil
            return pages - page_index
        end
    end
    return 0
end

-- A new storm on this instance supersedes any clear that outlived its cycle.
function displays.pending_slot(instance: MapInstance): string?
    for slot, job in pending do
        if job.instance == instance then
            return slot
        end
    end
    return nil
end

-- Replacing a job releases its unfinished page and cursor together.
function displays.request(slot: string, instance: MapInstance, notice: Notice): ()
    pending[slot] = {
        instance = instance,
        notice = notice,
        requested = sim.tick(),
        after = nil,
        rows = nil,
        first = 1,
    }
end

-- Run after the caller has settled its phase and scheduled its next deadline.
function displays.flush(slot: string): ()
    advance(slot, PAGES_PER_SEGMENT)
end

-- One shared allowance per clock event, rotating so a long hall cannot starve
-- another map. Advance all due phases before spending fuel on any signs.
function displays.resume(): ()
    if next(pending) == nil then
        return
    end
    local slots: { string } = {}
    local offset = 0
    local previous = last_slot
    for slot in pending do
        slots[#slots + 1] = slot
        if previous and slot <= previous then
            offset += 1
        end
    end
    table.sort(slots)
    local pages = PAGES_PER_SEGMENT
    for i = 0, #slots - 1 do
        local slot = slots[(offset + i) % #slots + 1]
        last_slot = slot
        pages = advance(slot, pages)
        if pages == 0 then
            return
        end
    end
end

function displays.reset(): ()
    table.clear(pending)
    last_slot = nil
end

return displays
