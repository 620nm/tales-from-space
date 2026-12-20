-- Surgical procedures, admission rules, timing/failure math, and choice UI
-- for Tales from Space (rebuilt from the 17 operations in pack Luau).
--
-- Numbers and rules match tgstation (`code/modules/surgery/operations/`):
--   * location modifier: optable 1.0, ordinary surface 1.25, bare deck 2.0
--   * past modifier 2.5, extra time turns into failure chance at 10 % / s
--   * hot implement threshold: 373.15 K (100 C) or lit flame
--   * one operation in flight per surgeon (tg DOAFTER_SOURCE_SURGERY)

local action_rules = require("@lib/action_rules")
local bloodshed = require("@lib/bloodshed")

local surgery = {}

local BARE_SURFACE_MOD = 2.0
local FAILURE_THRESHOLD = 2.5
local FAILURE_PER_SECOND = 10
local IMPLEMENT_HOT_AT_K = 373.15
local MAX_EFFECT_CHUNK = 40.0
local CHOICE_CHANNEL = "surgery"
local HAND_SEATS = { "left_grasper", "right_grasper" }

export type ToolProps = {
    tool: string?,
    tool_speed: number?,
    surgical: boolean?,
    force: number?,
    sharp: string?,
    refuse_nothing_key: string?,
}

export type ImplementSpec = {
    tool: string?,
    item: string?,
    sharp: string?,
    force_min: number?,
    heat: boolean?,
    organ: boolean?,
    mult: number,
}

export type Operation = {
    id: string,
    name: string,
    recommended_tool: string,
    part_any: { string }?,
    part_none: { string }?,
    requires: { string }?,
    any: { string }?,
    blocked: { string }?,
    sets: { string }?,
    clears: { string }?,
    damage: { [string]: number }?,
    heal: { [string]: number }?,
    heal_if: string?,
    organ: ("insert" | "remove" | "repair")?,
    organ_tag: string?,
    organ_heal: { to_fraction: number }?,
    organ_damage: { fraction: number }?,
    time: number,
    lying: boolean?,
    self_only: boolean?,
    self_operable: boolean?,
    ignore_clothes: boolean?,
    dead_only: boolean?,
    implements: { ImplementSpec },
}

type Candidate = {
    id: string,
    op: Operation,
    tool_mult: number,
    socket: string?,
    organ_name: string?,
}

type BusyEntry = {
    serial: number,
    expires_tick: number,
}

type ChoiceContext = {
    patient: Handle,
    zone: string,
    implement: Handle,
    serial: number,
}

local TOOLS: { [string]: ToolProps } = {
    scalpel = {
        tool = "scalpel",
        tool_speed = 1,
        surgical = true,
        force = 10,
        sharp = "edged",
        refuse_nothing_key = "lunatic/tfs:items.scalpel.there_is_nothing_to_do",
    },
    retractor = {
        tool = "retractor",
        tool_speed = 1,
        surgical = true,
        refuse_nothing_key = "lunatic/tfs:items.retractor.there_is_nothing_to_retract",
    },
    hemostat = {
        tool = "hemostat",
        tool_speed = 1,
        surgical = true,
    },
    cautery = {
        tool = "cautery",
        tool_speed = 1,
        surgical = true,
    },
    suture = {
        tool = "suture",
        tool_speed = 1,
        surgical = true,
    },
    surgical_drill = {
        tool = "drill",
        tool_speed = 1,
        surgical = true,
        force = 15,
        sharp = "pointy",
    },
    circular_saw = {
        tool = "saw",
        tool_speed = 1,
        surgical = true,
        force = 15,
        sharp = "edged",
    },
    bone_gel = {
        tool = "bonegel",
        tool_speed = 1,
        surgical = true,
    },
    shard = {
        force = 5,
        sharp = "edged",
    },
    wirecutters = {
        tool = "cutters",
    },
    screwdriver = {
        tool = "screwdriver",
        sharp = "pointy",
    },
    crowbar = {
        tool = "crowbar",
    },
    welder = {
        tool = "welder",
    },
    mop = {
        force = 8,
    },
    syringe = {
        sharp = "pointy",
    },
    defib = {
        force = 5,
    },
}

local JUMPSUIT_ZONES = { "chest", "pelvis", "l_arm", "r_arm", "l_leg", "r_leg" }
local JUMPSUIT_SET: { [string]: boolean } = {
    chest = true,
    pelvis = true,
    l_arm = true,
    r_arm = true,
    l_leg = true,
    r_leg = true,
}

local CLOTHING_COVERS: { [string]: { [string]: boolean } } = {
    uniform_cap = JUMPSUIT_SET,
    uniform_chemist = JUMPSUIT_SET,
    uniform_eng = JUMPSUIT_SET,
    uniform_gray = JUMPSUIT_SET,
    uniform_med = JUMPSUIT_SET,
    uniform_sec = JUMPSUIT_SET,
}

