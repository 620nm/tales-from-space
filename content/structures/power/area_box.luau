-- The area box with its cover open: what an area control board makes of a
-- wall frame, and what a finished box is while its parts are changed
-- (lib/power/area_box.luau). It feeds nothing and is on no network.
--
-- The card and the battery go in and come out by hand, and a crowbar closes
-- the cover over them. A screwdriver takes the board out from behind, tg's
-- unfastened board (apc_tool_act.dm:306-311), and leaves the frame on its
-- wall: the board and the cable the frame and the board took come back in
-- one pile, and whatever was still fitted comes to hand or falls with them. The
-- box's files go with the box: the next one built starts on stock programs.
local area_box = require("@lib/power/area_box")
local assembly = require("@lib/assembly")
local requirement_words = require("@lib/access/requirement_words")
local ui_label = require("@lib/ui_label")

local function faces(sprite: string): { [string]: string }
    return {
        north = sprite .. "_n",
        south = sprite .. "_s",
        east = sprite .. "_e",
        west = sprite .. "_w",
    }
end

local FITTED = {
    any = {
        { fact = "held.tag", value = "network_card" },
        { fact = "held.tag", value = "power_cell" },
        { fact = "held.tag", value = "battery" },
    },
}

return {
    id = "area_box",
    occupancy = {},
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.area_box.name",
    name = "open area box",
    sprite = "wall_frame_boarded",
    category = "power",
    script = "area_box",
    mount = true,
    -- tg's `apc1` and `apc2`: open, without and with a cell
    -- (apc_appearance.dm:28).
    states = { "open", "powered" },
    scripted_states = { "open", "powered" },
    state_sprites = { powered = "area_box_powered" },
    facing_sprites = {
        open = faces("wall_frame_boarded"),
        powered = faces("area_box_powered"),
    },
    seats = area_box.seats(),
    -- Held for the box it closes into; nothing here runs them or shows them.
    files = area_box.files(),
    program_slots = { "controller", "power" },
    placement = area_box.placement(requirement_words.WORDS, { "", "ignore", "input", "output", "bidirectional" }),
    actions = {
        {
            id = "close_cover",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.close_cover",
            held = { fact = "held.proto", value = "crowbar" },
            uses_held = true,
            suggest = true,
            suggest_implement = { item = "crowbar" },
        },
        {
            id = "fit_part",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.fit_part",
            held = FITTED,
            uses_held = true,
            suggest = true,
            suggest_implement = { item = "battery" },
        },
        {
            id = "take_part",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.take_part",
            held = { fact = "held.present", value = "false" },
        },
    },
    transitions = {
        {
            sound = "smash",
            tool = "screwdriver",
            hint = assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.remove_board")),
            secs = 4.0,
            gone = true,
            leaves = "wall_frame",
            yields = { ["machine_board.area_control"] = 1, cable_coil = 6 },
            start = "lunatic/tfs:entity.area_box.unfasten_start",
            done = "lunatic/tfs:entity.area_box.unfasten_done",
        },
    },
    examine = {
        flavor = "A wall box with its cover hanging open. There is a socket "
            .. "for a network card and a bay for a battery.",
    },
}
