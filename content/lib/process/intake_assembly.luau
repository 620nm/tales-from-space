-- The raised intake exposes its maintenance panel. Only the open panel
-- admits a crowbar, so a deployed intake keeps its frame.
local assembly = require("@lib/assembly")
local ui_label = require("@lib/ui_label")

local intake_assembly = {}

function intake_assembly.transitions(): { { [string]: any } }
    return {
        {
            at = "raised",
            tool = "screwdriver",
            to = "open",
            sound = "smash",
            hint = assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.open_panel")),
            done = "lunatic/tfs:lib.assembly.panel_opened",
        },
        {
            at = "open",
            tool = "screwdriver",
            to = "raised",
            sound = "smash",
            hint = assembly.next(ui_label.pack("lunatic/tfs:ui.affordance.close_panel")),
            done = "lunatic/tfs:lib.assembly.panel_closed",
        },
        {
            at = "open",
            tool = "crowbar",
            sound = "crowbar",
            hint = assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.deconstruct")),
            secs = 4.0,
            gone = true,
            leaves = "machine_frame",
            yields = {
                ["machine_board.intake"] = 1,
                cable_coil = 6, -- Five in the frame and one on the board.
                glass = 1,
            },
            start = "lunatic/tfs:structures.intake.pry_start",
            done = "lunatic/tfs:structures.intake.pry_done",
        },
    }
end

return intake_assembly
