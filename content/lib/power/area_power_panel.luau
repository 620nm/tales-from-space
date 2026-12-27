local area_box = require("@lib/power/area_box")
local area_power_program = require("@lib/power/area_power_program")
local device_link = require("@lib/device_link")
local light_flags = require("@lib/light_flags")
local load_classes = require("@lib/load_classes")
local power_panel = require("@lib/power/power_panel")
local program_advice = require("@lib/program_advice")

-- The APC and APN share a panel, load gates, alarm, report and lamp.
--
-- The engine reports a cell's charge or a pass-through store's mains feed;
-- the box's program says what to do about it (lib/power/area_power_program.luau,
-- docs/power/area-boxes.md), and this file alone throws the box's load-class gates. The
-- window shows them and never throws one.
--
-- The flag and ambient light follow `flow.store.done`: the box knows whether
-- its room is running off its own cell, discharging, or fed from discharging
-- upstream storage (`store.fed_from_storage`), and tells the lights on its
-- circuit only on transitions (lib/light_flags.luau).
--
-- One `interaction.use` handler answers every click: the panel takes an
-- empty hand, the crowbar opens the cover (lib/power/area_box.luau) and
-- anything else falls through.
local area_power_panel = {}

export type Spec = {
    -- Whether the box carries the room's network: its panel then shows the
    -- network link and it says a line about it.
    network: boolean,
    -- Mains-only boxes have no fitted parts seat or live parts property.
    parts: boolean?,
}

local NOUN = "area power and network"
-- "Fitting" rather than "device": what hangs off a box is what it feeds.
local MEMBER = "fitting"
local LOCK_REQUEST = "area_power_lock"
-- What a bare hand sees of a networked box beside its power: its network and lock.
local HAND_MODULES: { string } = { "link" }

-- On the panel, in the round record: `sight` so what a crewman at the
-- box could be shown is what a spec can read (t.structure_at).
local ALARM = "lunatic/tfs:power_alarm"
local TRIPPED = "gates.tripped"
-- The box that carries the room's network; the other has none.
local NETWORKED = "apn"
local FIELDS = { light_flags.LOW, ALARM }

-- Charge moving is heard from the engine. An edited program, a run the tick could
-- not afford and every report wait for the sweep.
local WATCH_TAG = "lunatic/tfs:area_power_box"
local WATCH_SWEEP = "lunatic/tfs:area_power_watch"
local WATCH_SECONDS = 2
-- How many boxes may report in a tick. One reaches 128 devices at most
-- (`recipients_per_emission`, tuning.luau), so two spend a quarter of the
-- tick's 1,024 deliveries. A hundred and fifty boxes take 75 ticks.
local WATCH_PAGE = 2
local WATCH_PAGES_PER_TICK = 1

-- What each box was last told and last said. A lost row costs one more run and
-- one more report.
type BoxMemory = {
    box: Handle,
    advice: area_power_program.PowerAdvice?,
    voice: area_power_program.PowerVoice?, -- nil on a box with no network
}
local memories: { [string]: BoxMemory } = {}

type LampFace = "black" | "red" | "blue" | "green"
type LampSpec = { enabled: boolean, color: string?, range: number?, power: number? }

-- State-driven ambient lighting matching the box's emissive screen overlays
-- (`apcov_chg0/1/2`, or dark when empty).
local LAMPS: { [LampFace]: LampSpec } = table.freeze({
    black = table.freeze({ enabled = false }) :: LampSpec,
    red = table.freeze({ enabled = true, color = "#E05A5A", range = 2.0, power = 0.22 }) :: LampSpec,
    blue = table.freeze({ enabled = true, color = "#5A96FA", range = 2.2, power = 0.26 }) :: LampSpec,
    green = table.freeze({ enabled = true, color = "#5AC878", range = 2.2, power = 0.26 }) :: LampSpec,
}) :: { [LampFace]: LampSpec }

local function lamp_face(charge_j: number, charging: string): LampFace
    if charging == "full" then
        return "green"
    end
    if charging == "charging" then
        return "blue"
    end
    if charge_j > 0 then
        return "red"
    end
    return "black"
end

