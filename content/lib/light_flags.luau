-- What a ceiling light remembers, and when its program is asked again.
--
-- A light keeps its settings, what is in its socket and the warnings standing
-- over it. Where it draws from and whether its box is low it reads when it
-- needs them. Its program (lib/light_program.luau) is run when one of those
-- changes, when the program itself does, and on the beats it asked for.
--
-- One light can cost a handler 4,600 fuel (its own run and the stock one), and a
-- handler that runs dry is stopped for the round. Sweeps mark what they have no
-- fuel for and a power box only marks. The drain and beat timers each resume
-- where they stopped. A mark also holds a light back whose look just changed.
-- No light changes faster than `LOOK_SECONDS`, whoever asks, and what it burns
-- then is the last thing wanted.
--
-- A room's alarms reach a light over its device network. That its circuit runs
-- on stored power it hears from the box feeding it, on a network or not
-- (lib/power/area_power_panel.luau).
local light_program = require("@lib/light_program")
local netmsg = require("@lib/netmsg")

local light_flags = {}

export type LightSocketState = "ok" | "empty" | "broken" | "burned"
-- Each field is absent while it is what the light was made with.
export type LightMemory = {
    read color: string?, -- the tube's own, or the one set
    read brightness: number?, -- as set, 0 to 1; full when absent
    read socket: LightSocketState?, -- absent for a good tube
}
-- Called when anything a light's laptop page shows moved. `watts` is what it now
-- draws off the grid, nil when that did not move.
export type LightWatcher = (light: Handle, watts: number?) -> ()

light_flags.PROTOTYPE = "light"
light_flags.MEMORY = "lunatic/tfs:light_memory"
-- On an area power box while the circuit it feeds runs on stored power.
light_flags.LOW = "lunatic/tfs:circuit_low"
-- On a light while its program's last run gave no usable answer.
light_flags.FAULTED = "lunatic/tfs:light_faulted"
-- Every light, from its prototype.
light_flags.TAG = "lunatic/tfs:light_fitting"
local MEMORY = light_flags.MEMORY
local WARNINGS = "lunatic/tfs:light_warnings"
-- Half seconds between the beats its program asked for.
local AGAIN = "lunatic/tfs:light_again"
local FIELDS = table.freeze({ MEMORY, WARNINGS, light_flags.FAULTED, AGAIN })

local WARNED_TAG = "lunatic/tfs:light_warned"
local BEAT_TAG = "lunatic/tfs:light_beat"
-- A light owed a run.
local DUE_TAG = "lunatic/tfs:light_due"
local DUE_TIMER = "lunatic/tfs:light_due_drain"
local BEAT_TIMER = "lunatic/tfs:light_beats"

-- Three flashes a second at most, by any route.
local LOOK_SECONDS = 1 / 3
-- The share of a handler's fuel that must be left to relight one more light:
-- 8,000 of 50,000, over the dearest light and the marking of the rest.
local SPARE_FUEL = 0.16
local PAGE = 64

-- What one light holds at once: every cause from four alarms. Past it a new
-- row is refused, so a crowd of alarms cannot flicker a room.
local MAX_WARNINGS = 16
local EXPIRY_SWEEP_SECONDS = 2
-- Nothing announces that a program slot changed, so the lights are asked.
local PROGRAM_SWEEP_SECONDS = 2

local NO_MEMORY: LightMemory = {}
table.freeze(NO_MEMORY)

-- How a light last stood, by `tostring` of it. Losing an entry costs one run or
-- lets one change come early; a light taken down leaves its own until the round
-- ends.
type LitRecord = {
    program: (DislProgram | false)?, -- it was last lit by; false, an empty slot
    level: number?, -- of its cell, in tenths, as its program was last told
    moved_at: number?, -- the tick its look last changed
}
-- A captured absence is false. With nil, relight must read the store itself.
type StoreSample = FlowStore | false
local lit: { [string]: LitRecord } = {}
-- A cursor resumes after a whole page. A timer can also stop within it.
type PausedLights = { page: ThingPage, first: number }
local due_scan: PausedLights? = nil
local beat_scan: PausedLights? = nil
-- Only advance the last completed half second once the whole beat is counted.
local last_beat = 0
local counting_beat = 0
local watcher: LightWatcher? = nil

