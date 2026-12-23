-- The area power and network box: the area power control
-- (lib/power/area_power.luau) that is also the room's hub. What a battery
-- and a network card make of an area box (lib/power/area_box.luau).
--
-- Its network goes wherever its cable does. A machine with no network joins
-- the nearest one by itself (`auto_join`): a fitting or a fan on this box's
-- wire, and anything whose cord reaches a utility outlet port the wire runs
-- under, whichever box powers it. A port is only the box's reach, never a
-- thing on the network (the engine's docs/devices/hardwired.md).
--
-- SEVENTEEN TILES, which is the air alarm's number and its argument
-- (structures/access/air_alarm.luau): a Chebyshev seventeen covers a
-- commissioned hull from anywhere near the middle of it. The edges this box
-- makes are made by the cable and skip the radius outright; what it bounds
-- is the joins an engineer makes BY HAND at the panel. Machines out of its
-- cable's reach join it by themselves from five tiles, an access point's
-- reach, so it does not gather up the rooms around it.
--
-- NO `accepts`, deliberately: a panel holds whatever is on the far end of
-- its own wire, and a room contains what a room contains.
--
-- Its address is the card's (structures/access/access_point.luau), and its
-- lock is keyed to the placement's own `access` word.
local area_power = require("@lib/power/area_power")

local entry = area_power.entry("apn", "area power and network", {
    source = "lock",
    locked = "apcov_locked",
    unlocked = "apcov_unlocked",
})

local function face(sprite: string): { [string]: any }
    return {
        sprite = sprite,
        mounted = {
            north = sprite .. "_n",
            south = sprite .. "_s",
            east = sprite .. "_e",
            west = sprite .. "_w",
        },
    }
end

entry.name_label = "lunatic/tfs:entity.apn.name"
entry.sprite = "area_power_network"
-- The link lamp beside the lock pair: lit on the air, blinking off it, dark
-- with nothing left to run on.
entry.appearance.device = {
    online = face("area_power_network"),
    offline = face("area_power_network_searching"),
    unpowered = face("area_power_network_off"),
}
-- The device-link module alone composes inside the pack's power panel
-- (lib/power/area_power_panel.luau); fitted parts stream through the `parts`
-- live property. The files and their editor are a held laptop's.
entry.ui = { modules = { "link", "files", "editor" }, opens_on_click = false }
entry.seats = { parts = { layout = "list", cap = 2 } }
entry.parts = { seat = "parts", slots = { "device_link", "power_cell" } }
entry.link =
    { role = "hub", radius = 17, auto_radius = 5, capacity = 64, socket = "device_link", locked = true }
return entry
