-- A wired matter conveyor drives the lockboxes on its west and east sides.
local assembly = require("@lib/assembly")
local buildables = require("@lib/vault/buildables")
local motion = require("@lib/vault/motion")

local states = table.clone(assembly.MACHINE_STATES)
local scripted = { "closed", "idle", "disconnected" }
local sprites: { [string]: string } = {
    closed = "matter_conveyor_off",
    panel_open = "matter_conveyor_off",
}
local plays: { [string]: { duration_s: number } } = {}
for phase, stroke in motion.STROKES do
    scripted[#scripted + 1] = phase
    plays[phase] = { duration_s = stroke.seconds }
end

local transitions = assembly.structure_disassembly({
    ["machine_board.matter_conveyor"] = 1,
    cable_coil = 5,
    belt_stack = 1,
})
-- The screwdriver can cut a play short. Only the tool can leave panel_open.
local ladder = table.clone(transitions)
table.sort(scripted)
for _, state in scripted do
    if state == "closed" then
        continue
    end
    states[#states + 1] = state
    sprites[state] = "matter_conveyor_" .. state
    for _, step in ladder do
        if step.at == "closed" then
            local copy = table.clone(step)
            copy.at = state
            transitions[#transitions + 1] = copy
        end
    end
end

return {
    id = "matter_conveyor",
    category = "fabrication",
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.matter_conveyor.name",
    name = "matter conveyor",
    sprite = "matter_conveyor_off",
    occupancy = { "machine" },
    seats = { parts = { layout = "list", cap = 3 } },
    parts = { seat = "parts", slots = { "laser", "capacitor", "servo" } },
    properties = {
        parts = { read = { "panel", "script" } },
        draw_w = { read = { "panel", "script" }, write = { "script" } },
    },
    corded = true,
    energy_network = "power",
    load_class = "equipment",
    draw_w = motion.IDLE_W,
    link = {
        device_link_interface = true,
        role = "endpoint",
        auto_join = "wire",
        class = "research",
    },
    script = "matter_conveyor",
    actions = buildables.actions("conveyor"),
    states = states,
    state_sprites = sprites,
    scripted_states = scripted,
    appearance = { layers = motion.JOINS },
    rig = { plays = plays },
    transitions = transitions,
}