local function record_of(light: Handle): LitRecord
    local key = tostring(light)
    local known = lit[key]
    if known then
        return known
    end
    local record: LitRecord = {}
    lit[key] = record
    return record
end

local function half_seconds(): number
    return sim.tick() // (sim.tick_hz() * light_program.BEAT_SECONDS)
end

local function memory_of(light: Handle): LightMemory
    return sim.field.get(light, MEMORY) or NO_MEMORY
end

function light_flags.socket_of(light: Handle): LightSocketState
    return memory_of(light).socket or "ok"
end

-- The settings and socket carried by one reading of the light.
function light_flags.settings_of(
    emission: LightRead,
    memory: LightMemory?
): (string, number, LightSocketState)
    local remembered = memory or NO_MEMORY
    -- A color never remembered is the one it burns: it is written down before
    -- anything else is burned over it.
    return remembered.color or emission.color, remembered.brightness or 1, remembered.socket or "ok"
end

function light_flags.sync_picture(light: Handle, socket: LightSocketState, lit: boolean): ()
    local state = if socket == "ok" then (if lit then "on" else "off") else socket
    sim.appearance.set_state({ entity = light, state = state })
end

local function box_is_low(box: Handle?): boolean
    return box ~= nil and box.alive and sim.field.get(box, light_flags.LOW) == true
end

-- Fires the drain in `ticks`, or sooner if it already will.
local function arm_drain(ticks: number): ()
    local seconds = sim.seconds(ticks)
    local left = sim.timer.remaining({ scope = "round", id = DUE_TIMER })
    if left == nil or left > seconds then
        sim.timer.schedule({ id = DUE_TIMER, scope = "round", delay_seconds = seconds })
    end
end

local function arm_beats(resume: boolean?): ()
    if resume or sim.timer.remaining({ scope = "round", id = BEAT_TIMER }) == nil then
        sim.timer.schedule({
            id = BEAT_TIMER,
            scope = "round",
            delay_seconds = if resume then sim.seconds(1) else light_program.BEAT_SECONDS,
        })
    end
end

-- Keeps the light on the beat while its program asks for one.
local function keep_beat(light: Handle, was: number?, again: number?): ()
    if again == was then
        return
    elseif again == nil then
        sim.field.clear({ entity = light, key = AGAIN })
        sim.tag.remove({ entity = light, tag = BEAT_TAG })
        return
    end
    sim.field.set({ entity = light, key = AGAIN, value = again })
    if was == nil then
        sim.tag.add({ entity = light, tag = BEAT_TAG })
        arm_beats()
    end
end

-- Ticks before the light's look may change again. One more than the span: a
-- player's act is handled before the tick is counted and shows after it, so its
-- change is a tick younger than it says.
local function rest_ticks(light: Handle): number
    local moved_at = record_of(light).moved_at
    if moved_at == nil then
        return 0
    end
    local rest = moved_at + sim.ticks(LOOK_SECONDS) + 1 - sim.tick()
    return if rest > 0 then rest else 0
end

local function apart(a: number, b: number): boolean
    return a - b > 0.003 or b - a > 0.003
end

-- Whether `look` is not what the light burns. The engine keeps single
-- precision, whole milliseconds and a trough in 255ths.
local function differs(emission: LightRead, look: light_program.LightLook): boolean
    return emission.color ~= look.color
        or apart(emission.power, look.power)
        or apart(emission.range, look.range)
        or apart(emission.watts or 0, look.watts)
        or apart(emission.pulse_period_s or 0, look.pulse_s)
        or (look.pulse_min ~= nil and apart(emission.pulse_min or 0, look.pulse_min))
end