local CLOTHING_COVER_LISTS: { [string]: { string } } = {
    uniform_cap = JUMPSUIT_ZONES,
    uniform_chemist = JUMPSUIT_ZONES,
    uniform_eng = JUMPSUIT_ZONES,
    uniform_gray = JUMPSUIT_ZONES,
    uniform_med = JUMPSUIT_ZONES,
    uniform_sec = JUMPSUIT_ZONES,
}

local SURFACE_MODS: { [string]: number } = {
    optable = 1.0,
    table = 1.25,
    reinforced_table = 1.25,
    wood_table = 1.25,
    rack = 1.25,
}

local SOCKET_REQUIRES: { [string]: { string } } = {
    brain = { "bone_sawed" },
    heart = { "bone_sawed" },
    lungs = { "bone_sawed" },
    liver = { "bone_sawed" },
    stomach = { "bone_sawed" },
    appendix = { "bone_sawed" },
}

local ALL_SURGERY_FLAGS = {
    "skin_cut",
    "skin_open",
    "vessels_unclamped",
    "vessels_clamped",
    "organs_cut",
    "bone_drilled",
    "bone_sawed",
    "cavity_open",
}

local OPERATIONS: { Operation } = {
    {
        id = "clamp_bleeders",
        name = "clamp the bleeders",
        recommended_tool = "hemostat",
        requires = { "skin_open", "vessels_unclamped" },
        sets = { "vessels_clamped" },
        clears = { "vessels_unclamped" },
        heal = { brute = 20 },
        heal_if = "bone_sawed",
        time = 2.4,
        implements = {
            { tool = "hemostat", mult = 1 },
            { tool = "cutters", mult = 1.67 },
        },
    },
    {
        id = "close_incision",
        name = "mend the incision",
        recommended_tool = "cautery",
        any = { "skin_cut", "skin_open" },
        clears = ALL_SURGERY_FLAGS,
        heal = { brute = 40 },
        heal_if = "bone_sawed",
        time = 2.4,
        implements = {
            { tool = "cautery", mult = 1 },
            { tool = "suture", mult = 1 },
            { tool = "welder", heat = true, mult = 1.5 },
            { heat = true, mult = 3.33 },
        },
    },
    {
        id = "close_incision_self",
        name = "cauterize your own wound",
        recommended_tool = "heat",
        self_only = true,
        any = { "skin_cut", "skin_open" },
        clears = ALL_SURGERY_FLAGS,
        damage = { burn = 5 },
        time = 4.8,
        implements = {
            { heat = true, mult = 1 },
        },
    },
    {
        id = "drill_bone",
        name = "drill the bone",
        recommended_tool = "drill",
        requires = { "skin_open" },
        blocked = { "bone_sawed", "bone_drilled" },
        sets = { "bone_drilled" },
        time = 3,
        implements = {
            { tool = "drill", mult = 1 },
            { tool = "screwdriver", mult = 4 },
            { sharp = "pointy", force_min = 10, mult = 6.67 },
        },
    },
    {
        id = "fix_bone",
        name = "set the bone",
        recommended_tool = "bone gel",
        requires = { "skin_open" },
        any = { "bone_drilled", "bone_sawed" },
        clears = { "bone_drilled", "bone_sawed" },
        heal = { brute = 40 },
        time = 4,
        implements = {
            { tool = "bonegel", mult = 1 },
            { item = "bone_gel", mult = 1 },
        },
    },
    {
        id = "incise_organs",
        name = "incise the organs",
        recommended_tool = "scalpel",
        requires = { "skin_open" },
        blocked = { "organs_cut" },
        sets = { "organs_cut" },
        damage = { brute = 10 },
        time = 2.4,
        implements = {
            { tool = "scalpel", mult = 1 },
            { item = "shard", mult = 2.25 },
        },
    },
    {
        id = "incise_skin",
        name = "make an incision",
        recommended_tool = "scalpel",
        part_any = { "flesh" },
        part_none = { "robotic" },
        blocked = { "skin_cut", "skin_open" },
        sets = { "skin_cut", "vessels_unclamped" },
        time = 1.6,
        implements = {
            { tool = "scalpel", mult = 1 },
            { item = "shard", mult = 2.25 },
            { tool = "screwdriver", mult = 5 },
            { sharp = "edged", mult = 3.33 },
        },
    },
    {
        id = "insert_organ",
        name = "insert the organ",
        recommended_tool = "organ",
        organ = "insert",
        requires = { "skin_open", "organs_cut" },
        time = 1,
        implements = {
            { organ = true, mult = 1 },
        },
    },
    {
        id = "remove_organ",
        name = "remove an organ",
        recommended_tool = "hemostat",
        organ = "remove",
        requires = { "skin_open", "organs_cut" },
        time = 1,
        implements = {
            { tool = "hemostat", mult = 1 },
            { tool = "crowbar", mult = 1.8 },
        },
    },
    {
        id = "repair_brain",
        name = "perform neurosurgery",
        recommended_tool = "hemostat",
        organ = "repair",
        organ_tag = "brain",
        requires = { "skin_open" },
        organ_heal = { to_fraction = 0.25 },
        organ_damage = { fraction = 0.3 },
        time = 10,
        implements = {
            { tool = "hemostat", mult = 1.05 },
            { tool = "screwdriver", mult = 2.85 },
        },
    },
    {
        id = "repair_heart",
        name = "graft a coronary bypass",
        recommended_tool = "hemostat",
        organ = "repair",
        organ_tag = "heart",
        requires = { "skin_open", "organs_cut" },
        organ_heal = { to_fraction = 0.6 },
        organ_damage = { fraction = 0.2 },
        time = 9,
        implements = {
            { tool = "hemostat", mult = 1.05 },
            { tool = "cutters", mult = 2.85 },
        },
    },
    {
        id = "repair_liver",
        name = "remove the damaged section",
        recommended_tool = "scalpel",
        organ = "repair",
        organ_tag = "liver",
        requires = { "skin_open", "organs_cut" },
        organ_heal = { to_fraction = 0.1 },
        organ_damage = { fraction = 0.15 },
        time = 5.2,
        implements = {
            { tool = "scalpel", mult = 1.05 },
            { item = "shard", mult = 2.85 },
        },
    },
    {
        id = "repair_lungs",
        name = "excise the damaged lobe",
        recommended_tool = "scalpel",
        organ = "repair",
        organ_tag = "lung",
        requires = { "skin_open", "organs_cut" },
        organ_heal = { to_fraction = 0.6 },
        organ_damage = { fraction = 0.1 },
        time = 4.2,
        implements = {
            { tool = "scalpel", mult = 1.05 },
            { item = "shard", mult = 2.85 },
        },
    },
    {
        id = "retract_skin",
        name = "retract the skin",
        recommended_tool = "retractor",
        requires = { "skin_cut" },
        sets = { "skin_open" },
        clears = { "skin_cut" },
        time = 2.4,
        implements = {
            { tool = "retractor", mult = 1 },
            { tool = "screwdriver", mult = 2.25 },
            { tool = "cutters", mult = 2.85 },
        },
    },
    {
        id = "saw_bone",
        name = "saw through the bone",
        recommended_tool = "saw",
        requires = { "skin_open" },
        blocked = { "bone_sawed", "bone_drilled" },
        sets = { "bone_sawed" },
        damage = { brute = 50 },
        time = 5.4,
        implements = {
            { tool = "saw", mult = 1 },
            { sharp = "edged", force_min = 10, mult = 4 },
        },
    },
    {
        id = "tend_wounds",
        name = "tend the wounds",
        recommended_tool = "hemostat",
        blocked = { "skin_cut", "skin_open" },
        ignore_clothes = true,
        heal = { brute = 5, burn = 5 },
        time = 2.5,
        implements = {
            { tool = "hemostat", mult = 1 },
            { tool = "cutters", mult = 1.67 },
            { tool = "screwdriver", mult = 1.5 },
        },
    },
    {
        id = "unclamp_bleeders",
        name = "unclamp the bleeders",
        recommended_tool = "hemostat",
        requires = { "skin_open", "vessels_clamped" },
        sets = { "vessels_unclamped" },
        clears = { "vessels_clamped" },
        time = 2.4,
        implements = {
            { tool = "hemostat", mult = 1 },
            { tool = "cutters", mult = 1.67 },
        },
    },
}

