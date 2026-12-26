-- The radio transceiver: the tower that turns a handheld's few rooms
-- of reach into a station's.
--
-- The machine itself is three sockets and a cord. The network socket
-- is where its address comes from (items/network_card.luau) and what a
-- panel joins to an access point or a router -- towers on one tree
-- stretch each other's reach, which is the whole reason to network
-- them (lib/radio.luau). The two encryption sockets are where its
-- channels come from: a tower carries exactly the words the keys in it
-- are cut with, and a tower full of blank keys carries nothing
-- (items/encryption_key.luau). WHICH TOWERS SPEAK a line is decided
-- over the four relay stages this declaration signs it up for
-- (fixtures/transceiver.luau, lib/radio_relay.luau); WHO HEARS one is
-- `speech.radio`'s alone (lib/radio.luau).
--
-- tg's nearest thing is the telecomms bus mainframe
-- (code/game/machinery/telecomms/machines/bus.dm:9-16), ported in
-- spirit: one rack in a chain of six specialized ones there, the whole
-- chain here, because this pack models signal as DISTANCE and not as
-- subspace plumbing.
local assembly = require("@lib/assembly")
local media_drive = require("@lib/media_drive")
local native_panel = require("@lib/native_panel")

return {
    id = "transceiver",
    category = "communications",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.transceiver.name",
    name = "radio transceiver",
    script = "transceiver",
    actions = {
        media_drive.action("floppy"),
        native_panel.action({
            protos = { "screwdriver", "crowbar", "part_replacer", "laptop", "encryption_key" },
            tags = { "floppy" },
        }),
    },
    -- The unlit cabinet. What turns or lights is a layer the fixture puts
    -- over it, and the engine shows none of them while the cord is dead
    -- (the engine's docs/construction/signs.md).
    sprite = "transceiver_off",
    appearance = {
        layers = {
            "transceiver_reel_l",
            "transceiver_reel_r",
            "transceiver_wave",
            "transceiver_needle",
            "transceiver_led_rx",
            "transceiver_led_tx",
        },
    },
    ui = { modules = { "link", "files", "editor" }, opens_on_click = false },
    properties = native_panel.parts_properties(),
    -- What signs this rack up for the four relay stages: every powered,
    -- unsuspended one of these is walked once per `;` line
    -- (docs/content-schema/radio.md).
    radio = { relay = true },
    -- The scriptable half (docs/files/scriptable-machine.md): an
    -- internal store a crewman writes filter programs onto, a drive
    -- that reads nothing but program text (a disk is how a filter
    -- TRAVELS, copy to A: then load), and the one program slot this
    -- pack wires up -- `carry`, the relay stage lib/radio_relay.luau
    -- runs a loaded program on. Program text is all a tower understands: it
    -- has no use for prose.
    files = { capacity = 65536, files = 16 },
    seats = { drive = { accepts = { tags = { "floppy" } } }, parts = { layout = "list", cap = 3 } },
    drive = { seat = "drive", reads = { "disl" } },
    program_slots = { "carry" },
    occupancy = { "machine" },
    corded = true,
    examine = {
        flavor = "A desk radio on a tape deck, with a hand microphone "
            .. "clipped to its side. The keys in its sockets decide which "
            .. "voices it carries.",
    },
    parts = { seat = "parts", slots = { "device_link", "encryption", "encryption" } },
    -- No `locked` here: an endpoint holds no roster, so it has nothing
    -- for a lock to protect and the loader refuses one (docs/DEVICES.md
    -- §8 -- a lock refuses gestures aimed AT a node's roster).
    link = { role = "endpoint", auto_join = "nearest", socket = "device_link" },
    -- The two generic rungs every finished machine has: a screwdriver
    -- opens the panel, a crowbar pries it apart, and what is left
    -- standing is the frame it was screwed together from, holding the
    -- board and everything in the sockets (docs/construction/parts.md).
    states = assembly.MACHINE_STATES,
    transitions = assembly.machine_disassembly("machine_frame", "boarded"),
    -- The department issues: the same tower with its first key already
    -- cut. Placement beats variant beats prototype, so a map may still
    -- reseat the socket (docs/content-schema/variants.md). The words are
    -- spelled out rather than read off `lib/radio.luau` because machine
    -- files are evaluated in the bare data environment, before the
    -- shared tables exist; radio.channels is the roster of record and
    -- these must agree with it.
    variants = {
        common = {
            name_label = "lunatic/tfs:entity.transceiver.common.name",
            name = "radio transceiver (Common)",
            props = { encryption_1 = "encryption_key.common" },
        },
        engineering = {
            name_label = "lunatic/tfs:entity.transceiver.engineering.name",
            name = "radio transceiver (Wrench)",
            props = { encryption_1 = "encryption_key.engineering" },
        },
        medical = {
            name_label = "lunatic/tfs:entity.transceiver.medical.name",
            name = "radio transceiver (Lifeline)",
            props = { encryption_1 = "encryption_key.medical" },
        },
        security = {
            name_label = "lunatic/tfs:entity.transceiver.security.name",
            name = "radio transceiver (Watchline)",
            props = { encryption_1 = "encryption_key.security" },
        },
        command = {
            name_label = "lunatic/tfs:entity.transceiver.command.name",
            name = "radio transceiver (Charter)",
            props = { encryption_1 = "encryption_key.command" },
        },
    },
}
