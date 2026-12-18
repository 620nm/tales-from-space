-- Shared construction transition builders for full-tile glazing panes
-- (`window_pane`, `reinforced_window_pane`, `lead_window_pane`,
-- `reinforced_lead_window_pane`) and their disassembly frames.
local ui_label = require("@lib/ui_label")
local welding = require("@lib/welding")

export type TransitionRow = { [string]: any }

export type PlainUnsealedSpec = {
    component: string,
    yields_item: string,
    reseal_start: string,
    reseal_done: string,
    pry_start: string,
    pry_done: string,
}

export type ReinforcedFrameSpec = {
    component: string,
    yields_item: string,
    repair_hint_id: string,
    repair_hint_label: string,
    repair_done: string,
}

local window_ladders = {}

window_ladders.PLAIN_STATES = table.freeze({ "unsealed" })
window_ladders.REINFORCED_STATES = table.freeze({ "heated", "unscrewed", "popped", "cut" })

-- Every reinforced disassembly rung wears the same pane picture so partial
-- disassembly is not visible from across the room.
function window_ladders.reinforced_state_sprites(sprite: string): { [string]: string }
    return {
        heated = sprite,
        unscrewed = sprite,
        popped = sprite,
        cut = sprite,
    }
end

-- Plain pane turf entry: screwdriver unseals the component into its placed frame.
function window_ladders.plain_pane_transitions(
    leaves_id: string,
    start_line: string,
    done_line: string
): { TransitionRow }
    return {
        {
            sound = "smash",
            tool = "screwdriver",
            secs = 4.0,
            into = "remove_component",
            leaves = leaves_id,
            start = start_line,
            done = done_line,
        },
    }
end

-- Reinforced pane turf entry: lit welder opens rung 1 of tg's five-tool ladder.
function window_ladders.reinforced_pane_transitions(leaves_id: string): { TransitionRow }
    return {
        {
            sound = "smash",
            tool = "welder",
            secs = 15.0,
            fuel = 0.45,
            hint = {
                requirement = welding.LIT,
                id = "heat_reinforced_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.heat_reinforced_glass"),
            },
            into = "remove_component",
            leaves = leaves_id,
            start = "You start heating the security screws.",
            done = "The security screws glow white hot.",
        },
    }
end

-- Plain unsealed frame: screwdriver restores the turf component; crowbar recovers 2 sheets.
function window_ladders.plain_unsealed_transitions(spec: PlainUnsealedSpec): { TransitionRow }
    return {
        {
            sound = "smash",
            at = "unsealed",
            tool = "screwdriver",
            secs = 4.0,
            into = "add_component:" .. spec.component,
            start = spec.reseal_start,
            done = spec.reseal_done,
        },
        {
            sound = "smash",
            at = "unsealed",
            tool = "crowbar",
            secs = 10.0,
            yields = { [spec.yields_item] = 2 },
            gone = true,
            start = spec.pry_start,
            done = spec.pry_done,
        },
    }
end

-- Reinforced disassembly frame: tg's five-tool disassembly and four-tool repair
-- ladder (window.dm `*_act_secondary` chain). Finishing recovers 2 sheets over
-- the retained `grille` component; welding at `heated` restores the turf pane.
function window_ladders.reinforced_frame_transitions(spec: ReinforcedFrameSpec): { TransitionRow }
    return {
        {
            sound = "smash",
            at = "heated",
            tool = "screwdriver",
            secs = 5.0,
            hint = {
                id = "remove_reinforced_glass_screws",
                label = ui_label.pack("lunatic/tfs:ui.affordance.remove_reinforced_glass_screws"),
            },
            to = "unscrewed",
            start = "You dig into the heated screws.",
            done = "The screws come out, and a gap opens around the pane.",
        },
        {
            sound = "smash",
            at = "unscrewed",
            tool = "crowbar",
            secs = 4.0,
            hint = {
                id = "pry_reinforced_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.pry_reinforced_glass"),
            },
            to = "popped",
            start = "You wedge the crowbar into the gap and pry.",
            done = "The panel pops out, exposing thin metal bars.",
        },
        {
            sound = "smash",
            at = "popped",
            tool = "cutters",
            secs = 2.0,
            hint = {
                id = "cut_reinforced_glass_bars",
                label = ui_label.pack("lunatic/tfs:ui.affordance.cut_reinforced_glass_bars"),
            },
            to = "cut",
            start = "You start cutting the exposed bars.",
            done = "The panel falls away, exposing the frame bolts.",
        },
        {
            sound = "smash",
            at = "cut",
            tool = "wrench",
            secs = 4.0,
            hint = {
                id = "unbolt_reinforced_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.unbolt_reinforced_glass"),
            },
            yields = { [spec.yields_item] = 2 },
            gone = true,
            start = "You start unfastening the frame bolts.",
            done = "The bolts back out and the pane comes loose.",
        },
        -- Reversible intermediate rungs; salvage remains conserved.
        {
            sound = "smash",
            at = "heated",
            tool = "welder",
            secs = 15.0,
            fuel = 0.45,
            hint = {
                requirement = welding.LIT,
                id = spec.repair_hint_id,
                label = ui_label.pack(spec.repair_hint_label),
            },
            into = "add_component:" .. spec.component,
            start = "You start securing the heated security screws.",
            done = spec.repair_done,
        },
        {
            sound = "smash",
            at = "unscrewed",
            tool = "screwdriver",
            secs = 5.0,
            hint = {
                id = "replace_reinforced_glass_screws",
                label = ui_label.pack("lunatic/tfs:ui.affordance.replace_reinforced_glass_screws"),
            },
            to = "heated",
            start = "You start replacing the security screws.",
            done = "The screws hold the pane in place again.",
        },
        {
            sound = "smash",
            at = "popped",
            tool = "crowbar",
            secs = 4.0,
            hint = {
                id = "reseat_reinforced_glass",
                label = ui_label.pack("lunatic/tfs:ui.affordance.reseat_reinforced_glass"),
            },
            to = "unscrewed",
            start = "You start levering the panel back into the frame.",
            done = "The panel sits in the frame again.",
        },
        {
            sound = "smash",
            at = "cut",
            tool = "welder",
            secs = 2.0,
            fuel = 0.3,
            hint = {
                requirement = welding.LIT,
                id = "weld_reinforced_glass_bars",
                label = ui_label.pack("lunatic/tfs:ui.affordance.weld_reinforced_glass_bars"),
            },
            to = "popped",
            start = "You start welding the security bars back together.",
            done = "The security bars hold the panel again.",
        },
    }
end

return window_ladders