local next_serial = 0
local busy_surgeons: { [string]: BusyEntry } = {}
local open_choice_ctx: { [string]: ChoiceContext } = {}

local function active_held(actor: Handle): Handle?
    local listing: any = sim.inventory(actor, { nested = false })
    if listing == nil then
        return nil
    end
    local seat = HAND_SEATS[(tonumber(listing.active_hand) or 0) + 1]
    if seat == nil then
        return nil
    end
    return sim.seat.contents(actor, seat)[1]
end

local function is_hot(item: Handle): boolean
    if item.state == "lit" then
        return true
    end
    local matter = sim.matter_read(item)
    return matter ~= nil and matter.moles > 0 and matter.temp_k >= IMPLEMENT_HOT_AT_K
end

type ImplementContext = {
    item: Handle,
    proto: string?,
    props: ToolProps?,
    speed: number,
    organ_checked: boolean,
    is_organ: boolean,
    hot_checked: boolean,
    hot: boolean,
}

local function make_implement_context(item: Handle, held_organ_checked: boolean, is_organ: boolean): ImplementContext
    local proto = item.prototype
    local props = if proto ~= nil then TOOLS[proto] else nil
    local speed = if props ~= nil and props.tool_speed ~= nil then props.tool_speed else 1.0
    return {
        item = item,
        proto = proto,
        props = props,
        speed = speed,
        organ_checked = held_organ_checked,
        is_organ = is_organ,
        hot_checked = false,
        hot = false,
    }
