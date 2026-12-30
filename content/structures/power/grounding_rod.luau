-- High-voltage grounding rod: attracts and safely dissipates nearby electrical
-- arcs when bolted to the deck.
-- Mirrors tgstation code/modules/power/tesla/coil.dm:114-166.
local action_rules = require("@lib/action_rules")
local ui_label = require("@lib/ui_label")

-- Roofing takes no fastening until a station base is laid over it
-- (`content/lib/anchorable.luau`).
local BARE_ROOFING: action_rules.Refusal = {
    when = {
        all = {
            action_rules.fact("target.has_component", "roof_membrane"),
            { ["not"] = action_rules.fact("target.has_component", "station_base") },
        },
    },
    label = ui_label.pack("lunatic/tfs:lib.anchorable.bare_roofing"),
}

return {
    id = "grounding_rod",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.grounding_rod.name",
    name = "grounding rod",
    sprite = "grounding_rod_unanchored",
    occupancy = { "machine" },
    category = "power",
    script = "grounding_rod",
    tags = { "lunatic/tfs:arc_attractor" },
    examine = {
        flavor = "Keeps an area from being fried by stray electrical arcs.",
    },
    structural_response = {
        capacity = 120,
        impact = 1,
        absorb = 8,
    },
    states = { "unanchored", "anchored" },
    palette_states = { "unanchored", "anchored" },
    loose = { "unanchored" },
    state_sprites = {
        unanchored = "grounding_rod_unanchored",
        anchored = "grounding_rod_anchored",
    },
    scripted_states = { "unanchored", "anchored" },
    transitions = {
        {
            sound = "ratchet",
            at = "unanchored",
            tool = "wrench",
            hint = { id = "anchor", label = ui_label.pack("lunatic/tfs:ui.affordance.anchor") },
            refuse = { BARE_ROOFING },
            secs = 1.0,
            to = "anchored",
            start = "lunatic/tfs:entity.grounding_rod.anchor.start",
            done = "lunatic/tfs:entity.grounding_rod.anchor.done",
        },
        {
            sound = "ratchet",
            at = "anchored",
            tool = "wrench",
            hint = { id = "unanchor", label = ui_label.pack("lunatic/tfs:ui.affordance.unanchor") },
            secs = 1.0,
            to = "unanchored",
            start = "lunatic/tfs:entity.grounding_rod.unanchor.start",
            done = "lunatic/tfs:entity.grounding_rod.unanchor.done",
        },
    },
}
