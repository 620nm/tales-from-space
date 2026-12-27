-- The belt's on/off button: a wall button that starts its belt, whichever way
-- it last ran, and stops it (lib/process/belt_controls.luau). It is built and
-- taken down as the airlock's button is.
local assembly = require("@lib/assembly")
local belt = require("@lib/process/belt")
local belt_controls = require("@lib/process/belt_controls")
local ui_label = require("@lib/ui_label")

local function faces(sprite: string): { [string]: string }
    return {
        north = sprite .. "_n",
        south = sprite .. "_s",
        east = sprite .. "_e",
        west = sprite .. "_w",
    }
end

return {
    id = "belt_button",
    occupancy = {},
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.belt_button.name",
    name = "conveyor button",
    sprite = "airlock_button_off",
    mount = true,
    script = "belt_button",
    states = belt_controls.STATES,
    scripted_states = belt_controls.STATES,
    state_sprites = {
        [belt.STOPPED] = "airlock_button_off",
        [belt.FORWARD] = "airlock_button_active",
        [belt.REVERSE] = "airlock_button_active",
    },
    facing_sprites = {
        [belt.STOPPED] = faces("airlock_button_off"),
        [belt.FORWARD] = faces("airlock_button_active"),
        [belt.REVERSE] = faces("airlock_button_active"),
    },
    link = belt_controls.link(),
    examine = {
        flavor = "A wall button for a conveyor belt. A multitool chooses the belt it works.",
    },
    actions = belt_controls.actions(false),
    build = {
        sound = "smash",
        on = { "component:wall", "component:reinforced_wall" },
        with = { belt_button_fitting = 1 },
        secs = 2.0,
        start = "lunatic/tfs:entity.airlock_button.build.start",
        done = "lunatic/tfs:entity.airlock_button.build.done",
    },
    transitions = {
        {
            sound = "smash",
            tool = "screwdriver",
            hint = assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.deconstruct")),
            secs = 2.0,
            gone = true,
            yields = { belt_button_fitting = 1 },
            start = "lunatic/tfs:entity.airlock_button.remove.start",
            done = "lunatic/tfs:entity.airlock_button.remove.done",
        },
    },
}
