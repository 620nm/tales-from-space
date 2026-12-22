-- The access point: the box on the wall a segment of the station's
-- device network hangs off.
--
-- It is a HUB (docs/DEVICES.md §2), which is the middle of the three
-- roles and the only one that matters to somebody standing in a
-- corridor: devices join to it from within five tiles, and it may in
-- turn join a router. A hub with one device joined to it IS a network
-- -- nothing above it is required -- so a shift that has lost its
-- router still has as many small networks as it has access points.
--
-- FIVE TILES. Far enough to cover the room it is bolted in and the
-- doorway out of it, short enough that a second one is what covers the
-- next room. tg has no number to copy here: its telecomms machines
-- reach by z-level and its wall boxes reach by wire.
--
-- WHERE ITS ADDRESS COMES FROM. Nowhere, until somebody fits a card.
-- The `socket` says the address is whatever is in the network socket
-- (docs/DEVICES.md §5a), so an access point with an empty socket is on
-- no network at all, and pulling the card takes the whole segment off
-- the air without forgetting a single join.
--
-- WHAT ITS LOCK IS KEYED TO IS NOT WRITTEN HERE, and cannot be. A lock
-- names no access requirement in a file: it takes the placement's own
-- `access` word, the same row an airlock's placement carries, so one entry
-- stands up a rack of nodes keyed to different departments
-- (docs/CONTENT-SCHEMA.md §1.10c). One built by hand out of a wall
-- frame has no placement and therefore no key -- which is still a lock,
-- because it has to be worked by somebody standing at it, and the
-- engineer who screwed it together is exactly that somebody. Endpoint
-- joins follow that same `access` key directly (`endpoint_join = "access"`),
-- with `unkeyed_classes` exempting camera infrastructure.
local media_drive = require("@lib/media_drive")
local native_panel = require("@lib/native_panel")
local ui_label = require("@lib/ui_label")

return {
    id = "access_point",
    occupancy = {},
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.access_point.name",
    name = "access point",
    sprite = "access_point",
    mount = true,
    corded = true,
    -- The one thing about this box that is a judgment rather than a
    -- mechanism is what it SAYS about itself, and that lives in
    -- fixtures/access_point.luau.
    script = "access_point",
    -- NO WINDOW FOR A BARE HAND, and no disk slot: the interface is
    -- reached through a held laptop (docs/LAPTOP.md), which carries the
    -- files that used to ride a floppy in the box.
    ui = { modules = { "link", "files", "editor" }, opens_on_click = false },
    properties = native_panel.parts_properties(),
    files = { capacity = 65536, files = 16 },
    -- Reads guest source only; an empty `accepts` stands up no disk slot.
    drive = { reads = { "disl" } },
    program_slots = { "controller" },
    -- The hint a bare hand or any other tool reads on hover, and what such
    -- a click hears. A held laptop fails
    -- `permission`, which is silent and admits nothing, so the laptop's own
    -- `connect` row is the one that answers it (items/laptop.luau).
    actions = {
        {
            id = "needs_laptop",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.needs_laptop",
            visible = { ["not"] = { fact = "held.proto", value = "laptop" } },
            permission = { ["not"] = { fact = "held.proto", value = "laptop" } },
            held = { fact = "held.proto", value = "laptop" },
            needs = ui_label.pack("lunatic/tfs:entity.access_point.needs_laptop"),
            suggest = true,
            -- Pictured as the laptop that connects: open and powered.
            suggest_implement = { item = "laptop", state = "on" },
        },
        media_drive.action("floppy"),
    },
    -- WHAT IT LOOKS LIKE IS WHAT IT IS DOING. A dead cord is dark, a
    -- box on the air is lit, and a powered box off the air blinks its
    -- link lamp -- an EMPTY SOCKET among them, since it has no address.
    -- The pair beside it is the APC's lock pair: red shut, green open.
    --
    -- Every row carries its own four faces, so no entry-wide
    -- `appearance.mounted` is needed and the picture can change without
    -- losing the wall it hangs on (docs/content-schema/appearance.md).
    appearance = {
        device = {
            online = {
                sprite = "access_point",
                mounted = {
                    north = "access_point_n",
                    south = "access_point_s",
                    east = "access_point_e",
                    west = "access_point_w",
                },
            },
            offline = {
                sprite = "access_point_searching",
                mounted = {
                    north = "access_point_searching_n",
                    south = "access_point_searching_s",
                    east = "access_point_searching_e",
                    west = "access_point_searching_w",
                },
            },
            unpowered = {
                sprite = "access_point_off",
                mounted = {
                    north = "access_point_off_n",
                    south = "access_point_off_s",
                    east = "access_point_off_e",
                    west = "access_point_off_w",
                },
            },
            locked = {
                sprite = "access_point_locked",
                mounted = {
                    north = "access_point_locked_n",
                    south = "access_point_locked_s",
                    east = "access_point_locked_e",
                    west = "access_point_locked_w",
                },
            },
            unlocked = {
                sprite = "access_point_unlocked",
                mounted = {
                    north = "access_point_unlocked_n",
                    south = "access_point_unlocked_s",
                    east = "access_point_unlocked_e",
                    west = "access_point_unlocked_w",
                },
            },
        },
    },
    -- No `category`: the group derives from the `link` block below.
    seats = { parts = { layout = "list", cap = 1 } },
    parts = { seat = "parts", slots = { "device_link" } },
    link = {
        role = "hub",
        radius = 5,
        capacity = 64,
        socket = "device_link",
        locked = true,
        endpoint_join = "access",
        unkeyed_classes = { "camera", "camera_console" },
    },
    examine = {
        flavor = "A flat panel with one indicator on it. Whatever it is "
            .. "carrying, it carries quietly.",
    },
    transitions = {
        -- The crowbar, and the whole assembly with it. A `leaves`
        -- structure always stands up in its FIRST state, which for a
        -- wall frame is bare metal -- so the five lengths that wiring
        -- cost come back in this pile too. SIX here is the board's own
        -- one plus the frame's five, and the books balance exactly as
        -- the temperature control unit's do
        -- (structures/thermomachine.luau).
        --
        -- THE SOCKET SAYS WHAT COMES OUT, so the network card is NOT
        -- written here: a `yields` list is written once and cannot know
        -- which card this one was built around, while the roster in
        -- front of it can (docs/CONTENT-SCHEMA.md §1.10b). Naming a
        -- component here is a load error for that reason, and it is the
        -- reason worth wanting -- the card that comes back out is the
        -- card that was in it, address and joins and all.
        {
            sound = "smash",
            tool = "crowbar",
            secs = 4.0,
            gone = true,
            leaves = "wall_frame",
            yields = {
                ["machine_board.access_point"] = 1,
                cable_coil = 6,
            },
            start = "You start prying the access point apart.",
            done = "The access point comes apart, leaving its frame on the wall.",
        },
    },
}
