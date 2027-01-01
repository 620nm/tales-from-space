-- Tool properties, clothing coverage, surface speed modifiers, limb
-- prototype mapping, and action-rule selectors for surgery and defibrillation.
local action_rules = require("@lib/action_rules")
local types = require("@lib/medical/surgery_types")

local tools = {}

export type ImplementContext = {
    item: Handle?,
    proto: string?,
    props: types.ToolProps?,
    speed: number,
    organ_checked: boolean,
    is_organ: boolean,
    hot_checked: boolean,
    hot: boolean,
}

local BARE_SURFACE_MOD = 2.0
local IMPLEMENT_HOT_AT_K = 373.15

local TOOLS: { [string]: types.ToolProps } = {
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
    hemostat = { tool = "hemostat", tool_speed = 1, surgical = true },
    cautery = { tool = "cautery", tool_speed = 1, surgical = true },
    suture = { tool = "suture", tool_speed = 1, surgical = true },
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
    bone_gel = { tool = "bonegel", tool_speed = 1, surgical = true },
    shard = { force = 5, sharp = "edged" },
    wirecutters = { tool = "cutters" },
    screwdriver = { tool = "screwdriver", sharp = "pointy" },
    crowbar = { tool = "crowbar" },
    welder = { tool = "welder" },
    wrench = { tool = "wrench" },
    multitool = { tool = "multitool" },
    cable_coil = { item = "cable_coil" },
    mop = { force = 8 },
    syringe = { sharp = "pointy" },
    defib = { force = 5 },
}
for _, entry in TOOLS do
    table.freeze(entry)
end
table.freeze(TOOLS)

local TORSO_LIMB_ZONES: { string } = { "chest", "pelvis", "l_arm", "r_arm", "l_leg", "r_leg" }
table.freeze(TORSO_LIMB_ZONES)
local TORSO_LIMB_SET: { [string]: boolean } = {
    chest = true,
    pelvis = true,
    l_arm = true,
    r_arm = true,
    l_leg = true,
    r_leg = true,
}
table.freeze(TORSO_LIMB_SET)
local CHEST_ARM_ZONES: { string } = { "chest", "l_arm", "r_arm" }
table.freeze(CHEST_ARM_ZONES)
local CHEST_ARM_SET: { [string]: boolean } = {
    chest = true,
    l_arm = true,
    r_arm = true,
}
table.freeze(CHEST_ARM_SET)
local CHEST_PELVIS_ARM_ZONES: { string } = { "chest", "pelvis", "l_arm", "r_arm" }
table.freeze(CHEST_PELVIS_ARM_ZONES)
local CHEST_PELVIS_ARM_SET: { [string]: boolean } = {
    chest = true,
    pelvis = true,
    l_arm = true,
    r_arm = true,
}
table.freeze(CHEST_PELVIS_ARM_SET)
local HEAD_ZONES: { string } = { "head" }
table.freeze(HEAD_ZONES)
local HEAD_SET: { [string]: boolean } = { head = true }
table.freeze(HEAD_SET)

local CLOTHING_COVERS: { [string]: { [string]: boolean } } = {
    uniform_cap = TORSO_LIMB_SET,
    uniform_chemist = TORSO_LIMB_SET,
    uniform_eng = TORSO_LIMB_SET,
    uniform_gray = TORSO_LIMB_SET,
    uniform_med = TORSO_LIMB_SET,
    uniform_research_director = TORSO_LIMB_SET,
    uniform_scientist = TORSO_LIMB_SET,
    uniform_sec = TORSO_LIMB_SET,
    eva_suit = TORSO_LIMB_SET,
    hea_suit = TORSO_LIMB_SET,
    labcoat_research_director = CHEST_PELVIS_ARM_SET,
    labcoat_scientist = CHEST_ARM_SET,
    hea_helmet = HEAD_SET,
}
table.freeze(CLOTHING_COVERS)

