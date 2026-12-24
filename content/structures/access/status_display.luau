-- The public status display. tg's device has blank, message, shuttle,
-- alert and picture commands; this one deliberately imports the first
-- two only (`code/game/machinery/status_display.dm:797-874`). Its two
-- text ports are forty characters apiece
-- (`code/__DEFINES/machines.dm:156`), and `set_messages` uppercases both
-- before showing them (`code/game/machinery/status_display.dm:98-113`).
--
-- The two values are sight-replicated entity fields: content owns what the
-- board says, while the atlas display declaration owns how those words
-- become bounded, scrolling pixels. An empty pair is the blank mode.
local native_panel = require("@lib/native_panel")

return {
    id = "status_display",
    occupancy = {},
    entity_class = "installed",
    visual_layer = "fixture",
    name_label = "lunatic/tfs:entity.status_display.name",
    name = "status display",
    sprite = "status_display",
    mount = true,
    appearance = {
        mounted = {
            north = "status_display_n",
            south = "status_display_s",
            east = "status_display_e",
            west = "status_display_w",
        },
    },
    -- What a map prints on the board; a hand can change it from the panel.
    placement = {
        line1 = {
            field = "lunatic/tfs:display_line1",
            kind = "text",
            default = "",
            label = "lunatic/tfs:editor.status_display.line1",
        },
        line2 = {
            field = "lunatic/tfs:display_line2",
            kind = "text",
            default = "",
            label = "lunatic/tfs:editor.status_display.line2",
        },
    },
    actions = { native_panel.action() },
    script = "status_display",
    examine = {
        flavor = "A two-line public message board in a metal wall frame.",
    },
}
