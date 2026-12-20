local load_classes = require("@lib/load_classes")
local netmsg = require("@lib/netmsg")
local device_link = require("@lib/device_link")
local power_panel = require("@lib/power/power_panel")

-- The APC: its power panel and the three things about it that are not
-- mechanism.
--
-- `lib/power/power_panel.luau` opens the panel on an empty-hand primary
-- click (`include_native = true` composes the native `link` and `parts`
-- modules beside the live power view) and writes the master breaker,
-- port modes, and reserve flags through `sim.property.set`, which routes
-- through the same engine helpers as every other power mutation. The
-- native `link` and `parts` acts remain native (`docs/TGUI.md`).
--
-- What is left is a SENTENCE, a LADDER and a FLAG.
--
-- The sentence is `lib/device_link.luau`'s, said with this box's nouns. A
-- crewman who touches a panel gets its window and one line about what
-- it is carrying, because "online" and "suspended" are the engine's
-- words and nobody says them out loud. The access point and the router
-- are the other callers and differ in exactly two words
-- (fixtures/access_point.luau, fixtures/network_router.luau). "Fitting"
-- rather than "device" because what hangs off a panel is what the
-- panel feeds -- the tubes, the fans, whatever is on a cord -- and a
-- crewman reading the line knows what is plugged in without being told
-- there is a network at all.
--
-- The ladder is tg's autoset (docs/POWER.md): the engine hands this
-- file the cell's charge whenever it moves, and this file alone throws
-- the panel's load-class gates. The window shows them and never throws
-- one, so the ladder is the only answer to which classes a room gets.
--
-- The flag and ambient light follow `flow.store.done`: the panel knows
-- whether its room is running off its own cell, discharging, or fed from
-- discharging upstream storage (`store.fed_from_storage`), and emits
-- `low_power` only on transitions. What the lights do with it is theirs
-- (fixtures/light.luau); the panel also matches its own dim ambient glow
-- to its emissive charge screen (black/red/blue/green).
--
-- `power_panel.handle` runs on `interaction.use` with
-- `empty_hand_only = true`, passing tool clicks through to transitions
-- (such as the crowbar) and emitting the link summary from `on_open`.
local content = {
    id = "apc",
}

local NOUN = "APC"
local MEMBER = "fitting"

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
-- Whether this panel currently holds `low_power` on its device network.
local DIMMED = "lunatic/tfs:apc_dimmed"
local APC_FIELDS = { DIMMED, ALARM }

type ApcLightFace = "black" | "red" | "blue" | "green"
type ApcLightSpec = { enabled: boolean, color: string?, range: number?, power: number? }
type ApcDimState = { dimmed: boolean?, dirty: boolean? }

-- State-driven ambient lighting matching the APC's emissive screen overlays
-- (`apcov_chg0/1/2`, or dark when empty).
local APC_LIGHTS: { [ApcLightFace]: ApcLightSpec } = table.freeze({
    black = table.freeze({ enabled = false }) :: ApcLightSpec,
    red = table.freeze({ enabled = true, color = "#E05A5A", range = 2.0, power = 0.22 }) :: ApcLightSpec,
    blue = table.freeze({ enabled = true, color = "#5A96FA", range = 2.2, power = 0.26 }) :: ApcLightSpec,
    green = table.freeze({ enabled = true, color = "#5AC878", range = 2.2, power = 0.26 }) :: ApcLightSpec,
}) :: { [ApcLightFace]: ApcLightSpec }

local function apc_light_face(charge_j: number, charging: string): ApcLightFace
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

local function sync_apc_light(subject: Handle, face: ApcLightFace)
    local spec = APC_LIGHTS[face]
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
            error("fixtures/apc.luau: load class " .. class .. " has no ladder rung")
        end
        first = math.max(first, rung)
    end
    for class in RUNGS do
        if table.find(load_classes.power, class) == nil then
            error("fixtures/apc.luau: ladder rung " .. class .. " names no load class")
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
    sync_apc_light(subject, apc_light_face(ev.charge_j, ev.charging))

    local fields = sim.field.read(subject, APC_FIELDS)
    local dim_state: ApcDimState? = fields[DIMMED]
    local should_dim = not ev.tripped and (ev.on_reserve or store.gave or store.fed_from_storage)
    local was_dimmed = dim_state ~= nil and dim_state.dimmed == true
    local was_dirty = dim_state ~= nil and dim_state.dirty == true
    if was_dirty or should_dim ~= was_dimmed then
        local refused = sim.link.emit({
            subject = subject,
            payload = netmsg.light_flag(if should_dim then "set" else "clear", "low_power"),
        })
        local unsent = refused ~= nil
        if should_dim or unsent then
            sim.field.set({
                entity = subject,
                key = DIMMED,
                value = { dimmed = should_dim, dirty = if unsent then true else nil },
            })
        else
            sim.field.clear({ entity = subject, key = DIMMED })
        end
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

if sim ~= nil then
    sim.define("entity_field", ALARM, { schema = "bool", replicate = "sight" })
    sim.define("entity_field", DIMMED, {
        schema = {
            kind = "record",
            fields = {
                dimmed = "bool?",
                dirty = "bool?",
            },
        },
        replicate = "server",
    })
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    power_panel.handle(script_definition, {
        gates = true,
        parts = true,
        include_native = true,
        empty_hand_only = true,
        on_open = function(ev)
            local said = device_link.line(ev.subject, NOUN, MEMBER)
                or sim.msg("lunatic/tfs:lib.device_link.no_card", {})
            sim.message.send({ recipient = ev.actor, message = said })
        end,
    })

    script_definition:handle(
        "entity.initialize.done",
        { kind = "react" },
        function(ev: EntityInitializeDonePayload)
            local store = sim.flow.store(ev.entity)
            if store ~= nil then
                sync_apc_light(ev.entity, apc_light_face(store.charge_j, store.charging))
            end
        end
    )

    -- THE LADDER, APC AMBIENT LIGHT, AND LOW-POWER DIMMING FLAG, per panel on
    -- each pass its report changed. A gate, ambient light, or dimming flag is
    -- written only on state transitions so steady cells stay quiet.
    script_definition:handle("flow.store.done", { kind = "react" }, on_store_done)

    -- If a `low_power` emission is refused at apply time, mark dirty so the
    -- next `flow.store.done` retries it (same guard as `fixtures/air_alarm.luau`).
    script_definition:handle("link.emit.done", { kind = "react" }, function(ev: LinkEmitDonePayload)
        if ev.result == "done" then
            return
        end
        local dim_state: ApcDimState = sim.field.get(ev.self, DIMMED) or {}
        sim.field.set({
            entity = ev.self,
            key = DIMMED,
            value = { dimmed = dim_state.dimmed, dirty = true },
        })
    end)
end

return content
