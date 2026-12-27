-- The belt's three-way lever, tg /obj/machinery/conveyor_switch
-- (code/modules/recycling/conveyor.dm:414-601): a click runs the belt, a right
-- click runs it backwards, and either stops one that is moving. A multitool's
-- right click steps the pace, a screwdriver makes the lever one-way and a
-- crowbar lifts it off the deck (lib/process/belt_controls.luau).
local assembly = require("@lib/assembly")
local belt = require("@lib/process/belt")
local belt_controls = require("@lib/process/belt_controls")
local ui_label = require("@lib/ui_label")

return {
    id = "belt_lever",
    occupancy = {},
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.belt_lever.name",
    name = "conveyor lever",
    sprite = "belt_lever_stopped",
    script = "belt_lever",
    states = belt_controls.STATES,
    scripted_states = belt_controls.STATES,
    state_sprites = {
        [belt.STOPPED] = "belt_lever_stopped",
        [belt.FORWARD] = "belt_lever_forward",
        [belt.REVERSE] = "belt_lever_reverse",
    },
    placement = {
        one_way = {
            field = belt_controls.ONE_WAY_FIELD,
            kind = "flag",
            default = false,
            label = "lunatic/tfs:editor.belt.one_way",
        },
    },
    link = belt_controls.link(),
    examine = {
        flavor = "A floor lever for a conveyor belt. A multitool chooses the belt it works, and with a right click the pace.",
    },
    gestures = { "secondary" },
    interaction_labels = {
        secondary = {
            label = "lunatic/tfs:ui.affordance.reverse_belt",
            states = {
                [belt.FORWARD] = "lunatic/tfs:ui.affordance.stop_belt",
                [belt.REVERSE] = "lunatic/tfs:ui.affordance.stop_belt",
            },
        },
    },
    actions = belt_controls.actions(true),
    build = {
        sound = "smash",
        on = { "component:station_base" },
        with = { belt_lever_fitting = 1 },
        secs = 0.0,
        done = "lunatic/tfs:entity.belt_lever.build.done",
    },
    transitions = {
        {
            sound = "crowbar",
            tool = "crowbar",
            hint = assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.deconstruct")),
            gone = true,
            yields = { belt_lever_fitting = 1 },
            done = "lunatic/tfs:entity.belt_lever.remove.done",
        },
    },
}