local function store_lamp_face(store: FlowStore): LampFace
    if store.capacity_j <= 0 then
        return if store.fed then "green" else "black"
    end
    return lamp_face(store.charge_j, store.charging)
end

local function store_powered(store: FlowStore): boolean
    return if store.capacity_j <= 0 then store.fed else store.charge_j > 0
end

local function store_percent(store: FlowStore): number
    if store.capacity_j <= 0 then
        return if store.fed then 100 else 0
    end
    return math.clamp(100 * store.level // 1, 0, 100)
end

local function sync_lamp(subject: Handle, face: LampFace)
    local spec = LAMPS[face]
    local cur = sim.light.read(subject)
    if not spec.enabled then
        if cur ~= nil and cur.enabled then
            sim.light.set({ entity = subject, enabled = false })
        end
        return
    end
    -- `cur.range` and `cur.power` widen from `f32`, so compare with tolerance.
    local want_range = spec.range :: number
    local want_power = spec.power :: number
    if cur == nil or not cur.enabled or cur.color ~= spec.color then
        sim.light.set({
            entity = subject,
            enabled = true,
            color = spec.color,
            range = want_range,
            power = want_power,
        })
        return
    end
    local dr = cur.range - want_range
    local dp = cur.power - want_power
    if dr > 1e-4 or dr < -1e-4 or dp > 1e-4 or dp < -1e-4 then
        sim.light.set({
            entity = subject,
            enabled = true,
            color = spec.color,
            range = want_range,
            power = want_power,
        })
    end
end

local function memory_of(box: Handle, network: boolean): BoxMemory
    local name = tostring(box)
    local known = memories[name]
    if known ~= nil then
        return known
    end
    local memory: BoxMemory = {
        box = box,
        voice = if network then { say = false } else nil,
    }
    memories[name] = memory
    return memory
end

-- Everything a box does about how it stands now: its lamp, its circuit's lights,
-- its gates, its alarm and what it has to report. Each is written only on a change.
local function settle(box: Handle, tripped: boolean, network: boolean): ()
    local store = sim.flow.store(box)
    if store == nil then
        return
    end
    sync_lamp(box, store_lamp_face(store))

    local fields = sim.field.read(box, FIELDS)
    local low = not tripped and (store.on_reserve or store.gave or store.fed_from_storage)
    if low ~= (fields[light_flags.LOW] == true) then
        light_flags.set_low(box, low)
    end

    local gates = store.gates
    if gates == nil then
        return
    end
    local memory = memory_of(box, network)
    local alarmed = fields[ALARM] == true
    local facts: area_power_program.PowerFacts = {
        percent = store_percent(store),
        charging = store.capacity_j > 0 and store.charging == "charging",
        tripped = tripped,
        low = low,
        alarm = alarmed,
        gates = gates,
    }
    local answer, advice = area_power_program.ask(memory.advice, box, facts)
    memory.advice = advice

    -- An empty cell, an unfed pass-through, and a tripped breaker deliver
    -- nothing, whatever the program says, and the box calls each one.
    local empty = not store_powered(store)
    for _, class in load_classes.power do
        local want = answer.gates[class] and not empty
        if gates[class] ~= want then
            sim.property.set({
                subject = box,
                values = { ["gates." .. class] = want },
            })
        end
    end
    local alarm = answer.alarm or tripped or empty
    if alarm and not alarmed then
        sim.field.set({ entity = box, key = ALARM, value = true })
    elseif alarmed and not alarm then
        sim.field.clear({ entity = box, key = ALARM })
    end

    local voice = memory.voice
    if voice ~= nil then
        area_power_program.note(voice, box, facts, answer.say)
    end
end

-- `sweep.page` over both boxes: settles the ones owed a run and lets the networked
-- ones report. A box seen for the first time is settled too, so a program
-- speaks for a full cell the engine has nothing to say about.
local function on_watch_page(ev: SweepPagePayload): ()
    if ev.finished then
        for name, memory in memories do
            if not memory.box.alive then
                memories[name] = nil
            end
        end
    end
    for _, box in ev.entities do
        local name = tostring(box)
        local known = memories[name]
        if known == nil or program_advice.stale(known.advice, box, area_power_program.SLOT) then
            local rows = sim.property.read(box, { TRIPPED })
            local row = if rows ~= nil then rows[TRIPPED] else nil
            settle(box, row ~= nil and row.value == true, box.prototype == NETWORKED)
        end
        local memory = memories[name]
        local voice = if memory ~= nil then memory.voice else nil
        if voice ~= nil then
            area_power_program.speak(voice, box)
        end
    end
end

-- `link.emit.done`: a report the network carried to nobody was not said, and the
-- box makes its latest one again on the next sweep.
local function on_emit_done(ev: LinkEmitDonePayload): ()
    local memory = memories[tostring(ev.self)]
    local voice = if memory ~= nil then memory.voice else nil
    if voice ~= nil and (ev.result ~= "done" or ev.recipients == 0) then
        voice.said = nil
    end
end

-- The lock of a box with no network, thrown by whoever its key admits
-- (tg's togglelock, apc_tool_act.dm:477-491). Shutting one asks nothing.
local function toggle_lock(ev: InteractionUsePayload): area_box.UseResult
    local box = ev.subject
    local shut = device_link.locked(box)
    if shut then
        local key = sim.field.get(box, area_box.LOCK_KEY)
        if
            type(key) == "string"
            and key ~= ""
            and not sim.access.check({ actor = ev.actor, requires = key }).allowed
        then
            return { refused = "lunatic/tfs:lib.area_power_panel.access_denied" }
        end
    end
    sim.latch.set({ subject = box, latch = device_link.LOCK, on = not shut, request_id = LOCK_REQUEST })
    sim.sound.play({ sound = "click", at = ev.at })
    sim.message.send({
        recipient = ev.actor,
        message = sim.msg(
            if shut
                then "lunatic/tfs:lib.area_power_panel.unlocked"
                else "lunatic/tfs:lib.area_power_panel.locked",
            {}
        ),
    })
    return true
end

function area_power_panel.register(): ()
    sim.define("entity_field", ALARM, { schema = "bool", replicate = "sight" })
    sim.define("entity_field", area_box.LOCK_KEY, {
        schema = { kind = "str", max_bytes = 256 },
        replicate = "server",
    })
    area_power_program.register()
    sim.define("tag", WATCH_TAG, {})
    local watch = sim.define("sweep", WATCH_SWEEP, {
        tag = WATCH_TAG,
        period_seconds = WATCH_SECONDS,
        page_size = WATCH_PAGE,
        max_pages_per_tick = WATCH_PAGES_PER_TICK,
    })
    watch:handle("sweep.page", { kind = "react" }, on_watch_page)
end

function area_power_panel.attach(definition: Definition, spec: Spec): ()
    power_panel.handle(definition, {
        gates = true,
        parts = spec.parts ~= false,
        include_native = if spec.network then HAND_MODULES else nil,
        empty_hand_only = true,
        on_use = function(ev: InteractionUsePayload): area_box.UseResult?
            if ev.gesture == "secondary" and not spec.network then
                return toggle_lock(ev)
            elseif ev.gesture == "primary" and ev.implement ~= nil then
                return area_box.open(ev)
            end
            return nil
        end,
        on_open = if spec.network
            then function(ev: InteractionUsePayload)
                local said = device_link.line(ev.subject, NOUN, MEMBER)
                    or sim.msg("lunatic/tfs:lib.device_link.no_card", {})
                sim.message.send({ recipient = ev.actor, message = said })
            end
            else nil,
    })
    definition:handle(
        "entity.initialize.done",
        { kind = "react" },
        function(ev: EntityInitializeDonePayload)
            sim.tag.add({ entity = ev.entity, tag = WATCH_TAG })
            local store = sim.flow.store(ev.entity)
            if store ~= nil then
                sync_lamp(ev.entity, store_lamp_face(store))
            end
        end
    )
    -- Raised on a pass the store's report changed, so a steady cell is quiet.
    definition:handle("flow.store.done", { kind = "react" }, function(ev: FlowStoreDonePayload)
        settle(ev.subject, ev.tripped, spec.network)
    end)
    if spec.network then
        definition:handle("link.emit.done", { kind = "react" }, on_emit_done)
    end
    definition:handle("structure.replace.done", { kind = "react" }, area_box.replaced)
end

return area_power_panel
