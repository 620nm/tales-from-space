-- Uranium sheet stack self-shielding, radioactive waste barrel rupture and
-- conserved contamination coating, and the `lunatic/tfs:radiation_leak_event`
-- staff action with wrench / lit-welder leak repair.
--
-- Pure at module load (no top-level `sim.*` calls); `uranium_and_leak.register()`
-- binds entity fields, messages, behaviors, staff action, and global handlers
-- from `content/main.luau`.

local uranium_and_leak = {}

type MessageArgs = { [string]: string | number | boolean | Quantity }
type StaffResult = boolean | { refused: string }
type UseResult = boolean | { replaced: boolean } | { refused: string }
type LeakToolKind = "wrench" | "welder_lit" | "welder_unlit"

-- Prototypes and physical constants (NIST XCOM 1.0 MeV uranium attenuation in
-- `content/radiations.luau` and 1.5 cm sheet mass in `content/items/materials/uranium_sheet.luau`).
uranium_and_leak.URANIUM_SHEET_PROTOTYPE = "uranium_sheet"
uranium_and_leak.URANIUM_MU_RHO_GAMMA = 0.007899 -- m2/kg
uranium_and_leak.URANIUM_SHEET_KG_PER_M2 = 284.0 -- kg/m2
uranium_and_leak.WASTE_BARREL_PROTOTYPE = "waste_barrel"

-- Entity field and staff action identifiers.
uranium_and_leak.LEAK_FIELD = "lunatic/tfs:radiation_leak_active"
uranium_and_leak.LEAK_STAFF_ACTION_ID = "lunatic/tfs:radiation_leak_event"

-- Default radiological leak powers (8 W gamma -> ~1.94 mGy/s at 1 m in air,
-- triggering hazard alarms while giving engineers time to patch; plus 4 W beta).
uranium_and_leak.DEFAULT_LEAK_GAMMA_W = 8.0
uranium_and_leak.DEFAULT_LEAK_BETA_W = 4.0

local AUDIENCE = "lunatic/tfs:round"
local MAX_LEAK_POWER_W = 10000.0
local FILM_EPSILON_MOL = 1e-9
local BARREL_FILM_TOTAL_CAP_MOL = 0.60
local BARREL_WATER_FILM_SHARE = 0.003
local BARREL_WATER_FILM_MAX_MOL = 0.30
local BARREL_BULK_FILM_SHARE = 0.01
local BARREL_BULK_FILM_MAX_MOL = 0.20
local BARREL_TRACE_FILM_SHARE = 0.20
local BARREL_TRACE_FILM_MAX_MOL = 0.05
local BARREL_BROADCAST_RADIUS = 7

local SHEET_TAU_1 = uranium_and_leak.URANIUM_MU_RHO_GAMMA * uranium_and_leak.URANIUM_SHEET_KG_PER_M2
local SHEET_SINGLE_DENOM = 1.0 - math.exp(-SHEET_TAU_1)

local MSG_PREFIX = "lunatic/tfs:lib.radiation.uranium."
local MSG_BARREL_INTACT = MSG_PREFIX .. "barrel_intact"
local MSG_BARREL_BROKEN = MSG_PREFIX .. "barrel_broken"
local MSG_BARREL_RUPTURED = MSG_PREFIX .. "barrel_ruptured"
local MSG_BARREL_EXAMINE_INTACT = MSG_PREFIX .. "barrel_examine_intact"
local MSG_BARREL_EXAMINE_BROKEN = MSG_PREFIX .. "barrel_examine_broken"
local MSG_LEAK_ALERT = MSG_PREFIX .. "leak_alert"
local MSG_LEAK_REPAIRED = MSG_PREFIX .. "leak_repaired"
local MSG_LEAK_EXAMINE = MSG_PREFIX .. "leak_examine"
local MSG_WELDER_UNLIT = MSG_PREFIX .. "welder_unlit"