-- Asks the light's program what to burn now and burns it. A light with no
-- power or no good tube is dark whatever its program says, so it asks nothing.
-- Answers whether it burned an answer, and whether the tick's runs were spent and
-- it is marked to ask again. The caller has seen to its rest and its fuel.
local function relight(light: Handle, sample: StoreSample?): (boolean, boolean)
    local fields = sim.field.read(light, FIELDS)
    local memory: LightMemory = fields[MEMORY] or NO_MEMORY
    local store: FlowStore? = if sample == nil
        then sim.flow.store(light)
        elseif sample == false then nil
        else sample
    local emission = sim.light.read(light)
    if memory.socket ~= nil or store == nil or emission == nil then
        return false, false
    end
    local source = store.source
    if source ~= "grid" and source ~= "store" then
        return false, false
    end

    local on_cell = source == "store"
    local color = memory.color or emission.color
    local level = light_program.tenths(store.level)
    local again: number? = fields[AGAIN]
    local record = record_of(light)
    record.level = level
    local verdict = light_program.ask(light, {
        feed = {
            source = source,
            level = level,
            low = not on_cell and box_is_low(store.bridge),
        },
        warnings = light_program.standing(fields[WARNINGS]),
        settings = {
            color = color,
            brightness = if on_cell
                then light_program.cell_brightness(level)
                else memory.brightness or 1,
        },
        beat = if again ~= nil then half_seconds() // again else nil,
    })

    if verdict.later then
        sim.tag.add({ entity = light, tag = DUE_TAG })
        arm_drain(1)
    end
    local faulted = verdict.faulted
    if faulted ~= nil and faulted ~= (fields[light_flags.FAULTED] == true) then
        if faulted then
            sim.field.set({ entity = light, key = light_flags.FAULTED, value = true })
        else
            sim.field.clear({ entity = light, key = light_flags.FAULTED })
        end
    end
    local look = verdict.look
    if look == nil then
        if watcher ~= nil then
            watcher(light)
        end
        return false, verdict.later
    end
    if memory.color == nil and look.color ~= color then
        sim.field.patch({ entity = light, key = MEMORY, fields = { color = color } })
    end
    if differs(emission, look) then
        record.moved_at = sim.tick()
        sim.light.set({
            entity = light,
            color = look.color,
            range = look.range,
            power = look.power,
            watts = look.watts,
            pulse_period_s = look.pulse_s,
            pulse_min = look.pulse_min,
        })
    end
    keep_beat(light, again, look.again)
    if watcher ~= nil then
        watcher(light, look.watts)
    end
    return true, verdict.later
end

-- Relights one light now, or marks it: while its last change is fresh, and when
-- this tick's lights have asked many different questions already.
local function settle(light: Handle, sample: StoreSample?): boolean
    local rest = rest_ticks(light)
    if rest == 0 and light_program.busy() then
        rest = 1
    end
    if rest == 0 then
        local burned = relight(light, sample)
        return burned
    end
    sim.tag.add({ entity = light, tag = DUE_TAG })
    arm_drain(rest)
    return false
end

-- Settles as many of `lights` as this handler's fuel reaches and marks the rest.
-- Page samples go only to immediate relights; deferred lights read again later.
local function settle_page(lights: { Handle }, samples: { StoreSample }?): ()
    local short = false
    for index, light in lights do
        short = short or sim.headroom() < SPARE_FUEL
        if short then
            sim.tag.add({ entity = light, tag = DUE_TAG })
        else
            settle(light, if samples ~= nil then samples[index] else nil)
        end
    end
    if short then
        arm_drain(1)
    end
end

local function marked_lights(tag: string, after: QueryCursor?): ThingPage
    if after then
        return sim.query.things({ after = after, limit = PAGE })
    end
    return sim.query.things({
        shape = { world = true },
        filter = { all_tags = { tag } },
        order = "oldest",
        limit = PAGE,
    })
end

