-- The network router: the rack that tops a station's device network.
--
-- It is a ROOT (docs/DEVICES.md §2), and a root does exactly two
-- things. It accepts access points -- hubs only, never devices, because
-- a device belongs to the room it is in and not to the rack in the
-- server closet -- and it HEARS ITS WHOLE TREE. That second one is the
-- only asymmetry in the routing rule (§5): every other node hears its
-- own segment and one hop up, while whatever a root tops reaches the
-- root as well. A station with a router is a station where one machine
-- is listening to all of it, which is the reason to build one and the
-- reason to care who can open it.
--
-- Two roots are two networks, however close they stand. Nothing about
-- putting a second one in the same closet joins the two -- the shape of
-- the forest is the whole security model.
--
-- tg's nearest thing is the telecommunications relay, "a mighty piece
-- of hardware used to send massive amounts of data far away"
-- (code/game/machinery/telecomms/machines/relay.dm:9-11), whose board
-- asks for two servos, two lengths of cable and two subspace filters
-- (machine_circuitboards.dm:160-168). This pack models neither
-- subspace nor netspeed, so the servos and the filters have nothing to
-- be worth: the one socket that means something is the one the address
-- comes out of, and the cable is on the board.
--
-- WHERE ITS ADDRESS COMES FROM, and what its lock is keyed to, are the
-- access point's two answers exactly (structures/access_point.luau): a
-- card in the network socket, and the placement's own `access` word.
local assembly = require("@lib/assembly")
local native_panel = require("@lib/native_panel")

return {
    id = "network_router",
    category = "communications",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.network_router.name",
    name = "network router",
    sprite = "network_router",
    -- The screen and two lamps for each of eight units, drawn only while the
    -- rack is powered. fixtures/network_router.luau says which are lit.
    appearance = {
        layers = {
            "network_router_screen",
            "network_router_led_l1_lower",
            "network_router_led_l1_upper",
            "network_router_led_l2_lower",
            "network_router_led_l2_upper",
            "network_router_led_l3_lower",
            "network_router_led_l3_upper",
            "network_router_led_l4_lower",
            "network_router_led_l4_upper",
            "network_router_led_r1_lower",
            "network_router_led_r1_upper",
            "network_router_led_r2_lower",
            "network_router_led_r2_upper",
            "network_router_led_r3_lower",
            "network_router_led_r3_upper",
            "network_router_led_r4_lower",
            "network_router_led_r4_upper",
        },
    },
    script = "network_router",
    actions = {
        native_panel.action({ protos = { "screwdriver", "crowbar", "part_replacer", "laptop" } }),
    },
    ui = { modules = { "link" }, opens_on_click = false },
    properties = native_panel.parts_properties(),
    occupancy = { "machine" },
    corded = true,
    examine = {
        flavor = "A floor-standing rack with a row of dark sockets down "
            .. "one side. Everything joined to it reaches it, whether or "
            .. "not it reaches back.",
    },
    seats = { parts = { layout = "list", cap = 1 } },
    parts = { seat = "parts", slots = { "device_link" } },
    link = { role = "root", socket = "device_link", locked = true },
    -- The two generic rungs every finished machine has: a screwdriver
    -- opens the panel, a crowbar pries it apart, and what is left
    -- standing is the frame it was screwed together from, holding the
    -- board and everything in the sockets (docs/construction/parts.md).
    states = assembly.MACHINE_STATES,
    transitions = assembly.machine_disassembly("machine_frame", "boarded"),
}
