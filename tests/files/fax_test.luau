local clock = require("@helpers/clock")
local power_window = require("@helpers/power_window")
local ui_controls = require("@helpers/ui_controls")

-- End-to-end fax coverage through the player, UI, and native network seams.
-- Two access-point branches share one router; the third branch has its own
-- root and must stay out of the directory.
local function control(player: number, channel: string, suffix: string): string
    local address = assert(t.ui_document(player, channel), "document address is available")
    return "doc/" .. address.document .. "/" .. address.generation .. suffix
end

local function data(player: number, channel: string): ui_controls.Record
    local panel = ui_controls.record(assert(t.ui(player, channel), "a document panel is open"))
    return ui_controls.record(panel.data)
end

local function assert_no_script_errors(label: string): ()
    local errors = t.ledger_rows("script_error")
    local first = errors[1]
    assert(
        #errors == 0,
        label .. ": " .. tostring(first and (first.why or first.file) or "unknown script error")
    )
end

local function advertise(player: number, x: number, y: number, name: string): SpecObservedTarget
    local fax = assert(t.target_at(player, x, y, "fax"), "fax is present")
    t.click(player, x, y, fax)
    t.run_ticks(2)
    assert(t.ui(player, "fax"), "fax panel opened")
    assert(data(player, "fax").advertised == true, "fax advertises before player setup")
    t.ui_edit(player, control(player, "fax", "/controls/name"), name)
    t.ui_press(player, control(player, "fax", "/controls/name/set"))
    t.run_ticks(2)
    t.run_ticks(3)
    local state = data(player, "fax")
    assert(state.name == name, "advertisement commits its requested name")
    assert(state.advertised == true, "advertisement commits enabled state")
    assert(state.powered == true, "advertised fax is powered")
    assert(
        type(state.address) == "string" and #state.address > 0,
        "advertised fax has a native address"
    )
    assert(
        type(state.device_link) == "string" and #state.device_link > 0,
        "advertised fax has a connected network"
    )
    assert_no_script_errors("advertisement")
    return fax
end

t.world(
    [==[ (
    name: "fax network",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "#######################",
                "#Gao.......o.....o....#",
                "#.....................#",
                "#.....................#",
                "#######################",
            ],
            structures: [
                (3, 2, "player_spawn", { "jobs": "assistant" }),
                (13, 2, "player_spawn", { "jobs": "medic" }),
                (19, 2, "player_spawn", { "jobs": "engineer" }),
                (5, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (10, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (16, 1, "access_point", { "device_link_1": "network_card", "mount": "north" }),
                (2, 1, "apn"),
            ],
            machines: [
                (4, 1, "network_router", { "device_link_1": "network_card" }),
                (15, 1, "network_router", { "device_link_1": "network_card" }),
                (4, 2, "fax", { "device_link_1": "network_card" }),
                (12, 2, "fax", { "device_link_1": "network_card" }),
                (18, 2, "fax", { "device_link_1": "network_card" }),
            ],
            links: [
                (4, 1, 5, 1), (4, 1, 10, 1),
                (5, 1, 4, 2), (10, 1, 12, 2),
                (15, 1, 16, 1), (16, 1, 18, 2),
            ],
            items: [(3, 2, "paper"), (2, 2, "four_color_pen"),
                (12, 2, "paper_bin.empty"), (14, 2, "paper"), (13, 3, "toner_cartridge")],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 13, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 14, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 15, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 16, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 17, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".......................",
        ".......................",
        ".......................",
        ".......................",
        ".......................",
    ],
) ]==],
    0
)

local sender = t.join("assistant")
local receiver = t.join("medic")
local isolated = t.join("engineer")
t.run_seconds(0.5)

-- Write one source sheet through the actual writer binding.
local paper = assert(t.target_at(sender, 3, 2, "paper"), "source paper is present")
t.click(sender, 3, 2, paper)
t.run_ticks(2)
-- Close the read-only sheet window before selecting the writing tool; the
-- player seam treats an open document as modal for pointer clicks.
t.ui_close(sender)
local pen = assert(t.target_at(sender, 2, 2, "four_color_pen"), "source pen is present")
t.click(sender, 2, 2, pen)
t.run_ticks(2)
assert(
    t.hands(sender).held == "four_color_pen"
        or t.hands(sender)[1] == "four_color_pen"
        or t.hands(sender)[2] == "four_color_pen",
    "source pen is held"
)
if t.hands(sender).held ~= "four_color_pen" then
    t.swap_hands(sender)
    t.run_ticks(1)
end
t.use_on_other(sender)
t.run_ticks(2)
local paper_document =
    assert(t.ui_document(sender, "writing"), "paper document address is available")
local paper_prefix = "doc/"
    .. paper_document.document
    .. "/"
    .. paper_document.generation
    .. "/paper"