-- An interrupted query leaves just enough fuel to save the page and rearm.
-- The cursor pins membership, so even later pages need a live tag check on resume.
local function visit_marks(
    tag: string,
    paused: PausedLights?,
    visit: (Handle) -> ()
): PausedLights?
    local resumed = paused ~= nil
    local after: QueryCursor? = nil
    repeat
        local page: ThingPage
        local first = 1
        if paused then
            page, first = paused.page, paused.first
            paused = nil
        else
            page = marked_lights(tag, after)
            if page.cut_short then
                return { page = page, first = 1 }
            end
        end
        for index = first, #page.rows do
            if sim.headroom() < SPARE_FUEL then
                return { page = page, first = index }
            end
            local light = page.rows[index]
            if not resumed or (light.alive and sim.tag.has({ entity = light, tag = tag })) then
                visit(light)
            end
        end
        after = page.next_cursor
        if after and sim.headroom() < SPARE_FUEL then
            return { page = page, first = #page.rows + 1 }
        end
    until after == nil
    return nil
end

-- Relights the marked lights in spawn order. A light still at rest keeps its mark.
local function on_due(): ()
    local paused = due_scan
    due_scan = nil
    local soonest: number? = nil
    due_scan = visit_marks(DUE_TAG, paused, function(light: Handle): ()
        local rest = rest_ticks(light)
        if rest == 0 then
            local _, later = relight(light)
            if not later then
                sim.tag.remove({ entity = light, tag = DUE_TAG })
            end
        elseif soonest == nil or rest < soonest then
            soonest = rest
        end
    end)
    if due_scan or paused then
        arm_drain(1) -- recheck earlier lights and marks added during the scan
    elseif soonest ~= nil then
        arm_drain(soonest)
    end
end

-- `flow.source.done`: where the light draws from moved, or the box behind it
-- did.
function light_flags.refeed(light: Handle, source: string, previous: string): ()
    if (source == "none") ~= (previous == "none") and light_flags.socket_of(light) == "ok" then
        local emission = sim.light.read(light)
        light_flags.sync_picture(light, "ok", source ~= "none" and emission ~= nil and emission.enabled)
    end
    if source ~= "none" then
        settle(light)
    end
end

-- A box feeding lights says its circuit runs on stored power, or no longer
-- does. The word is on the box, where each light reads it. The lights it feeds
-- now are only marked, about 5 fuel each: this is the box's handler, and what
-- their programs cost must not stop it. They follow a tick later.
function light_flags.set_low(box: Handle, on: boolean): ()
    if on then
        sim.field.set({ entity = box, key = light_flags.LOW, value = true })
    else
        sim.field.clear({ entity = box, key = light_flags.LOW })
    end
    local marked = false
    for _, consumer in sim.flow.fed(box) do
        if consumer.prototype == light_flags.PROTOTYPE then
            local store = sim.flow.store(consumer)
            -- Nothing to a light on its own cell.
            if store ~= nil and store.source == "grid" then
                sim.tag.add({ entity = consumer, tag = DUE_TAG })
                marked = true
            end
        end
    end
    if marked then
        arm_drain(1)
    end
end

-- Whether two sets of rows tell a program different things.
local function tells_differently(
    a: { light_program.WarningRow },
    b: { light_program.WarningRow }
): boolean
    local before, after = light_program.standing(a), light_program.standing(b)
    if #before ~= #after then
        return true
    end
    for i, warning in before do
        if warning.cause ~= after[i].cause or warning.level ~= after[i].level then
            return true
        end
    end
    return false
end

-- Stores `rows` in place of `old`. True when that changes what the light's
-- program is told.
local function keep_warnings(
    light: Handle,
    old: { light_program.WarningRow },
    rows: { light_program.WarningRow },
    same_signal: boolean
): boolean
    if #rows == 0 then
        sim.field.clear({ entity = light, key = WARNINGS })
        sim.tag.remove({ entity = light, tag = WARNED_TAG })
    else
        sim.field.set({ entity = light, key = WARNINGS, value = rows })
        if #old == 0 then
            sim.tag.add({ entity = light, tag = WARNED_TAG })
        end
    end
    return not same_signal and tells_differently(old, rows)
end

-- `link.message.done`. Only the box above the light and what else that box
-- holds are heeded: that is its own room, and another room's alarm has no say.
-- The engine names the sender and its relation; the payload cannot. A sender
-- moves its own row for its own cause and no other.
function light_flags.heed(ev: LinkMessageDonePayload): ()
    if ev.relation ~= "parent" and ev.relation ~= "sibling" then
        return
    end
    local warning = netmsg.read_air_warning(ev.payload)
    if warning == nil then
        return
    end
    local light, from = ev.self, ev.from
    local old: { light_program.WarningRow } = sim.field.get(light, WARNINGS) or {}
    local rows: { light_program.WarningRow } = {}
    local same_signal = false
    local matched = false
    for _, row in old do
        if row.from == from and row.cause == warning.cause then
            same_signal = not matched and warning.level ~= "clear" and row.level == warning.level
            matched = true
        else
            rows[#rows + 1] = row
        end
    end
    if warning.level == "clear" then
        if #rows == #old then
            return
        end
    elseif #rows == MAX_WARNINGS then
        return
    else
        rows[#rows + 1] =
            { from = from, cause = warning.cause, level = warning.level, heard = sim.tick() }
    end
    if keep_warnings(light, old, rows, same_signal) then
        settle(light)
    end
end

-- Drops the warnings whose repeats stopped.
local function on_expiry_page(ev: SweepPagePayload): ()
    local oldest = sim.tick() - sim.ticks(netmsg.WARNING_EXPIRY_SECONDS)
    local changed: { Handle } = {}
    for _, light in ev.entities do
        local old: { light_program.WarningRow } = sim.field.get(light, WARNINGS) or {}
        local rows: { light_program.WarningRow } = {}
        for _, row in old do
            if row.heard >= oldest then
                rows[#rows + 1] = row
            end
        end
        if #rows ~= #old and keep_warnings(light, old, rows, false) then
            changed[#changed + 1] = light
        end
    end
    settle_page(changed)
end

-- Relights the lights whose beat came round since the last count.
local function on_beat(): ()
    local paused = beat_scan
    beat_scan = nil
    if not paused then
        counting_beat = half_seconds()
    end
    local beating = false
    beat_scan = visit_marks(BEAT_TAG, paused, function(light: Handle): ()
        beating = true
        local again: number? = sim.field.get(light, AGAIN)
        if again ~= nil and counting_beat // again ~= last_beat // again then
            settle(light)
        end
    end)
    if beat_scan then
        arm_beats(true)
        return
    end
    last_beat = counting_beat
    if beating or paused then
        arm_beats(half_seconds() > last_beat)
    end
end

-- A pending verdict is enough to rearm a timer. Its drain checks the marks.
local function may_have_marks(tag: string): boolean
    return sim.query.things({
        shape = { world = true },
        filter = { all_tags = { tag } },
        mode = "any",
    }).any ~= false
end

-- Relights the lights whose slot runs another program than it did, or whose
-- cell has moved a tenth: nothing announces either.
local function on_program_page(ev: SweepPagePayload): ()
    local changed: { Handle } = {}
    local samples: { StoreSample }? = nil
    for _, light in ev.entities do
        local record = record_of(light)
        local program = sim.disl.slot_program(light, light_program.SLOT) or false
        local store = sim.flow.store(light)
        local level = if store ~= nil and store.source ~= "none"
            then light_program.tenths(store.level)
            else record.level
        if record.program ~= program or record.level ~= level then
            record.program = program
            changed[#changed + 1] = light
            local captured: { StoreSample } = samples or {}
            captured[#changed] = store or false
            samples = captured
        end
    end
    settle_page(changed, samples)
    if ev.page_index == 0 then
        -- Recover lost timers last: either probe can consume the remaining fuel.
        if sim.headroom() < SPARE_FUEL or may_have_marks(DUE_TAG) then
            arm_drain(1)
        end
        if sim.headroom() < SPARE_FUEL or may_have_marks(BEAT_TAG) then
            arm_beats()
        end
    end
end

-- Sets a light's color, its brightness, or both, both checked by the caller.
function light_flags.adjust(light: Handle, change: { color: string?, brightness: number? }): ()
    sim.field.patch({
        entity = light,
        key = MEMORY,
        fields = { color = change.color, brightness = change.brightness },
    })
    if not settle(light) and watcher ~= nil then
        watcher(light)
    end
end

-- A new tube of `color` in the socket. The color is the tube's; how bright the
-- light is set stays, and so do the warnings over it.
function light_flags.fit_tube(light: Handle, color: string): ()
    local emission = sim.light.read(light)
    sim.field.patch({
        entity = light,
        key = MEMORY,
        fields = { color = color },
        clear = { "socket" },
    })
    sim.light.set({ entity = light, enabled = true })
    light_flags.sync_picture(light, "ok", emission ~= nil and emission.lit)
    settle(light)
end

-- Switches a light with a good tube. False when it has none.
function light_flags.switch(light: Handle, on: boolean): boolean
    local emission = sim.light.read(light)
    if emission == nil or light_flags.socket_of(light) ~= "ok" then
        return false
    end
    sim.light.set({ entity = light, enabled = on })
    light_flags.sync_picture(light, "ok", on and emission.lit)
    return true
end

local function disable_socket(light: Handle, socket: LightSocketState, lit: boolean): ()
    sim.field.patch({ entity = light, key = MEMORY, fields = { socket = socket } })
    sim.light.set({ entity = light, enabled = false })
    light_flags.sync_picture(light, socket, lit)
end

-- An authored fault persists across power changes until somebody refits the tube.
function light_flags.initialize_socket(light: Handle): ()
    local state = light.state
    if state == "broken" or state == "empty" or state == "burned" then
        disable_socket(light, state, false)
    end
end

function light_flags.shatter(light: Handle, lit: boolean): ()
    disable_socket(light, "broken", lit)
end

-- Names the one listener, the laptop page's. It is called for every light
-- relit, so it answers at once for a light nobody is looking at.
function light_flags.watch(listener: LightWatcher): ()
    watcher = listener
end

function light_flags.register(): ()
    sim.define("entity_field", light_flags.LOW, { schema = "bool", replicate = "server" })
    sim.define("entity_field", light_flags.FAULTED, { schema = "bool", replicate = "server" })
    sim.define("entity_field", AGAIN, { schema = "int", replicate = "server" })
    sim.define("entity_field", MEMORY, {
        schema = {
            kind = "record",
            fields = {
                color = { kind = "str", optional = true, max_bytes = 32 },
                brightness = "float?",
                socket = {
                    kind = "enum",
                    optional = true,
                    values = { "empty", "broken", "burned" },
                },
            },
        },
        replicate = "server",
    })
    sim.define("entity_field", WARNINGS, {
        schema = {
            kind = "list",
            max_len = MAX_WARNINGS,
            item = {
                kind = "record",
                fields = {
                    from = { kind = "str", max_bytes = 64 },
                    cause = { kind = "enum", values = light_program.CAUSES },
                    level = { kind = "enum", values = light_program.LEVELS },
                    heard = "int",
                },
            },
        },
        replicate = "server",
    })
    sim.define("tag", light_flags.TAG, {})
    sim.define("tag", WARNED_TAG, {})
    sim.define("tag", BEAT_TAG, {})
    sim.define("tag", DUE_TAG, {})
    sim.handle("round.bootstrap", { kind = "react" }, function()
        due_scan = nil
        beat_scan = nil
        last_beat = 0
        counting_beat = 0
    end)
    local drain = sim.define("timer", DUE_TIMER, { scope = "round" })
    drain:handle("timer.fire", { kind = "react" }, on_due)
    local beats = sim.define("timer", BEAT_TIMER, { scope = "round" })
    beats:handle("timer.fire", { kind = "react" }, on_beat)
    local expiry = sim.define("sweep", "lunatic/tfs:light_warning_expiry", {
        tag = WARNED_TAG,
        period_seconds = EXPIRY_SWEEP_SECONDS,
        page_size = 32,
        max_pages_per_tick = 2,
    })
    expiry:handle("sweep.page", { kind = "react" }, on_expiry_page)
    local programs = sim.define("sweep", "lunatic/tfs:light_programs", {
        tag = light_flags.TAG,
        period_seconds = PROGRAM_SWEEP_SECONDS,
        page_size = 32,
        max_pages_per_tick = 1,
    })
    programs:handle("sweep.page", { kind = "react" }, on_program_page)
end

return light_flags
