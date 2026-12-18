local anchorable = require("@lib/anchorable")
local phase_flush_policy = require("@lib/matter/phase_flush_policy")
local vessel_panel = require("@lib/vessel_panel")

local wrench_anchor, wrench_unanchor = anchorable.pair({
    sound = "smash",
    over = "fitting",
    anchor = { done = "lunatic/tfs:structures.dewar.fasten" },
    unanchor = { done = "lunatic/tfs:structures.dewar.unfasten" },
})

-- A portable vacuum-jacketed liquid dewar (assets/sprites/95-process-machines.ron).
-- Fastened to a connector port, it equalizes condensed liquid with the pipe
-- conduit while keeping its gas headspace isolated; loose, its valve drains
-- liquid volumetrically onto the room tile while its relief valve vents
-- boil-off vapor above 1200 kPa.
return {
    id = "dewar",
    entity_class = "installed",
    visual_layer = "large_object",
    name_label = "lunatic/tfs:entity.dewar.name",
    name = "liquid dewar",
    sprite = "dewar",
    script = "dewar",
    properties = vessel_panel.canister_properties(true),
    actions = phase_flush_policy.append_actions(
        { vessel_panel.open_action() },
        phase_flush_policy.container_actions(
            phase_flush_policy.refuse_broken("lunatic/tfs:structures.dewar.broken_refusal")
        )
    ),
    sounds = { open = "hiss", toggle = "click" },
    fixture = "Canister",
    examine = {
        flavor = "A vacuum-jacketed brass-collared vessel built to hold and meter cryogenic or bulk liquids.",
    },
    canister = {
        phases = { "liquid" },
        volume_l = 1000.0,
        rated_kpa = 2500.0,
        rate_lps = 10.0,
        max_rate_lps = 50.0,
        rate_step_lps = 1.0,
        relief_kpa = 1200.0,
        relief_rate_lps = 20.0,
        gauge = {
            mode = "sprite",
            below_sprite = "dewar_g0",
            below_band = "empty",
            bands = {
                { at = 1e-6, sprite = "dewar_g0", band = "nearly_empty" },
                { at = 0.10, sprite = "dewar_g1", band = "low" },
                { at = 0.40, sprite = "dewar_g2", band = "holding" },
                { at = 0.75, sprite = "dewar", band = "full" },
            },
        },
    },
    occupancy = { "structure" },
    state_occupancy = { broken = {} },
    motion_response = {
        mass = 50.0,
        restitution = 0.1,
        friction = 0.8,
        half_extent = 0.45,
        public_contacts = true,
    },
    states = { "anchored", "displaced", "broken" },
    loose = { "displaced", "broken" },
    state_sprites = {
        anchored = "dewar_connected",
        displaced = "dewar",
        broken = "dewar_broken",
    },
    failure = {
        integrity = 250,
        break_at = 0.4,
        limit_kpa = 3000,
        jitter = 0.0,
        damage_min = 10,
        damage_max = 60,
        on_break = "dump",
        broken_state = "broken",
        sound = "spray",
        message = "lunatic/tfs:structures.dewar.split",
    },
    gestures = { "secondary" },
    interaction_labels = {
        secondary = { label = "lunatic/tfs:action.dewar.pour_in" },
    },
    transitions = {
        wrench_unanchor,
        wrench_anchor,
    },
}