t.ui_edit(sender, paper_prefix .. "/draft", "hello from the shared fax tree")
t.ui_press(sender, paper_prefix .. "/commit")
t.run_ticks(2)
t.swap_hands(sender)
t.run_ticks(1)

-- Rename the automatically enabled endpoints. The isolated root is excluded from
-- the sender's directory even though its endpoint is advertised.
advertise(receiver, 12, 2, "Medical Fax")
advertise(isolated, 18, 2, "Isolated Fax")
t.ui_close(isolated, "fax")

-- Loading the source sheet reserves the exact item. An empty-hand click then
-- opens the endpoint panel, as it does in the browser.
local sender_fax = assert(t.target_at(sender, 4, 2, "fax"), "sender fax is present")
t.drop(sender)
t.run_ticks(1)
t.click(sender, 4, 2, sender_fax)
t.run_ticks(2)
assert(t.ui(sender, "fax"), "sender fax panel opens empty")
local source_on_floor = assert(t.target_at(sender, 3, 2, "paper"), "source sheet remains available")
t.click(sender, 3, 2, source_on_floor)
t.run_ticks(1)
t.click(sender, 4, 2, sender_fax)
t.run_ticks(2)
assert(t.hands(sender).held == nil, "loading a fax consumes the held source sheet")
local sender_data = data(sender, "fax")
assert(
    sender_data.kind == "fax" and sender_data.directory ~= nil,
    "the sender panel exposes its native directory"
)
assert(
    #ui_controls.rows(sender_data.directory) == 1
        and ui_controls.rows(sender_data.directory)[1].name == "Medical Fax",
    "same-router discovery excludes the isolated fax; rows="
        .. tostring(#ui_controls.rows(sender_data.directory))
)

-- Selection and send require the viewer-specific confirmation step.
t.ui_press(sender, control(sender, "fax", "/directory/entry/0/target"))
t.run_ticks(1)
assert(data(sender, "fax").confirming == true, "recipient selection opens confirmation")
t.ui_press(receiver, control(receiver, "fax", "/controls/advertise"))
t.run_ticks(4)
assert(#ui_controls.rows(data(sender, "fax").directory) == 0, "hidden peer leaves the directory")
assert(data(sender, "fax").target == nil, "disappearing peer clears selection")
assert(data(sender, "fax").confirming ~= true, "disappearing peer cancels confirmation")

-- Renaming another endpoint emits a directory event without undoing Hide.
advertise(isolated, 18, 2, "Still Isolated")
t.ui_close(isolated, "fax")
t.run_ticks(4)
assert(data(receiver, "fax").advertised == false, "Hide survives directory changes")
assert(#ui_controls.rows(data(sender, "fax").directory) == 0, "hidden peer remains absent")
t.ui_press(receiver, control(receiver, "fax", "/controls/advertise"))
t.run_ticks(4)
assert(#ui_controls.rows(data(sender, "fax").directory) == 1, "enabled peer is rediscovered")
t.ui_press(sender, control(sender, "fax", "/directory/entry/0/target"))
t.run_ticks(1)
t.ui_press(sender, control(sender, "fax", "/confirm/send"))
t.run_ticks(2)
assert_no_script_errors("directory selection and confirmation")
local sending_data = data(sender, "fax")
assert(sending_data.busy == true, "the fax exposes its native busy reservation after admission")

-- The source remains in the machine until the native 2 s deadline
-- (content/lib/printing.luau `fax_seconds`, exact at every integer rate).
assert(#t.items_at(4, 2) == 0, "the source is held during the fax scan")
t.run_ticks(clock.deadline_ticks(2.0) - 3)
assert(#t.items_at(4, 2) == 0, "the source remains held before the 2 s deadline")
t.run_ticks(1)
assert(t.items_at(4, 2)[1] == "paper", "the source sheet ejects onto sender ground at the deadline")
local recipient_paper_count = 0
for _, item in ipairs(t.items_at(12, 2)) do
    if item == "paper" then
        recipient_paper_count += 1
    end
end
assert(recipient_paper_count == 1, "one fresh recipient sheet arrives at the deadline")

-- Read the received sheet through the ordinary paper window. The native
-- monochrome transform changes the copied fragment color while preserving
-- the bounded body and source presentation metadata.
local output = assert(t.target_at(receiver, 12, 2, "paper"), "recipient output is readable")
t.click(receiver, 12, 2, output)
t.run_ticks(2)
local output_window =
    ui_controls.record(assert(t.ui(receiver, "writing"), "recipient paper opens for reading"))
local output_data = ui_controls.record(output_window.data)
assert(#ui_controls.rows(output_data.committed) == 1, "recipient output has one committed fragment")
assert(
    ui_controls.rows(output_data.committed)[1].text == "hello from the shared fax tree",
    "recipient output preserves the source text"
)
assert(
    ui_controls.record(ui_controls.rows(output_data.committed)[1].style).color == "#000000",
    "recipient output is monochrome"
)

-- The output is a real paper item, so put it down before inspecting the
-- recipient machine's post-job stock.
t.ui_close(receiver, "writing")
t.drop(receiver)
t.run_ticks(1)
local receiver_fax = assert(t.target_at(receiver, 12, 2, "fax"), "recipient fax remains available")
t.click(receiver, 12, 2, receiver_fax)
t.run_ticks(2)
local receiver_data = data(receiver, "fax")
assert(
    receiver_data.paper == 29 and receiver_data.toner == 29,
    "recipient stock charges one paper and toner for the received page"
)
assert(receiver_data.busy ~= true, "the recipient reservation clears at the 2 s deadline")

-- Refill each stock through the player-facing containers. The machine starts
-- one unit short, while each container retains the unused remainder.
t.ui_close(receiver, "fax")
local paper_bin = assert(t.target_at(receiver, 12, 2, "paper_bin.empty"), "empty paper bin is available")
t.use_item(receiver, paper_bin, "alt_primary")
t.run_ticks(1)
assert(t.hands(receiver).held == "paper_bin.empty", "paper bin variant is held")
t.swap_hands(receiver)
t.run_ticks(1)
t.click(receiver, 14, 2, assert(t.target_at(receiver, 14, 2, "paper")))
t.run_ticks(1)
assert(t.hands(receiver).held == "paper", "blank refill sheet is held")
t.ui_close(receiver, "writing")
t.swap_hands(receiver)
t.run_ticks(1)
assert(t.hands(receiver).held == "paper_bin.empty", "bin is active for return")
t.use_on_other(receiver)
t.run_ticks(1)
assert(t.hands(receiver)[1] ~= "paper" and t.hands(receiver)[2] ~= "paper", "bin accepts the blank sheet")
t.drop(receiver)
t.run_ticks(1)
assert(assert(t.item_at(13, 2, "paper_bin.empty")).sprite == "paper_bin", "returned sheet fills the bin picture")
t.use_item(receiver, assert(t.target_at(receiver, 13, 2, "paper_bin.empty")), "alt_primary")
t.run_ticks(1)
t.click(receiver, 12, 2, receiver_fax)
t.run_ticks(2)
assert(t.hands(receiver).held == "paper_bin.empty", "refilling retains the source container")
t.drop(receiver)
t.run_ticks(1)
assert(assert(t.item_at(13, 2, "paper_bin.empty")).sprite == "paper_bin_empty", "transfer empties the bin picture")
t.ui_close(receiver, "fax")
t.click(receiver, 12, 2, receiver_fax)
t.run_ticks(2)
receiver_data = data(receiver, "fax")
assert(receiver_data.paper == 30, "paper bin restores the missing sheet")

local toner =
    assert(t.target_at(receiver, 13, 3, "toner_cartridge"), "toner cartridge is available")
t.click(receiver, 13, 3, toner)
t.run_ticks(1)
assert(t.hands(receiver).held == "toner_cartridge", "toner cartridge is held")
t.click(receiver, 12, 2, receiver_fax)
t.run_ticks(2)
assert(t.hands(receiver).held == "toner_cartridge", "refilling retains the source container")
t.drop(receiver)
t.run_ticks(1)
t.ui_close(receiver, "fax")
t.click(receiver, 12, 2, receiver_fax)
t.run_ticks(2)
receiver_data = data(receiver, "fax")
assert(receiver_data.toner == 30, "toner cartridge restores the missing unit")

-- A real breaker outage refreshes open panels and clears stale recipients.
t.ui_press(receiver, control(receiver, "fax", "/directory/entry/0/target"))
t.run_ticks(1)
assert(data(receiver, "fax").confirming == true, "reverse recipient opens confirmation")
t.ui_close(sender, "fax")
local apc = assert(t.target_at(sender, 2, 1, "apn"), "the network's power panel is reachable")
t.click(sender, 2, 1, apc)
t.run_ticks(2)
power_window.toggle(sender, "gates_master")
t.run_seconds(3)
assert(assert(t.store_at(2, 1)).master == false, "the breaker opens")
receiver_data = data(receiver, "fax")
assert(receiver_data.powered == false, "the outage reaches the recipient")
assert(#ui_controls.rows(receiver_data.directory) == 0, "offline directory is empty")
assert(receiver_data.target == nil and receiver_data.confirming ~= true, "outage clears confirmation")
power_window.toggle(sender, "gates_master")
t.run_seconds(3)
assert(assert(t.store_at(2, 1)).master == true, "the breaker closes")
receiver_data = data(receiver, "fax")
assert(receiver_data.powered == true, "the breaker restores power")
assert(#ui_controls.rows(receiver_data.directory) == 1, "peer returns without advertisement gestures")
assert_no_script_errors("automatic discovery and power restoration")