end

local function implement_mult_ctx(op: Operation, ctx: ImplementContext): number?
    local proto = ctx.proto
    local props = ctx.props
    for _, spec in op.implements do
        local matched = true
        if spec.tool ~= nil then
            if props == nil or props.tool ~= spec.tool then
                matched = false
            end
        elseif spec.item ~= nil then
            if proto ~= spec.item then
                matched = false
            end
        elseif spec.sharp ~= nil then
            local force = if props ~= nil and props.force ~= nil then props.force else 0
            if
                props == nil
                or props.sharp ~= spec.sharp
                or (spec.force_min ~= nil and force < spec.force_min)
            then
                matched = false
            end
        elseif spec.organ then
            if not ctx.organ_checked then
                ctx.organ_checked = true
                ctx.is_organ = sim.organ(ctx.item) ~= nil
            end
            if not ctx.is_organ then
                matched = false
            end
        elseif not spec.heat then
            matched = false
        end

        if matched and spec.heat then
            if not ctx.hot_checked then
                ctx.hot_checked = true
                ctx.hot = is_hot(ctx.item)
            end
            if not ctx.hot then
                matched = false
            end
        end

        if matched then
            return spec.mult * ctx.speed
        end
    end
    return nil
end

local function implement_mult(op: Operation, item: Handle?): number?
    if item == nil then
        return nil
    end
    return implement_mult_ctx(op, make_implement_context(item, false, false))
end

local function is_covered(patient: Handle, zone: string): boolean
    local listing = sim.inventory(patient, { nested = false })
    for i = 1, #listing do
        local row = listing[i]
        if row.location.kind == "worn" then
            local proto = row.item.prototype
            local zones = if proto ~= nil then CLOTHING_COVERS[proto] else nil
            if zones ~= nil and zones[zone] then
                return true
            end
        end
    end
    return false
end

local function location_mod(patient: Handle): number
    local tile = patient.tile
    if tile == nil then
        return BARE_SURFACE_MOD
    end
    local best = BARE_SURFACE_MOD
    for _, entity in sim.query.range(tile, 0, {}) do
        local proto = entity.prototype
        local mod = if proto ~= nil then SURFACE_MODS[proto] else nil
        if mod ~= nil and mod < best then
            best = mod
        end
    end
    return best
end

local function list_has(list: { string }?, needle: string): boolean
    if list == nil then
        return false
    end
    for _, entry in list do
        if entry == needle then
            return true
        end
    end
    return false
end

local function part_matches(op: Operation, part: PartRead): boolean
    if not part.present then
        return false
    end
    if op.part_any ~= nil then
        local found = false
        for _, tag in op.part_any do
            if list_has(part.tags, tag) then
                found = true
                break
            end
        end
        if not found then
            return false
        end
    end
    if op.part_none ~= nil then
        for _, tag in op.part_none do
            if list_has(part.tags, tag) then
                return false
            end
        end
    end
    local flags = part.flags
    if op.requires ~= nil then
        for _, flag in op.requires do
            if flags[flag] ~= true then
                return false
            end
        end
    end
    if op.any ~= nil then
        local found = false
        for _, flag in op.any do
            if flags[flag] == true then
                found = true
                break
            end
        end
        if not found then
            return false
        end
    end
    if op.blocked ~= nil then
        for _, flag in op.blocked do
            if flags[flag] == true then
                return false
            end
        end
    end
    return true
end

local function socket_flags_ok(socket_id: string, flags: { [string]: boolean }): boolean
    local needed = SOCKET_REQUIRES[socket_id]
    if needed == nil then
        return true
    end
    for _, flag in needed do
        if flags[flag] ~= true then
            return false
        end
    end
    return true
end