local STAFF_BAD_TARGET = "lunatic/tfs:staff.radiation_leak_bad_target"
local STAFF_BAD_POWER = "lunatic/tfs:staff.radiation_leak_bad_power"
local STAFF_LEAK_REFUSED = "lunatic/tfs:staff.radiation_leak_refused"

local ZERO_PLACEHOLDER_MESSAGES: { string } = table.freeze({
    MSG_BARREL_INTACT,
    MSG_BARREL_BROKEN,
    MSG_BARREL_RUPTURED,
    MSG_BARREL_EXAMINE_INTACT,
    MSG_BARREL_EXAMINE_BROKEN,
    MSG_LEAK_EXAMINE,
    MSG_WELDER_UNLIT,
})

local non_strike_table: { [string]: boolean } = {
    geiger_counter = true,
    mop = true,
    dose_badge = true,
    beaker = true,
    bottle = true,
    syringe = true,
    laptop = true,
    health_analyzer = true,
}
local NON_STRIKE_ITEMS: { [string]: boolean } = table.freeze(non_strike_table)

local registered = false

local function send_msg(recipient: Handle, key: string, args: MessageArgs): ()
    sim.message.send({
        recipient = recipient,
        message = sim.msg(key, args),
    })
end

local function entity_label(target: Handle): string
    return target.name or target.prototype or target.base or "?"
end

local function is_leaking(target: Handle?): boolean
    return target ~= nil
        and target.alive
        and sim.field.get(target, uranium_and_leak.LEAK_FIELD) == true
end

local function leak_tool_kind(tool: Handle?): LeakToolKind?
    if tool == nil or not tool.alive then
        return nil
    end
    local proto = tool.base or tool.prototype
    if proto == "wrench" then
        return "wrench"
    end
    if proto == "welder" then
        return if tool.state == "lit" then "welder_lit" else "welder_unlit"
    end
    return nil
end

local function resolve_power(raw: unknown, fallback: number): (number?, boolean)
    if raw == nil then
        return fallback, true
    end
    if type(raw) ~= "number" then
        return nil, false
    end
    if raw ~= raw or raw < 0.0 or raw > MAX_LEAK_POWER_W then
        return nil, false
    end
    return raw, true
end

-- Exact 1D slab self-shielding saturation ratio `P_gamma(N) / P_gamma(1)` for
-- `N` stacked `uranium_sheet` slabs of optical depth `tau_1 = (mu/rho) * sigma_1`.
function uranium_and_leak.sheet_gamma_factor(count: number): number
    if count <= 1 then
        return 1.0
    end
    if SHEET_SINGLE_DENOM <= 0.0 then
        return 1.0
    end
    return (1.0 - math.exp(-count * SHEET_TAU_1)) / SHEET_SINGLE_DENOM
end

local function on_uranium_sheet_emit(
    ev: RadiationEmitPayload
): { watts_by_kind: { [string]: number }? }
    if ev.origin ~= "emits" then
        return {}
    end
    local source = ev.source
    if source == nil or not source.alive then
        return {}
    end
    local count = source.count or 1
    if count <= 1 then
        return {}
    end
    local next_watts: { [string]: number } = {}
    local gamma_factor = uranium_and_leak.sheet_gamma_factor(count)
    for kind, watts in ev.watts_by_kind do
        if kind == "gamma" then
            next_watts[kind] = (watts / count) * gamma_factor
        elseif kind == "alpha" then
            -- Alpha escapes only from the exposed outer skin regardless of stack height.
            next_watts[kind] = watts / count
        else
            next_watts[kind] = watts
        end
    end
    return { watts_by_kind = next_watts }
end

