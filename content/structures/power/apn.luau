-- The area power and network box: the area power control
-- (lib/power/area_power.luau) that is also the room's hub. What a battery
-- and a network card make of an area box (lib/power/area_box.luau).
--
-- A device drawing power through this box is a device this box feeds, and
-- the engine sews exactly that edge every electrical pass: the fittings on
-- its lighting circuit, the fans on its wire, and anything on a cord into a
-- utility outlet port it stands behind, all of them children of it without
-- an engineer joining a single one (the engine's docs/devices/hardwired.md).
--
-- SEVENTEEN TILES, which is the air alarm's number and its argument
-- (structures/access/air_alarm.luau): a Chebyshev seventeen covers a
-- commissioned hull from anywhere near the middle of it. The edges this box
-- makes are made by the cable and skip the radius outright; what it bounds
-- is the joins an engineer makes BY HAND at the panel.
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
-- The native device-link module composes inside the pack's power panel
-- (`include_native = true`, fixtures/power/apn.luau); fitted parts stream
-- through the `parts` live property.
entry.ui = { modules = { "link" }, opens_on_click = false }
entry.seats = { parts = { layout = "list", cap = 2 } }
entry.parts = { seat = "parts", slots = { "device_link", "power_cell" } }
entry.link = { role = "hub", radius = 17, capacity = 64, socket = "device_link", locked = true }
return entry