local function sorted_keys<V>(map: { [string]: V }): { string }
    local keys: { string } = {}
    for key in map do
        keys[#keys + 1] = key
    end
    table.sort(keys)
    return keys
end

local function sorted_socket_ids(sockets: { [string]: SocketRead }): { string }
    return sorted_keys(sockets)
end

local function collect_candidates(
    surgeon: Handle,
    patient: Handle,
    zone: string,
    implement: Handle?,
    ignore_lying: boolean,
    ignore_clothes: boolean
): { Candidate }
    if implement == nil then
        return {}
    end
    local body = sim.body.read(patient)
    if body == nil then
        return {}
    end
    local parts = sim.parts(patient)
    local part = if parts ~= nil then parts[zone] else nil
    if part == nil or not part.present then
        return {}
    end
    local is_self = surgeon == patient
    local lying = body.posture == "lying"
    local covered = if ignore_clothes then false else is_covered(patient, zone)
    local sockets = sim.sockets(patient)
    local socket_ids: { string } = if sockets ~= nil then sorted_socket_ids(sockets) else {}
    local held_organ = sim.organ(implement)
    local impl_ctx = make_implement_context(implement, true, held_organ ~= nil)
    local implement_name: string? = nil

    local out: { Candidate } = {}
    for _, op in OPERATIONS do
        if op.self_only and not is_self then
            continue
        end
        if is_self and not op.self_only and not op.self_operable then
            continue
        end
        if op.dead_only and body.animate then
            continue
        end
        if not ignore_lying and op.lying ~= false and not lying then
            continue
        end
        if not ignore_clothes and not op.ignore_clothes and covered then
            continue
        end
        local mult = implement_mult_ctx(op, impl_ctx)
        if mult == nil then
            continue
        end
        if not part_matches(op, part) then
            continue
        end

        if op.organ == nil then
            out[#out + 1] = {
                id = op.id,
                op = op,
                tool_mult = mult,
                socket = nil,
                organ_name = nil,
            }
        elseif sockets ~= nil then
            for _, socket_id in socket_ids do
                local sock = sockets[socket_id]
                if sock.zone ~= zone or not socket_flags_ok(socket_id, part.flags) then
                    continue
                end
                if op.organ == "insert" then
                    if sock.seated == false and held_organ ~= nil and held_organ.slot == socket_id then
                        if implement_name == nil then
                            implement_name = implement.name or socket_id
                        end
                        out[#out + 1] = {
                            id = op.id .. "|" .. socket_id,
                            op = op,
                            tool_mult = mult,
                            socket = socket_id,
                            organ_name = implement_name,
                        }
                    end
                elseif op.organ == "remove" then
                    if sock.seated ~= false then
                        out[#out + 1] = {
                            id = op.id .. "|" .. socket_id,
                            op = op,
                            tool_mult = mult,
                            socket = socket_id,
                            organ_name = sock.name or socket_id,
                        }
                    end
                elseif op.organ == "repair" then
                    if
                        sock.seated ~= false
                        and (op.organ_tag == nil or list_has(sock.tags, op.organ_tag))
                        and sock.damage ~= nil
                        and sock.damage > 0
                    then
                        out[#out + 1] = {
                            id = op.id .. "|" .. socket_id,
                            op = op,
                            tool_mult = mult,
                            socket = socket_id,
                            organ_name = sock.name or socket_id,
                        }
                    end
                end
            end
        end
    end
    return out
end

local function apply_chunked_damage(target: Handle, part: string, amounts: { [string]: number }): ()
    bloodshed.suppress_for(target)
    for _, pool in sorted_keys(amounts) do
        local left = amounts[pool]
        while left > 1e-6 do
            local chunk = if left < MAX_EFFECT_CHUNK then left else MAX_EFFECT_CHUNK
            sim.damage.apply({
                target = target,
                part = part,
                amounts = { [pool] = chunk },
            })
            left -= chunk
        end
    end
end

local function apply_chunked_heal(target: Handle, part: string, amounts: { [string]: number }): ()
    for _, pool in sorted_keys(amounts) do
        local left = amounts[pool]
        while left > 1e-6 do
            local chunk = if left < MAX_EFFECT_CHUNK then left else MAX_EFFECT_CHUNK
            sim.healing.apply({
                target = target,
                part = part,
                amounts = { [pool] = chunk },
            })
            left -= chunk
        end
    end
end

local function apply_chunked_organ(
    host: Handle,
    socket_id: string,
    total: number,
    mend: boolean
): ()
    local left = total
    while left > 1e-6 do
        local chunk = if left < MAX_EFFECT_CHUNK then left else MAX_EFFECT_CHUNK
        if mend then
            sim.component.mend({ host = host, selector = socket_id, amount = chunk })
        else
            sim.component.wear({ host = host, selector = socket_id, amount = chunk })
        end
        left -= chunk
    end
end

local function is_busy(surgeon: Handle): boolean
    local entry = busy_surgeons[tostring(surgeon)]
    return entry ~= nil and entry.expires_tick > sim.tick()
end

local function start_operation(
    surgeon: Handle,
    patient: Handle,
    zone: string,
    implement: Handle,
    candidate: Candidate
): ()
    local op = candidate.op
    local loc = if op.self_only then 1.0 else location_mod(patient)
    local raw_m = candidate.tool_mult * loc
    local rounded_m = ((raw_m * 100 + 0.5) // 1) / 100
    local m = if rounded_m > 0.01 then rounded_m else 0.01
    local real_secs = op.time * (if m < FAILURE_THRESHOLD then m else FAILURE_THRESHOLD)
    local failure_pct = 0
    if m > FAILURE_THRESHOLD then
        failure_pct = math.clamp(
            (FAILURE_PER_SECOND * op.time * (m - FAILURE_THRESHOLD) + 0.5) // 1,
            0,
            99
        )
    end

    local surgeon_key = tostring(surgeon)
    next_serial += 1
    local serial = next_serial
    busy_surgeons[surgeon_key] = {
        serial = serial,
        expires_tick = sim.tick() + sim.ticks(real_secs) + sim.tick_hz(),
    }

    local ok = pcall(function()
        sim.spawn_task(surgeon, function()
            local opts: DoAfterOptions = {
                subject = patient,
                stationary = true,
                subject_posture = if op.lying ~= false then "lying" else nil,
            }
            local outcome = sim.do_after(surgeon, real_secs, opts)
            local active = busy_surgeons[surgeon_key]
            if active ~= nil and active.serial == serial then
                busy_surgeons[surgeon_key] = nil
            end
            if outcome ~= "ok" then
                return
            end
            if surgeon.alive ~= true or patient.alive ~= true or implement.alive ~= true then
                return
            end
            if active_held(surgeon) ~= implement or implement_mult(op, implement) == nil then
                return
            end
            local body = sim.body.read(patient)
            if body == nil then
                return
            end
            if op.lying ~= false and body.posture ~= "lying" then
                return
            end
            if op.dead_only and body.animate then
                return
            end
            if not op.ignore_clothes and is_covered(patient, zone) then
                return
            end
            local parts = sim.parts(patient)
            local part = if parts ~= nil then parts[zone] else nil
            if part == nil or not part_matches(op, part) then
                return
            end

            local socket_id = candidate.socket
            local sock: SocketRead? = nil
            if op.organ ~= nil then
                if socket_id == nil then
                    return
                end
                local sockets = sim.sockets(patient)
                sock = if sockets ~= nil then sockets[socket_id] else nil
                if sock == nil or sock.zone ~= zone or not socket_flags_ok(socket_id, part.flags) then
                    return
                end
                if op.organ == "insert" then
                    local held_organ = sim.organ(implement)
                    if sock.seated ~= false or held_organ == nil or held_organ.slot ~= socket_id then
                        return
                    end
                elseif op.organ == "remove" then
                    if sock.seated == false then
                        return
                    end
                elseif op.organ == "repair" then
                    if
                        sock.seated == false
                        or sock.damage == nil
                        or sock.damage <= 0
                        or (op.organ_tag ~= nil and not list_has(sock.tags, op.organ_tag))
                    then
                        return
                    end
                end
            end

            if failure_pct > 0 and (sim.random("surgery") * 100) // 1 < failure_pct then
                if
                    op.organ == "repair"
                    and op.organ_damage ~= nil
                    and socket_id ~= nil
                    and sock ~= nil
                    and sock.max ~= nil
                then
                    apply_chunked_organ(patient, socket_id, sock.max * op.organ_damage.fraction, false)
                end
                return
            end

            local should_heal = op.heal ~= nil
                and (op.heal_if == nil or part.flags[op.heal_if] == true)
            if op.sets ~= nil or op.clears ~= nil then
                sim.part.set_flags({
                    body = patient,
                    part = zone,
                    set = op.sets,
                    clear = op.clears,
                })
            end
            if op.damage ~= nil and body.animate then
                apply_chunked_damage(patient, zone, op.damage)
            end
            if should_heal and op.heal ~= nil then
                apply_chunked_heal(patient, zone, op.heal)
            end

            if op.organ == "remove" and sock ~= nil and sock.seated ~= false then
                local landing = patient.tile
                if landing ~= nil then
                    sim.entity.transfer({
                        entity = sock.seated :: Handle,
                        to = landing,
                        reason = "surgery_remove",
                    })
                end
            elseif op.organ == "insert" and socket_id ~= nil then
                sim.entity.transfer({
                    entity = implement,
                    to = { holder = patient, seat = socket_id },
                    reason = "surgery_insert",
                })
            elseif
                op.organ == "repair"
                and op.organ_heal ~= nil
                and socket_id ~= nil
                and sock ~= nil
                and sock.damage ~= nil
                and sock.max ~= nil
            then
                local target_dmg = sock.max * op.organ_heal.to_fraction
                if sock.damage > target_dmg then
                    apply_chunked_organ(patient, socket_id, sock.damage - target_dmg, true)
                end
            end
        end)
    end)
    if not ok then
        local active = busy_surgeons[surgeon_key]
        if active ~= nil and active.serial == serial then
            busy_surgeons[surgeon_key] = nil
        end
    end
end

local function open_choices(
    surgeon: Handle,
    patient: Handle,
    zone: string,
    implement: Handle,
    candidates: { Candidate }
): ()
    local parts = sim.parts(patient)
    local part = if parts ~= nil then parts[zone] else nil
    next_serial += 1
    local serial = next_serial
    open_choice_ctx[tostring(surgeon)] = {
        patient = patient,
        zone = zone,
        implement = implement,
        serial = serial,
    }
    local prefix = zone .. ":" .. serial .. ":"
    local rows: { any } = {}
    for _, c in candidates do
        rows[#rows + 1] = {
            id = prefix .. c.id,
            op = c.op.id,
            op_name = c.op.name,
            socket = c.socket,
            organ_name = c.organ_name,
        }
    end
    ui.open({
        viewer = surgeon,
        owner = patient,
        channel = CHOICE_CHANNEL,
        view = {
            kind = "surgery_choices",
            patient = patient.name or "",
            zone = zone,
            zone_label = if part ~= nil then part.label else zone,
            choices = rows,
        },
        actions = { operate = 96 },
    })
end

local function diagnose_refusal(
    surgeon: Handle,
    patient: Handle,
    zone: string,
    implement: Handle,
    props: ToolProps
): string
    if #collect_candidates(surgeon, patient, zone, implement, true, false) > 0 then
        return "lunatic/tfs:lib.surgery.not_lying_down"
    end
    if #collect_candidates(surgeon, patient, zone, implement, false, true) > 0 then
        return "lunatic/tfs:lib.surgery.site_covered"
    end
    if #collect_candidates(surgeon, patient, zone, implement, true, true) > 0 then
        return "lunatic/tfs:lib.surgery.not_lying_down"
    end
    return props.refuse_nothing_key or "lunatic/tfs:lib.surgery.nothing_to_do"
end

local function dispatch(surgeon: Handle, patient: Handle, implement: Handle?): boolean
    if implement == nil then
        return false
    end
    local zone = sim.zone(surgeon)
    if zone == nil then
        return false
    end
    local proto = implement.prototype
    local props = if proto ~= nil then TOOLS[proto] else nil
    local is_surgical = props ~= nil and props.surgical == true

    if is_busy(surgeon) then
        if is_surgical or #collect_candidates(surgeon, patient, zone, implement, false, false) > 0 then
            sim.message.send({
                recipient = surgeon,
                message = sim.msg("lunatic/tfs:lib.surgery.already_operating", {}),
            })
            return true
        end
        return false
    end

    local candidates = collect_candidates(surgeon, patient, zone, implement, false, false)
    if #candidates == 0 then
        if is_surgical and props ~= nil then
            local key = diagnose_refusal(surgeon, patient, zone, implement, props)
            sim.message.send({
                recipient = surgeon,
                message = sim.msg(key, {}),
            })
            return true
        end
        return false
    end
    if #candidates == 1 then
        start_operation(surgeon, patient, zone, implement, candidates[1])
        return true
    end
    open_choices(surgeon, patient, zone, implement, candidates)
    return true
end

-- Entry from `human`'s `attack.swing` handler (other body clicked with held item).
function surgery.on_attack_swing(surgeon: Handle, patient: Handle, implement: Handle?): boolean
    return dispatch(surgeon, patient, implement)
end

-- Entry from `human`'s `interaction.use` handler when `ev.actor == ev.subject`.
function surgery.on_self_click(actor: Handle): boolean
    return dispatch(actor, actor, active_held(actor))
end

-- Entry from `human`'s `interaction.act` handler for the surgery choice window.
function surgery.on_choice_act(ev: any): any
    if ev.channel ~= CHOICE_CHANNEL or ev.action ~= "operate" or type(ev.value) ~= "string" then
        return { replaced = false }
    end
    local surgeon: Handle = ev.actor
    local patient: Handle = ev.subject
    local raw_pick: string = ev.value
    local surgeon_key = tostring(surgeon)
    local ctx = open_choice_ctx[surgeon_key]
    open_choice_ctx[surgeon_key] = nil
    ui.close_all({ owner = patient, channel = CHOICE_CHANNEL, viewer = surgeon })
    if is_busy(surgeon) then
        sim.message.send({
            recipient = surgeon,
            message = sim.msg("lunatic/tfs:lib.surgery.already_operating", {}),
        })
        return true
    end
    local pick_zone, pick_serial, pick_id = string.match(raw_pick, "^([^:]+):(%d+):(.+)$")
    if ctx == nil or pick_zone == nil or pick_serial == nil or pick_id == nil then
        return true
    end
    if ctx.patient ~= patient or tostring(ctx.serial) ~= pick_serial or ctx.zone ~= pick_zone then
        return true
    end
    local implement = active_held(surgeon)
    local zone = sim.zone(surgeon)
    if implement == nil or implement ~= ctx.implement or zone == nil or zone ~= pick_zone then
        return true
    end
    for _, candidate in collect_candidates(surgeon, patient, zone, implement, false, false) do
        if candidate.id == pick_id then
            start_operation(surgeon, patient, zone, implement, candidate)
            return true
        end
    end
    return true
end

-- Compact read-only catalog for the operating computer's pack UI.
function surgery.console_ops(): { any }
    local out: { any } = {}
    for _, op in OPERATIONS do
        out[#out + 1] = {
            id = op.id,
            name = op.name,
            recommended_tool = op.recommended_tool,
            part_any = op.part_any,
            part_none = op.part_none,
            requires = op.requires,
            any = op.any,
            blocked = op.blocked,
            ignore_clothes = op.ignore_clothes == true,
            self_only = op.self_only == true,
            dead_only = op.dead_only == true,
            organ = op.organ,
            organ_tag = op.organ_tag,
        }
    end
    return out
end

function surgery.clothing_covers(): { [string]: { string } }
    return CLOTHING_COVER_LISTS
end

local DEFAULT_ZONE_ORDER = { "head", "chest", "pelvis", "l_arm", "r_arm", "l_leg", "r_leg" }

function surgery.zones_for(actor: Handle): { { id: string, label: string } }
    local parts = sim.parts(actor)
    if parts == nil then
        return {}
    end
    local seen: { [string]: boolean } = {}
    local out: { { id: string, label: string } } = {}
    for _, id in DEFAULT_ZONE_ORDER do
        local row = parts[id]
        if row ~= nil then
            seen[id] = true
            out[#out + 1] = { id = id, label = row.label }
        end
    end
    for _, id in sorted_keys(parts) do
        if not seen[id] then
            local row = parts[id]
            out[#out + 1] = { id = id, label = row.label }
        end
    end
    return out
end

-- Declared action rows for surgical tools, keyed on `target.lying` and
-- `target.part_flag` so hover hints disclose the active step.
local LYING: action_rules.Selector = action_rules.fact("target.lying", true)
local function has_flag(flag: string): action_rules.Selector
    return action_rules.fact("target.part_flag", flag)
end
local function no_flag(flag: string): action_rules.Selector
    return { ["not"] = has_flag(flag) }
end

local function surgical_action(id: string, visible: action_rules.Selector): action_rules.Action
    local row = action_rules.attack(id)
    row.visible = visible
    return row
end

function surgery.tool_actions(proto_id: string): { action_rules.Action }
    if proto_id == "scalpel" then
        return {
            surgical_action("incise_skin", { all = { LYING, no_flag("skin_cut"), no_flag("skin_open") } }),
            surgical_action("incise_organs", { all = { LYING, has_flag("skin_open"), no_flag("organs_cut") } }),
            surgical_action("operate_organs", { all = { LYING, has_flag("skin_open"), has_flag("organs_cut") } }),
        }
    elseif proto_id == "retractor" then
        return {
            surgical_action("retract_skin", { all = { LYING, has_flag("skin_cut") } }),
        }
    elseif proto_id == "hemostat" then
        return {
            surgical_action("tend_wounds", { all = { LYING, no_flag("skin_cut"), no_flag("skin_open") } }),
            surgical_action("clamp_bleeders", { all = { LYING, has_flag("skin_open"), has_flag("vessels_unclamped") } }),
            surgical_action("unclamp_bleeders", { all = { LYING, has_flag("skin_open"), has_flag("vessels_clamped") } }),
            surgical_action("operate_organs", { all = { LYING, has_flag("skin_open"), has_flag("organs_cut") } }),
        }
    elseif proto_id == "cautery" or proto_id == "suture" then
        return {
            surgical_action("close_incision", { all = { LYING, { any = { has_flag("skin_cut"), has_flag("skin_open") } } } }),
        }
    elseif proto_id == "surgical_drill" then
        return {
            surgical_action("drill_bone", { all = { LYING, has_flag("skin_open"), no_flag("bone_sawed"), no_flag("bone_drilled") } }),
        }
    elseif proto_id == "circular_saw" then
        return {
            surgical_action("saw_bone", { all = { LYING, has_flag("skin_open"), no_flag("bone_sawed"), no_flag("bone_drilled") } }),
        }
    elseif proto_id == "bone_gel" then
        return {
            surgical_action("fix_bone", { all = { LYING, has_flag("skin_open"), { any = { has_flag("bone_drilled"), has_flag("bone_sawed") } } } }),
        }
    end
    return {}
end

return surgery