local CLOTHING_COVER_LISTS: { [string]: { string } } = {
    uniform_cap = TORSO_LIMB_ZONES,
    uniform_chemist = TORSO_LIMB_ZONES,
    uniform_eng = TORSO_LIMB_ZONES,
    uniform_gray = TORSO_LIMB_ZONES,
    uniform_med = TORSO_LIMB_ZONES,
    uniform_research_director = TORSO_LIMB_ZONES,
    uniform_scientist = TORSO_LIMB_ZONES,
    uniform_sec = TORSO_LIMB_ZONES,
    eva_suit = TORSO_LIMB_ZONES,
    hea_suit = TORSO_LIMB_ZONES,
    labcoat_research_director = CHEST_PELVIS_ARM_ZONES,
    labcoat_scientist = CHEST_ARM_ZONES,
    hea_helmet = HEAD_ZONES,
}
table.freeze(CLOTHING_COVER_LISTS)

local THICK_CHEST_COVERS: { [string]: boolean } = {
    eva_suit = true,
    hea_suit = true,
}
table.freeze(THICK_CHEST_COVERS)

-- tg _operation.dm:786-800: a rack is no table, so it counts as bare deck.
local SURFACE_MODS: { [string]: number } = {
    optable = 1.0,
    table = 1.25,
    reinforced_table = 1.25,
    wood_table = 1.25,
}
table.freeze(SURFACE_MODS)

local LIMB_PROTOS: { [string]: types.LimbProtoSpec } = {
    human_head = { zone = "head", robotic = false },
    human_pelvis = { zone = "pelvis", robotic = false },
    human_l_arm = { zone = "l_arm", robotic = false },
    human_r_arm = { zone = "r_arm", robotic = false },
    human_l_leg = { zone = "l_leg", robotic = false },
    human_r_leg = { zone = "r_leg", robotic = false },
    android_head = { zone = "head", robotic = true },
    android_pelvis = { zone = "pelvis", robotic = true },
    android_l_arm = { zone = "l_arm", robotic = true },
    android_r_arm = { zone = "r_arm", robotic = true },
    android_l_leg = { zone = "l_leg", robotic = true },
    android_r_leg = { zone = "r_leg", robotic = true },
}
for _, entry in LIMB_PROTOS do
    table.freeze(entry)
end
table.freeze(LIMB_PROTOS)

function tools.props(proto: string?): types.ToolProps?
    return if proto ~= nil then TOOLS[proto] else nil
end

function tools.limb_spec(proto: string?): types.LimbProtoSpec?
    return if proto ~= nil then LIMB_PROTOS[proto] else nil
end

function tools.clothing_covers(): { [string]: { string } }
    return CLOTHING_COVER_LISTS
end

type ActiveInventory = { InventoryItem } & { active_hand: number }

function tools.active_held(actor: Handle): Handle?
    local listing = sim.inventory(actor, { nested = false }) :: ActiveInventory
    if listing == nil then
        return nil
    end
    local seat = types.HAND_SEATS[listing.active_hand + 1]
    if seat == nil then
        return nil
    end
    return sim.seat.contents(actor, seat)[1]
end

function tools.is_hot(item: Handle): boolean
    if item.state == "lit" then
        return true
    end
    local matter = sim.matter_read(item)
    return matter ~= nil and matter.moles > 0 and matter.temp_k >= IMPLEMENT_HOT_AT_K
end

function tools.make_implement_context(
    item: Handle?,
    held_organ_checked: boolean,
    is_organ: boolean
): ImplementContext
    local proto = if item ~= nil then item.prototype else nil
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

function tools.implement_mult_ctx(op: types.Operation, ctx: ImplementContext): number?
    local item = ctx.item
    local proto = ctx.proto
    local props = ctx.props
    for _, spec in op.implements do
        if spec.hand then
            if item == nil then
                return spec.mult
            end
            continue
        end
        if item == nil then
            continue
        end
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
                or (spec.forbid_tool ~= nil and props.tool == spec.forbid_tool)
                or (spec.force_min ~= nil and force < spec.force_min)
            then
                matched = false
            end
        elseif spec.limb then
            if proto == nil or LIMB_PROTOS[proto] == nil then
                matched = false
            end
        elseif spec.organ then
            if not ctx.organ_checked then
                ctx.organ_checked = true
                ctx.is_organ = sim.organ(item) ~= nil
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
                ctx.hot = tools.is_hot(item)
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

function tools.implement_mult(op: types.Operation, item: Handle?): number?
    return tools.implement_mult_ctx(op, tools.make_implement_context(item, false, false))
