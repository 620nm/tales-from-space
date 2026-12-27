-- The wrench's bolt-down and bolt-up transitions for a structure that sits
-- `displaced` (loose) or `anchored` (fastened).
export type Words = { start: string?, done: string }
export type Spec = {
    sound: string,
    secs: number?,
    over: string?,
    anchor: Words?,
    unanchor: Words,
}

local action_rules = require("@lib/action_rules")
local ui_label = require("@lib/ui_label")
local anchorable = {}

-- Roofing takes no fastening until a station base is laid over it
-- (docs/turfs/roofing.md).
local BARE_ROOFING: action_rules.Refusal = {
    when = {
        all = {
            action_rules.fact("target.has_component", "roof_membrane"),
            { ["not"] = action_rules.fact("target.has_component", "station_base") },
        },
    },
    label = ui_label.pack("lunatic/tfs:lib.anchorable.bare_roofing"),
}

-- Loose to fastened; `over` names the tile feature it must sit on.
function anchorable.anchor(spec: Spec): { [string]: any }
    local anchor = assert(spec.anchor, "anchorable.anchor wants anchor words")
    return {
        sound = spec.sound,
        at = "displaced",
        tool = "wrench",
        hint = { id = "anchor", label = ui_label.pack("lunatic/tfs:ui.affordance.anchor") },
        over = spec.over,
        refuse = { BARE_ROOFING },
        secs = spec.secs,
        to = "anchored",
        start = anchor.start,
        done = anchor.done,
    }
end

-- Fastened to loose, or (`leaves`) to the structure it unfolds into.
function anchorable.unanchor(spec: Spec, leaves: string?): { [string]: any }
    return {
        sound = spec.sound,
        at = "anchored",
        tool = "wrench",
        hint = { id = "unanchor", label = ui_label.pack("lunatic/tfs:ui.affordance.unanchor") },
        secs = spec.secs,
        to = if leaves == nil then "displaced" else nil,
        gone = if leaves ~= nil then true else nil,
        leaves = leaves,
        start = spec.unanchor.start,
        done = spec.unanchor.done,
    }
end

-- Both rows, anchor first.
function anchorable.pair(spec: Spec): ({ [string]: any }, { [string]: any })
    return anchorable.anchor(spec), anchorable.unanchor(spec)
end

return anchorable
