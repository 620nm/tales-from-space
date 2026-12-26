-- Shared types and frozen constants for the modular surgery library.
local types = {}

export type ToolProps = {
    tool: string?,
    item: string?,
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
    forbid_tool: string?,
    force_min: number?,
    heat: boolean?,
    organ: boolean?,
    limb: boolean?,
    hand: boolean?,
    mult: number,
}

export type LimbProtoSpec = {
    zone: string,
    robotic: boolean,
}

export type Operation = {
    id: string,
    recommended_tool: string,
    part_any: { string }?,
    part_none: { string }?,
    target_zone: string?,
    non_chest: boolean?,
    requires_head_bone_sawed: boolean?,
    requires: { string }?,
    any: { string }?,
    blocked: { string }?,
    sets: { string }?,
    clears: { string }?,
    damage: { [string]: number }?,
    no_damage_tools: { string }?,
    heal: { [string]: number }?,
    heal_if: string?,
    tend: ("brute" | "burn")?,
    tend_flat: number?,
    tend_mult: number?,
    looping: boolean?,
    organ: ("insert" | "remove" | "repair")?,
    organ_tag: string?,
    organ_any: { string }?,
    organ_none: { string }?,
    organ_repeatable: boolean?,
    organ_heal_to: number?,
    organ_heal_delta: number?,
    organ_fail_fraction: number?,
    organ_fail_bleed_stacks: number?,
    organ_fail_brain_damage: number?,
    limb: ("amputate" | "attach")?,
    revival: ("organic" | "mechanic")?,
    preop_sound: string?,
    preop_sound_by_tool: { [string]: string }?,
    success_sound: string?,
    failure_sound: string?,
    pain_key: string?,
    time: number,
    lying: boolean?,
    self_only: boolean?,
    self_operable: boolean?,
    ignore_clothes: boolean?,
    dead_only: boolean?,
    implements: { ImplementSpec },
}

export type Candidate = {
    id: string,
    op: Operation,
    tool_mult: number,
    socket: string?,
    organ_name: string?,
}

export type ConsoleOp = {
    id: string,
    recommended_tool: string,
    part_any: { string }?,
    part_none: { string }?,
    target_zone: string?,
    non_chest: boolean?,
    requires_head_bone_sawed: boolean?,
    missing_part: boolean?,
    needs_damage: ("brute" | "burn")?,
    requires: { string }?,
    any: { string }?,
    blocked: { string }?,
    ignore_clothes: boolean,
    self_only: boolean,
    dead_only: boolean,
    organ: ("insert" | "remove" | "repair")?,
    organ_tag: string?,
    organ_any: { string }?,
    organ_none: { string }?,
    limb: ("amputate" | "attach")?,
    revival: ("organic" | "mechanic")?,
}

local function freeze_once<T>(tbl: T): ()
    if not table.isfrozen(tbl) then
        table.freeze(tbl)
    end
end

function types.freeze_operations(ops: { Operation }): ()
    for _, op in ops do
        if op.part_any ~= nil then
            freeze_once(op.part_any)
        end
        if op.part_none ~= nil then
            freeze_once(op.part_none)
        end
        if op.requires ~= nil then
            freeze_once(op.requires)
        end
        if op.any ~= nil then
            freeze_once(op.any)
        end
        if op.blocked ~= nil then
            freeze_once(op.blocked)
        end
        if op.sets ~= nil then
            freeze_once(op.sets)
        end
        if op.clears ~= nil then
            freeze_once(op.clears)
        end
        if op.damage ~= nil then
            freeze_once(op.damage)
        end
        if op.no_damage_tools ~= nil then
            freeze_once(op.no_damage_tools)
        end
        if op.heal ~= nil then
            freeze_once(op.heal)
        end
        if op.organ_any ~= nil then
            freeze_once(op.organ_any)
        end
        if op.organ_none ~= nil then
            freeze_once(op.organ_none)
        end
        if op.preop_sound_by_tool ~= nil then
            freeze_once(op.preop_sound_by_tool)
        end
        for _, spec in op.implements do
            freeze_once(spec)
        end
        freeze_once(op.implements)
        freeze_once(op)
    end
    freeze_once(ops)
end

local all_flags: { string } = {
    "skin_cut",
    "skin_open",
    "vessels_unclamped",
    "vessels_clamped",
    "organs_cut",
    "bone_drilled",
    "bone_sawed",
}
table.freeze(all_flags)
types.ALL_SURGERY_FLAGS = all_flags

local hand_seats: { string } = { "left_grasper", "right_grasper" }
table.freeze(hand_seats)
types.HAND_SEATS = hand_seats

local default_zone_order: { string } = {
    "head",
    "chest",
    "pelvis",
    "l_arm",
    "r_arm",
    "l_leg",
    "r_leg",
}
table.freeze(default_zone_order)
types.DEFAULT_ZONE_ORDER = default_zone_order

return types