end

function tools.is_covered(patient: Handle, zone: string): boolean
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

function tools.is_chest_thick_covered(patient: Handle): boolean
    local listing = sim.inventory(patient, { nested = false })
    for i = 1, #listing do
        local row = listing[i]
        if row.location.kind == "worn" then
            local proto = row.item.prototype
            if proto ~= nil and THICK_CHEST_COVERS[proto] then
                return true
            end
        end
    end
    return false
end

function tools.location_mod(patient: Handle): number
    local tile = patient.tile
    if tile == nil then
        return BARE_SURFACE_MOD
    end
    local best = BARE_SURFACE_MOD
    local surfaces = sim.query.things({
        center = tile,
        shape = { circle = { radius = 0 } },
        filter = { placement = "placed", kind = "structure" },
    })
    for _, entity in surfaces.rows do
        local proto = entity.prototype
        local mod = if proto ~= nil then SURFACE_MODS[proto] else nil
        if mod ~= nil and mod < best then
            best = mod
        end
    end
    return best
end

local LYING: action_rules.Selector = action_rules.fact("target.lying", true)
local ROBOTIC_BODY: action_rules.Selector = action_rules.fact("target.tag", "lunatic/tfs:silicon")
local ORGANIC_BODY: action_rules.Selector = { ["not"] = ROBOTIC_BODY }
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

function tools.tool_actions(proto_id: string): { action_rules.Action }
    if proto_id == "scalpel" then
        return {
            surgical_action("incise_skin", { all = { LYING, ORGANIC_BODY, no_flag("skin_cut"), no_flag("skin_open") } }),
            surgical_action("unscrew_shell", { all = { LYING, ROBOTIC_BODY, no_flag("skin_cut"), no_flag("skin_open") } }),
            surgical_action("screw_shell", { all = { LYING, ROBOTIC_BODY, { any = { has_flag("skin_cut"), has_flag("skin_open") } } } }),
            surgical_action("incise_organs", { all = { LYING, ORGANIC_BODY, has_flag("skin_open"), no_flag("organs_cut") } }),
            surgical_action("operate_organs", { all = { LYING, ORGANIC_BODY, has_flag("skin_open"), has_flag("organs_cut") } }),
            surgical_action("amputate_limb", { all = { LYING, ORGANIC_BODY, has_flag("skin_open"), has_flag("bone_sawed"), no_flag("vessels_unclamped") } }),
            surgical_action("disassemble", { all = { LYING, ROBOTIC_BODY, has_flag("skin_open") } }),
        }
    elseif proto_id == "retractor" then
        return {
            surgical_action("retract_skin", { all = { LYING, has_flag("skin_cut") } }),
        }
    elseif proto_id == "hemostat" then
        return {
            surgical_action("tend_wounds", { all = { LYING, ORGANIC_BODY, { any = { has_flag("skin_cut"), has_flag("skin_open") } } } }),
            surgical_action("clamp_bleeders", { all = { LYING, ORGANIC_BODY, has_flag("skin_open"), has_flag("vessels_unclamped") } }),
            surgical_action("unclamp_bleeders", { all = { LYING, ORGANIC_BODY, has_flag("skin_open"), has_flag("vessels_clamped") } }),
            surgical_action("operate_organs", { all = { LYING, has_flag("skin_open"), { any = { has_flag("organs_cut"), has_flag("bone_sawed"), no_flag("vessels_unclamped") } } } }),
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
            surgical_action("saw_bone", { all = { LYING, ORGANIC_BODY, has_flag("skin_open"), no_flag("bone_sawed"), no_flag("bone_drilled") } }),
            surgical_action("amputate_limb", { all = { LYING, ORGANIC_BODY, has_flag("skin_open"), has_flag("bone_sawed"), no_flag("vessels_unclamped") } }),
            surgical_action("disassemble", { all = { LYING, ROBOTIC_BODY, has_flag("skin_open") } }),
        }
    elseif proto_id == "bone_gel" then
        return {
            surgical_action("fix_bone", { all = { LYING, has_flag("skin_open"), { any = { has_flag("bone_drilled"), has_flag("bone_sawed") } } } }),
        }
    end
    return {}
end

return tools
