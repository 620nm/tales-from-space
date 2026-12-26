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
    name: string,
    recommended_tool: string,
    part_robotic: boolean?,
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
    heal: { [string]: number }?,
    heal_if: string?,
    tend: ("brute" | "burn")?,
    tend_flat: number?,
    tend_mult: number?,
    looping: boolean?,
    organ: ("insert" | "remove" | "repair")?,
    organ_tag: string?,
    organ_robotic: boolean?,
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
    name: string,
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
}

local all_flags: { string } = {
    "skin_cut",
    "skin_open",
    "vessels_unclamped",
    "vessels_clamped",
    "organs_cut",
    "bone_drilled",
    "bone_sawed",
    "cavity_open",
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
