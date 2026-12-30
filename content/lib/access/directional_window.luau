-- Shared prototype builder for one-sided directional windows (`shape = "face"`):
-- plain and lead panes (two-step disassembly) and reinforced panes (tg's
-- five-tool disassembly and four-step repair ladder).
-- tg: code/game/objects/structures/window.dm:1-290,575-657;
--     code/game/objects/items/stacks/sheets/glass.dm:12,93,156.
local ui_label = require("@lib/ui_label")
local welding = require("@lib/welding")

local directional_window = {}

export type WindowGrade = "plain" | "reinforced"

export type DirectionalWindowSpec = {
    id: string,
    name: string,
    sprite: string,
    sheet: string,
    grade: WindowGrade,
    flavor: string,
    lead: boolean?,
}

type DirectionalSprites = {
    north: string,
    east: string,
    south: string,
    west: string,
}

type TransitionHint = {
    id: string,
    label: ui_label.PackLabel,
    requirement: ui_label.PackLabel?,
}

type WindowTransition = {
    sound: string,
    at: string,
    tool: string,
    secs: number,
    fuel: number?,
    hint: TransitionHint?,
    yields: { [string]: number }?,
    to: string?,
    gone: boolean?,
    start: string,
    done: string,
}

-- Timings from tg glass.dm:12,93,156 and window.dm:25,233,278,577-630.
local BUILD_SECONDS = 0.5
local PLAIN_UNSEAL_SECONDS = 3.0
local PLAIN_REMOVE_SECONDS = 10.0
local REINF_HEAT_SECONDS = 15.0
local REINF_HEAT_FUEL = 0.45
local REINF_UNSCREW_SECONDS = 5.0
local REINF_PRY_SECONDS = 4.0
local REINF_CUT_SECONDS = 2.0
local REINF_UNBOLT_SECONDS = 4.0
local REINF_WELD_BARS_SECONDS = 2.0
local REINF_WELD_BARS_FUEL = 0.3

local PLAIN_STATES: { read [number]: string } = table.freeze({ "glazed", "unsealed" })
local REINFORCED_STATES: { read [number]: string } = table.freeze({
    "reinforced",
    "heated",
    "unscrewed",
    "popped",
    "cut",
})

local function facing_sprites_for(
    states: { read [number]: string },
    stem: string
): { [string]: DirectionalSprites }
    local rows: { [string]: DirectionalSprites } = {}
    for _, state in states do
        rows[state] = {
            north = stem .. "_n",
            east = stem .. "_e",
            south = stem .. "_s",
            west = stem .. "_w",
        }
    end
    return rows
end

local function plain_transitions(sheet: string): { WindowTransition }
    return {
        {
            sound = "smash",
            at = "glazed",
            tool = "screwdriver",
            secs = PLAIN_UNSEAL_SECONDS,
            to = "unsealed",
            start = "lunatic/tfs:lib.directional_window.unseal_start",
            done = "lunatic/tfs:lib.directional_window.unseal_done",
        },
        {
            sound = "smash",
            at = "unsealed",
            tool = "screwdriver",
            secs = PLAIN_UNSEAL_SECONDS,
            to = "glazed",
            start = "lunatic/tfs:lib.directional_window.seal_start",
            done = "lunatic/tfs:lib.directional_window.seal_done",
        },
        {
            sound = "smash",
            at = "unsealed",
            tool = "crowbar",
            secs = PLAIN_REMOVE_SECONDS,
            yields = { [sheet] = 1 },
            gone = true,
            start = "lunatic/tfs:lib.directional_window.remove_start",
            done = "lunatic/tfs:lib.directional_window.remove_done",
        },
    }
end