local function build_barrel_film_coat(reading: MatterRead): ({ [string]: number }, boolean)
    local coat: { [string]: number } = {}
    local any_coat = false
    local remaining_cap = BARREL_FILM_TOTAL_CAP_MOL
    local keys: { string } = {}
    for substance in reading.contents do
        keys[#keys + 1] = substance
    end
    table.sort(keys)
    for i = 1, #keys do
        if remaining_cap <= FILM_EPSILON_MOL then
            break
        end
        local substance = keys[i]
        local entry = reading.contents[substance]
        if entry ~= nil then
            local condensed = (entry.solid or 0.0) + (entry.liquid or 0.0)
            if condensed > FILM_EPSILON_MOL then
                local want: number
                if substance == "water" then
                    local scaled = condensed * BARREL_WATER_FILM_SHARE
                    want = if scaled < BARREL_WATER_FILM_MAX_MOL
                        then scaled
                        else BARREL_WATER_FILM_MAX_MOL
                elseif condensed > 1.0 then
                    local scaled = condensed * BARREL_BULK_FILM_SHARE
                    want = if scaled < BARREL_BULK_FILM_MAX_MOL
                        then scaled
                        else BARREL_BULK_FILM_MAX_MOL
                else
                    local scaled = condensed * BARREL_TRACE_FILM_SHARE
                    want = if scaled < BARREL_TRACE_FILM_MAX_MOL
                        then scaled
                        else BARREL_TRACE_FILM_MAX_MOL
                end
                if want > remaining_cap then
                    want = remaining_cap
                end
                if want > FILM_EPSILON_MOL then
                    coat[substance] = want
                    remaining_cap -= want
                    any_coat = true
                end
            end
        end
    end
    return coat, any_coat
end

-- Rupture an intact `waste_barrel`: coat its exterior film directly from its
-- own sealed vessel (zero minting), dump remaining liquid sludge and solid
-- dust onto `at.matter`, and switch state to `broken`.
function uranium_and_leak.rupture_waste_barrel(
    barrel: Handle,
    at: TileAddress,
    _actor: Handle?
): boolean
    if not barrel.alive or barrel.state ~= "intact" then
        return false
    end
    local reading = sim.matter_read(barrel)
    if reading ~= nil then
        local coat, any_coat = build_barrel_film_coat(reading)
        if any_coat then
            sim.film.deposit(barrel, coat, { from = barrel })
        end
        sim.matter.transfer({
            from = barrel,
            to = at.matter,
            amount = "all",
            reason = "waste_barrel_rupture",
        })
    end
    sim.appearance.set_state({ entity = barrel, state = "broken" })
    sim.sound.play({ sound = "smash", at = at })
    sim.sound.play({ sound = "slosh", at = at })
    sim.message.broadcast({
        at = at,
        radius = BARREL_BROADCAST_RADIUS,
        message = sim.msg(MSG_BARREL_RUPTURED, {}),
    })
    return true
end

local function on_waste_barrel_use(ev: InteractionUsePayload): UseResult
    if ev.gesture ~= "primary" then
        return { replaced = false }
    end
    local barrel = ev.subject
    if not barrel.alive then
        return { replaced = false }
    end
    local implement = ev.implement
    if barrel.state == "intact" then
        if implement == nil then
            send_msg(ev.actor, MSG_BARREL_INTACT, {})
            return true
        end
        local proto = implement.base or implement.prototype
        if proto == "crowbar" then
            uranium_and_leak.rupture_waste_barrel(barrel, ev.at, ev.actor)
            return true
        end
        if proto == "welder" then
            if implement.state ~= "lit" then
                return { refused = MSG_WELDER_UNLIT }
            end
            uranium_and_leak.rupture_waste_barrel(barrel, ev.at, ev.actor)
            return true
        end
        return { replaced = false }
    end
    if barrel.state == "broken" and implement == nil then
        send_msg(ev.actor, MSG_BARREL_BROKEN, {})
        return true
    end
    return { replaced = false }
end

local function on_waste_barrel_swing(ev: AttackSwingPayload): UseResult
    local barrel = ev.implement
    if barrel == nil or not barrel.alive or barrel.state ~= "intact" then
        return { replaced = false }
    end
    local held = ev.target
    local proto = held.base or held.prototype
    if proto ~= nil and NON_STRIKE_ITEMS[proto] == true then
        return { replaced = false }
    end
    uranium_and_leak.rupture_waste_barrel(barrel, ev.at, ev.actor)
    return true
end

local function on_waste_barrel_hit_done(ev: AttackHitDonePayload): ()
    if ev.result ~= "done" then
        return
    end
    local barrel = ev.target
    if barrel.alive and barrel.state == "intact" then
        uranium_and_leak.rupture_waste_barrel(barrel, ev.at, ev.actor)
    end
end

local function on_waste_barrel_examine(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local barrel = ev.subject
    if barrel == nil or not barrel.alive then
        return { lines = lines }
    end
    local key = if barrel.state == "broken"
        then MSG_BARREL_EXAMINE_BROKEN
        else MSG_BARREL_EXAMINE_INTACT
    lines[#lines + 1] = {
        key = "waste_barrel_state",
        message = sim.msg(key, {}),
    }
    return { lines = lines }
end

local function handle_leak_staff_action(ev: StaffActionPayload): StaffResult
    local target = ev.target
    if target == nil or not target.alive or target.tile == nil then
        return { refused = STAFF_BAD_TARGET }
    end
    local kind = target.kind
    if kind ~= "machine" and kind ~= "structure" then
        return { refused = STAFF_BAD_TARGET }
    end

    local raw_args = ev.args
    local has_args = type(raw_args) == "table"
    local gamma_w, ok_gamma = resolve_power(
        if has_args then raw_args.gamma_w else nil,
        uranium_and_leak.DEFAULT_LEAK_GAMMA_W
    )
    local beta_w, ok_beta = resolve_power(
        if has_args then raw_args.beta_w else nil,
        uranium_and_leak.DEFAULT_LEAK_BETA_W
    )
    if not ok_gamma or not ok_beta or gamma_w == nil or beta_w == nil then
        return { refused = STAFF_BAD_POWER }
    end
    if gamma_w + beta_w <= 0.0 then
        return { refused = STAFF_BAD_POWER }
    end

    local watts: { [string]: number } = {}
    if gamma_w > 0.0 then
        watts.gamma = gamma_w
    end
    if beta_w > 0.0 then
        watts.beta = beta_w
    end

    local refusal = sim.radiation.set_source(target, watts)
    if refusal ~= nil then
        return { refused = STAFF_LEAK_REFUSED }
    end
    sim.field.set({
        entity = target,
        key = uranium_and_leak.LEAK_FIELD,
        value = true,
    })
    sim.message.notify({
        audience = AUDIENCE,
        sender = "Charter Command",
        channel = "Common",
        message = sim.msg(MSG_LEAK_ALERT, {
            machine = entity_label(target),
        }),
    })
    return true
end

local function try_repair_leak(
    actor: Handle,
    target: Handle?,
    tool: Handle?,
    at: TileAddress
): ()
    if not actor.alive or not is_leaking(target) or target == nil then
        return
    end
    local tool_kind = leak_tool_kind(tool)
    if tool_kind == nil then
        return
    end
    if tool_kind == "welder_unlit" then
        send_msg(actor, MSG_WELDER_UNLIT, {})
        return
    end
    sim.radiation.clear_source(target)
    sim.field.clear({
        entity = target,
        key = uranium_and_leak.LEAK_FIELD,
    })
    sim.sound.play({
        sound = if tool_kind == "welder_lit" then "weld" else "ratchet",
        at = at,
    })
    send_msg(actor, MSG_LEAK_REPAIRED, {
        machine = entity_label(target),
    })
end

-- Veto normal machine/structure interaction ONLY when the clicked entity is an
-- active radiation leak and the actor holds a wrench or welding tool; normal
-- interactions on every non-leaking target pass through completely untouched.
local function veto_leaking_use(ev: InteractionUsePayload): { canceled: boolean }
    if
        ev.gesture == "primary"
        and is_leaking(ev.subject)
        and leak_tool_kind(ev.implement) ~= nil
    then
        return { canceled = true }
    end
    return { canceled = false }
end

local function on_leaking_use_done(ev: InteractionUseDonePayload): ()
    if ev.gesture ~= "primary" then
        return
    end
    if is_leaking(ev.subject) then
        try_repair_leak(ev.actor, ev.subject, ev.implement, ev.at)
    elseif ev.target ~= nil and is_leaking(ev.target) then
        try_repair_leak(ev.actor, ev.target, ev.subject, ev.at)
    end
end

local function on_leaking_use_refused(ev: InteractionUseRefusedPayload): ()
    if ev.gesture ~= "primary" then
        return
    end
    if is_leaking(ev.subject) then
        try_repair_leak(ev.actor, ev.subject, ev.implement, ev.at)
    elseif ev.target ~= nil and is_leaking(ev.target) then
        try_repair_leak(ev.actor, ev.target, ev.subject, ev.at)
    end
end

local function on_leak_examine(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    if not is_leaking(ev.subject) then
        return { lines = ev.lines }
    end
    local lines = table.clone(ev.lines)
    lines[#lines + 1] = {
        key = "radiation_leak_active",
        message = sim.msg(MSG_LEAK_EXAMINE, {}),
    }
    return { lines = lines }
end

-- Register uranium stack self-shielding, waste barrel rupture behavior, the
-- `lunatic/tfs:radiation_leak_event` staff action, and leak repair handlers.
function uranium_and_leak.register(): ()
    if registered then
        return
    end
    registered = true

    for i = 1, #ZERO_PLACEHOLDER_MESSAGES do
        sim.define("message", ZERO_PLACEHOLDER_MESSAGES[i], { placeholders = {} })
    end
    sim.define("message", MSG_LEAK_ALERT, { placeholders = { "machine" } })
    sim.define("message", MSG_LEAK_REPAIRED, { placeholders = { "machine" } })

    sim.define("entity_field", uranium_and_leak.LEAK_FIELD, {
        schema = "bool",
        replicate = "server",
    })

    local sheet_behavior = sim.define("behavior", "lunatic/tfs:" .. uranium_and_leak.URANIUM_SHEET_PROTOTYPE, {
        prototype = uranium_and_leak.URANIUM_SHEET_PROTOTYPE,
    })
    sheet_behavior:handle("radiation.emit", { kind = "transform" }, on_uranium_sheet_emit)

    local barrel_behavior = sim.define("behavior", "lunatic/tfs:" .. uranium_and_leak.WASTE_BARREL_PROTOTYPE, {
        prototype = uranium_and_leak.WASTE_BARREL_PROTOTYPE,
    })
    barrel_behavior:handle("interaction.use", { kind = "replace", route = "interact" }, on_waste_barrel_use)
    barrel_behavior:handle("attack.swing", { kind = "replace", route = "attack" }, on_waste_barrel_swing)
    barrel_behavior:handle("attack.hit.done", { kind = "react" }, on_waste_barrel_hit_done)
    barrel_behavior:handle("examine.lines", { kind = "transform" }, on_waste_barrel_examine)

    local leak_action = sim.define("staff_action", uranium_and_leak.LEAK_STAFF_ACTION_ID, {
        requires = "tfs_staff.weather",
        label_key = "lunatic/tfs:staff.radiation_leak_event",
        description_key = "lunatic/tfs:staff.radiation_leak_event_help",
        group = "weather",
        confirm = false,
        target = "entity",
        args = {
            gamma_w = { type = "number", optional = true },
            beta_w = { type = "number", optional = true },
        },
    })
    leak_action:handle("staff.action", { kind = "replace" }, handle_leak_staff_action)

    sim.handle("interaction.use", { kind = "veto", route = "interact" }, veto_leaking_use)
    sim.handle("interaction.use.done", { kind = "react" }, on_leaking_use_done)
    sim.handle("interaction.use.refused", { kind = "react" }, on_leaking_use_refused)
    sim.handle("examine.lines", { kind = "transform" }, on_leak_examine)
end

return uranium_and_leak
