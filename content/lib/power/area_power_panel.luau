local area_box = require("@lib/power/area_box")
local device_link = require("@lib/device_link")
local light_flags = require("@lib/light_flags")
local load_classes = require("@lib/load_classes")
local power_panel = require("@lib/power/power_panel")

-- What an area power box does that is not mechanism, for both of them
-- (fixtures/apc.luau, fixtures/power/apn.luau): its panel, a LADDER, an
-- ALARM and a FLAG.
--
-- The ladder is tg's autoset (docs/POWER.md): the engine hands this file the
-- cell's charge whenever it moves, and this file alone throws the box's
-- load-class gates. The window shows them and never throws one, so the
-- ladder is the only answer to which classes a room gets.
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
}

local NOUN = "area power and network"
-- "Fitting" rather than "device": what hangs off a box is what it feeds.
local MEMBER = "fitting"
local LOCK_REQUEST = "area_power_lock"

-- tg's autoset, one rung per load class in percent of the cell: a
-- class keeps delivering while the cell is at or over its rung and
-- holds anything at all -- equipment to 30, lighting to 15, the room's
-- air until it is empty (apc_main.dm:11, :13, :637-664).
local RUNGS: { [string]: number } = { equipment = 30, lighting = 15, environment = 0 }
-- The power alarm goes up with the first shed and clears only above 75
-- (:15, :672-673).
local ALARM_CLEAR_ABOVE = 75
-- On the panel, in the round record: `sight` so what a crewman at the
-- box could be shown is what a spec can read (t.structure_at).
local ALARM = "lunatic/tfs:power_alarm"
local FIELDS = { light_flags.LOW, ALARM }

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

-- The rungs against lib/load_classes.luau, once at load: a class with
-- no rung would never be thrown and a rung naming no class is a line
-- nothing reads, so either refuses the file. Returns the first shed.
local function checked_first_shed(): number
    local first = 0
    for _, class in load_classes.power do
        local rung = RUNGS[class]
        if rung == nil then
            error("lib/power/area_power_panel.luau: load class " .. class .. " has no ladder rung")
        end
        first = math.max(first, rung)
    end
    for class in RUNGS do
        if table.find(load_classes.power, class) == nil then
            error("lib/power/area_power_panel.luau: ladder rung " .. class .. " names no load class")
        end
    end
    return first
end
local FIRST_SHED = checked_first_shed()

local function on_store_done(ev: FlowStoreDonePayload)
    local subject = ev.subject
    local store = sim.flow.store(subject)
    if store == nil then
        return
    end
    sync_lamp(subject, lamp_face(ev.charge_j, ev.charging))

    local fields = sim.field.read(subject, FIELDS)
    local low = not ev.tripped and (ev.on_reserve or store.gave or store.fed_from_storage)
    if low ~= (fields[light_flags.LOW] == true) then
        light_flags.set_low(subject, low)
    end

    local gates = store.gates
    if gates == nil then
        return
    end
    local percent = 100 * ev.level
    local has_charge = ev.charge_j > 0
    for _, class in load_classes.power do
        local want = has_charge and percent >= RUNGS[class]
        if gates[class] ~= want then
            sim.property.set({
                subject = subject,
                values = { ["gates." .. class] = want },
            })
        end
    end
    -- A tripped network delivers nothing whatever the cell holds,
    -- so the panel calls that too, and keeps calling it until the
    -- breaker is back and the cell is above the clear line.
    local alarmed = fields[ALARM] == true
    if not alarmed and (ev.tripped or percent < FIRST_SHED) then
        sim.field.set({ entity = subject, key = ALARM, value = true })
    elseif alarmed and not ev.tripped and percent > ALARM_CLEAR_ABOVE then
        sim.field.clear({ entity = subject, key = ALARM })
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
end

function area_power_panel.attach(definition: Definition, spec: Spec): ()
    power_panel.handle(definition, {
        gates = true,
        parts = true,
        include_native = spec.network,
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
            local store = sim.flow.store(ev.entity)
            if store ~= nil then
                sync_lamp(ev.entity, lamp_face(store.charge_j, store.charging))
            end
        end
    )
    -- The ladder, the ambient light and the dimming flag, per box on each
    -- pass its report changed. Each is written only on a transition, so a
    -- steady cell stays quiet.
    definition:handle("flow.store.done", { kind = "react" }, on_store_done)
    definition:handle("structure.replace.done", { kind = "react" }, area_box.replaced)
end

return area_power_panel