local function reinforced_transitions(sheet: string, lead: boolean): { WindowTransition }
    local repair_id = if lead then "repair_reinforced_lead_glass" else "repair_reinforced_glass"
    local repair_label = if lead
        then "lunatic/tfs:ui.affordance.repair_reinforced_lead_glass"
        else "lunatic/tfs:ui.affordance.repair_reinforced_glass"
    local repair_done = if lead
        then "lunatic/tfs:lib.directional_window.reinf_repair_lead_done"
        else "lunatic/tfs:lib.directional_window.reinf_repair_done"

    return {
        {
            sound = "smash",
            at = "reinforced",
            tool = "welder",
            secs = REINF_HEAT_SECONDS,
            fuel = REINF_HEAT_FUEL,
            hint = {
                requirement = welding.LIT,
                id = "heat_reinforced_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.heat_reinforced_glass"),
            },
            to = "heated",
            start = "lunatic/tfs:lib.directional_window.reinf_heat_start",
            done = "lunatic/tfs:lib.directional_window.reinf_heat_done",
        },
        {
            sound = "smash",
            at = "heated",
            tool = "screwdriver",
            secs = REINF_UNSCREW_SECONDS,
            hint = {
                id = "remove_reinforced_glass_screws",
                label = ui_label.pack("lunatic/tfs:ui.affordance.remove_reinforced_glass_screws"),
            },
            to = "unscrewed",
            start = "lunatic/tfs:lib.directional_window.reinf_unscrew_start",
            done = "lunatic/tfs:lib.directional_window.reinf_unscrew_done",
        },
        {
            sound = "smash",
            at = "unscrewed",
            tool = "crowbar",
            secs = REINF_PRY_SECONDS,
            hint = {
                id = "pry_reinforced_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.pry_reinforced_glass"),
            },
            to = "popped",
            start = "lunatic/tfs:lib.directional_window.reinf_pry_start",
            done = "lunatic/tfs:lib.directional_window.reinf_pry_done",
        },
        {
            sound = "smash",
            at = "popped",
            tool = "cutters",
            secs = REINF_CUT_SECONDS,
            hint = {
                id = "cut_reinforced_glass_bars",
                label = ui_label.pack("lunatic/tfs:ui.affordance.cut_reinforced_glass_bars"),
            },
            to = "cut",
            start = "lunatic/tfs:lib.directional_window.reinf_cut_start",
            done = "lunatic/tfs:lib.directional_window.reinf_cut_done",
        },
        {
            sound = "smash",
            at = "cut",
            tool = "wrench",
            secs = REINF_UNBOLT_SECONDS,
            hint = {
                id = "unbolt_reinforced_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.unbolt_reinforced_glass"),
            },
            yields = { [sheet] = 1 },
            gone = true,
            start = "lunatic/tfs:lib.directional_window.reinf_unbolt_start",
            done = "lunatic/tfs:lib.directional_window.reinf_unbolt_done",
        },

        -- Reversible intermediate rungs; sheet count remains conserved.
        {
            sound = "smash",
            at = "heated",
            tool = "welder",
            secs = REINF_HEAT_SECONDS,
            fuel = REINF_HEAT_FUEL,
            hint = {
                requirement = welding.LIT,
                id = repair_id,
                label = ui_label.pack(repair_label),
            },
            to = "reinforced",
            start = "lunatic/tfs:lib.directional_window.reinf_repair_start",
            done = repair_done,
        },
        {
            sound = "smash",
            at = "unscrewed",
            tool = "screwdriver",
            secs = REINF_UNSCREW_SECONDS,
            hint = {
                id = "replace_reinforced_glass_screws",
                label = ui_label.pack("lunatic/tfs:ui.affordance.replace_reinforced_glass_screws"),
            },
            to = "heated",
            start = "lunatic/tfs:lib.directional_window.reinf_rescrew_start",
            done = "lunatic/tfs:lib.directional_window.reinf_rescrew_done",
        },
        {
            sound = "smash",
            at = "popped",
            tool = "crowbar",
            secs = REINF_PRY_SECONDS,
            hint = {
                id = "reseat_reinforced_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.reseat_reinforced_glass"),
            },
            to = "unscrewed",
            start = "lunatic/tfs:lib.directional_window.reinf_reseat_start",
            done = "lunatic/tfs:lib.directional_window.reinf_reseat_done",
        },
        {
            sound = "smash",
            at = "cut",
            tool = "welder",
            secs = REINF_WELD_BARS_SECONDS,
            fuel = REINF_WELD_BARS_FUEL,
            hint = {
                requirement = welding.LIT,
                id = "weld_reinforced_glass_bars",
                label = ui_label.pack("lunatic/tfs:ui.affordance.weld_reinforced_glass_bars"),
            },
            to = "popped",
            start = "lunatic/tfs:lib.directional_window.reinf_weld_bars_start",
            done = "lunatic/tfs:lib.directional_window.reinf_weld_bars_done",
        },
    }
end

function directional_window.create(spec: DirectionalWindowSpec): { [string]: unknown }
    local reinforced = spec.grade == "reinforced"
    local states: { string } = if reinforced
        then { "reinforced", "heated", "unscrewed", "popped", "cut" }
        else { "glazed", "unsealed" }
    local state_list = if reinforced then REINFORCED_STATES else PLAIN_STATES
    local palette_states = if reinforced then { "reinforced" } else { "glazed" }
    local transitions = if reinforced
        then reinforced_transitions(spec.sheet, spec.lead == true)
        else plain_transitions(spec.sheet)

    return {
        id = spec.id,
        entity_class = "installed",
        -- tg window.dm:6 `ABOVE_OBJ_LAYER` so the edge pane draws cleanly over tables and doors.
        visual_layer = "large_object",
        -- Foreground edges draw over same-tile standing mobs; north stays behind them.
        facing_visual_layers = { south = "above_mob", east = "above_mob", west = "above_mob" },
        name_label = "lunatic/tfs:entity." .. spec.id .. ".name",
        name = spec.name,
        sprite = spec.sprite .. "_s",
        shape = "face",
        facings = { "south", "west", "north", "east" },
        default_props = { dir = "south" },
        -- Passes sight and sound while blocking movement, gas, shots, sprays, blasts, and throws.
        layers = { south = { "glass", "window_face" } },
        -- tg window.dm:11,501-502,674-675: directional glass breaks before plain walls.
        structural_response = if reinforced
            then {
                capacity = 25,
                impact = 1,
                absorb = 14,
                thresholds = {
                    {
                        id = "shattered",
                        remaining = 0,
                        becomes = {
                            despawn = true,
                            drops = {
                                { prototype = "shard", quantity = 1 },
                                { prototype = "rod", quantity = 1 },
                            },
                        },
                    },
                },
            }
            else {
                capacity = 10,
                impact = 1,
                absorb = 6,
                thresholds = {
                    {
                        id = "shattered",
                        remaining = 0,
                        becomes = {
                            despawn = true,
                            drops = { { prototype = "shard", quantity = 1 } },
                        },
                    },
                },
            },
        states = states,
        -- Commissioned state only; disassembly rungs stay off the editor palette.
        palette_states = palette_states,
        facing_sprites = facing_sprites_for(state_list, spec.sprite),
        examine = {
            flavor = spec.flavor,
        },
        build = {
            sound = "smash",
            on = { "component:station_base" },
            with = { [spec.sheet] = 1 },
            secs = BUILD_SECONDS,
            start = "lunatic/tfs:lib.directional_window.build_start",
            done = "lunatic/tfs:lib.directional_window.build_done",
        },
        transitions = transitions,
    }
end

return directional_window
