-- The area power control: tg's APC with no network in it
-- (code/modules/power/apc/). What a battery and no network card make of an
-- area box (lib/power/area_box.luau); `apn` is the same box with a card.
--
-- It is a hub of nothing. The fittings it feeds are on no network, so its
-- lights hear about a room on reserve from the box itself
-- (lib/power/area_power_panel.luau) and an air alarm there reaches nobody.
--
-- Its lock is a latch of its own, shut on every fresh box. A map keys it
-- with `lock_access`; one built by hand opens for whoever stands at it.
local area_box = require("@lib/power/area_box")
local area_power = require("@lib/power/area_power")
local requirement_words = require("@lib/access/requirement_words")

local entry = area_power.entry("apc", "area power control", {
    source = "latch",
    latch = "locked",
    on = "apcov_locked",
    off = "apcov_unlocked",
})
entry.name_label = "lunatic/tfs:entity.apc.name"
entry.sprite = "apc"
entry.appearance.mounted = {
    north = "apc_n",
    south = "apc_s",
    east = "apc_e",
    west = "apc_w",
}
entry.latches = { { id = "locked" } }
entry.default_props.locked = true
entry.placement = {
    lock_access = {
        field = area_box.LOCK_KEY,
        kind = "choice",
        default = "",
        options = requirement_words.WORDS,
        label = "lunatic/tfs:editor.prop.access",
    },
}
-- tg's right-click on the box throws its lock (apc_attack.dm:20-32).
entry.gestures = { "secondary" }
entry.interaction_labels = {
    secondary = { label = "lunatic/tfs:ui.affordance.toggle_lock" },
}
-- What a held laptop works, and nothing a bare hand opens: the power window
-- (lib/power/power_panel.luau) composes no native module.
entry.ui = { modules = { "files", "editor" }, opens_on_click = false }
entry.seats = { parts = { layout = "list", cap = 1 } }
entry.parts = { seat = "parts", slots = { "power_cell" } }
return entry
