local ui_controls = require("@helpers/ui_controls")

-- The network a station gets for free, and the one gesture that
-- overrides it.
--
-- Every other device network in this pack is built by hand: somebody
-- unlocks a box, reads its candidates and presses a row
-- (tests/network_test.luau). This one is built by the WIRE. A panel
-- that carries a card is a hub, and the electrical pass sews every
-- device that panel feeds underneath it -- the fittings on its
-- lighting circuit, the fans on its cable, and anything on a cord into
-- a port it stands behind (../lunatic/docs/devices/joining.md). A
-- room's plant is on a network because a room's plant is plugged in.
--
-- Which makes two rules worth pinning, because they are what stop that
-- from being a network nobody can work with:
--
--   * A HARDWIRED EDGE IS NOT THE PANEL'S TO CUT. It says which panel
--     feeds the device, and the way off it is to join the device
--     somewhere else -- so the panel draws the member as a readout
--     with no drop beside it, and a client that asks anyway is
--     refused on the record.
--
--   * A HARDWIRED CHILD IS STILL JOINABLE. An engineer pairing a fan
--     to a console severs the wire's edge and takes it; releasing it
--     later hands it straight back to the panel, because the wire
--     never stopped feeding it.
--
-- The fitting is the exception both ways: it is `hardwired_only`
-- (content/structures/light.luau), so it hangs off its panel and
-- appears on nobody's candidate list at all.

-- UI labels are tagged: `plain` carries display text; `keyed` carries a
-- namespaced reference and args. Assertions keep those shapes distinct.
local function rows(ui: ui_controls.Record, field: string)
    local out = {}
    for _, row in ipairs(ui_controls.rows(ui.toggles or {})) do
        if row.field == field then
            out[#out + 1] = row
        end
    end
    return out
end

local function row_for(ui: ui_controls.Record, field: string, option: string): ui_controls.Record?
    for _, row in ipairs(rows(ui, field)) do
        if row.option == option then
            return row
        end
    end
    return nil
end

-- Every address the panel draws as WIRED IN: a readout rather than a
-- toggle, which is the whole difference this file is about.
local function hardwired(ui: ui_controls.Record)
    local out = {}
    for _, r in ipairs(ui_controls.rows(ui.readouts or {})) do
        if ui_controls.label_reference(r.label, "structural") == "link.member.hardwired" then
            local address = ui_controls.label_argument(r.label, "address", "plain")
            assert(type(address) == "string", "the wired member has an address")
            out[#out + 1] = address
        end
    end
    table.sort(out)
    return out
end

local function holds(list: { string }, mac: string)
    for _, held in ipairs(list) do
        if held == mac then
            return true
        end
    end
    return false
end

-- The bench: a panel on the backbone opening one room circuit, a port
-- on it, and four things drawing through the panel by four different
-- routes -- a fitting on a cord, a fan on a cord, a fan standing on
-- the cable itself, and an air alarm with a card of its own. Nobody
-- joins anything; the wire does all of it.
t.world(
    [==[(
    name: "hardwire",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
        'l': (composition: (components: [(component: "station_base")]), fixture: Some(Light)),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "############",
                "#.o.......g#",
                "#l.........#",
                "############",
            ],
            structures: [
                (9, 2, "player_spawn"),
                (3, 2, "vent"),
                (5, 1, "vent"),
                (7, 1, "air_alarm", { "device_link_1": "network_card" }),
                (9, 1, "apc"),
            ],
            conduits: [
                (x: 10, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            labels: [(9, 1, "Engineering")],
        ),
    ],
    roof: [
        "............",
        "............",
        "............",
        "............",
    ],
)]==],
    0
)

local p = t.join()
t.tick()
t.run_seconds(3)
t.run_seconds(3)

-- ---------------------------------------------------------------
-- 1. THE PANEL HOLDS THE ROOM, and nobody put it there. The fitting
--    on a cord, the fan on a cord, the fan on bare cable and the
--    alarm with its own card are all under it, each drawn as wired
--    in rather than as something to let go of.
-- ---------------------------------------------------------------
t.click(p, 9, 1, assert(t.target_at(p, 9, 1)))
t.tick()
local panel = ui_controls.record(assert(t.ui(p), "the panel opens"))
-- Placed with no `access` word: a lock with no key opens for whoever
-- is standing at it (tests/network_test.luau, the router's case).
ui_controls.toggle(p, "link_lock")
t.tick()
panel = ui_controls.state(p)

local panel_mac = ui_controls.text(ui_controls.record(panel.link).address)
local members = hardwired(panel)
assert(#members == 4, "the whole room hangs off the panel: " .. #members)
assert(#rows(panel, "link_drop") == 0, "and not one of them is the panel's to let go of")

-- ---------------------------------------------------------------
-- 2. AND WILL NOT LET GO. Hardwired membership has no rendered
-- release control. The edge and ledger stay unchanged.
-- ---------------------------------------------------------------
local victim = members[1]
assert(
    ui_controls.find(p, "/toggle/link_drop/" .. victim) == nil,
    "hardwired member has no release control"
)
t.tick()
t.run_seconds(3)
t.run_seconds(2)
assert(holds(hardwired(ui_controls.state(p)), victim), "the edge is still there")
assert(#t.ledger_rows("link_released") == 0, "and nothing was cut")
t.ui_close(p)
t.tick()

-- ---------------------------------------------------------------
-- 3. A CONSOLE MAY STILL TAKE ONE. The alarm is a hub two tiles from
--    the fan on the cable, and that fan is on its candidate list
--    despite already being bound: what the wire sewed is exactly what
--    an engineer is allowed to move (../lunatic/docs/devices/joining.md).
--    The FITTING is not, and never will be.
-- ---------------------------------------------------------------
t.move(p, "west")
t.run_ticks(5)
t.move(p, "west")
t.run_ticks(5)
t.click(p, 7, 1, assert(t.target_at(p, 7, 1)))
t.tick()
local alarm = ui_controls.record(assert(t.ui(p), "the alarm opens too"))
ui_controls.toggle(p, "link_lock")
t.tick()
alarm = ui_controls.state(p)

local offers = rows(alarm, "link_join")
assert(#offers > 0, "the alarm has something to take")
-- AND EVERY ROW IS A CONTROL. The panel above this alarm is the one
-- thing in the room a press could never take -- it is already the
-- alarm's parent -- and it is not drawn grayed here, it is not drawn
-- at all: `accepts = { "atmos", ... }` refuses a panel by CLASS
-- (content/structures/atmos/air_alarm.luau), and a class refusal hides
-- the row where the forest's shape only grays it
-- (../lunatic/docs/devices/joining.md). What a grayed feeder looks
-- like on a box that takes anything is access_point_test.luau's.
assert(row_for(alarm, "link_join", panel_mac) == nil, "the panel above it is on no list")
assert(
    #ui_controls.pressable(alarm, "link_join") == #offers,
    "and every row it does list is one a press takes: " .. #offers
)
local fitting = nil
for _, held in ipairs(members) do
    if row_for(alarm, "link_join", held) == nil then
        fitting = held
    end
end
assert(fitting ~= nil, "one member is on nobody's list")

local fan = offers[1].option
assert(type(fan) == "string", "the offered fan has an address")
ui_controls.toggle(p, "link_join", fan)
t.tick()
alarm = ui_controls.state(p)
assert(row_for(alarm, "link_drop", fan) ~= nil, "the alarm holds it now")
assert(row_for(alarm, "link_join", fan) == nil, "and no longer offers it")
t.ui_close(p)
t.tick()
t.run_seconds(3)
t.run_seconds(3)

-- The panel has lost it: an explicit join severs the wire's edge
-- rather than standing beside it, because a device has one parent.
t.move(p, "east")
t.run_ticks(5)
t.move(p, "east")
t.run_ticks(5)
t.click(p, 9, 1, assert(t.target_at(p, 9, 1)))
t.tick()
panel = ui_controls.state(p)
assert(not holds(hardwired(panel), fan), "the panel let the fan go")
assert(#hardwired(panel) == 3, "and holds the other three: " .. #hardwired(panel))
t.ui_close(p)
t.tick()

-- ---------------------------------------------------------------
-- 4. AND HANDS IT BACK. Release the fan at the console and the wire
--    takes it again on the next pass -- nobody re-wired anything, and
--    the panel never stopped feeding it. A device released from a
--    console falls to the panel behind it rather than off the network
--    altogether.
-- ---------------------------------------------------------------
t.move(p, "west")
t.run_ticks(5)
t.move(p, "west")
t.run_ticks(5)
t.click(p, 7, 1, assert(t.target_at(p, 7, 1)))
t.tick()
ui_controls.toggle(p, "link_drop", fan)
t.tick()
assert(row_for(ui_controls.state(p), "link_drop", fan) == nil, "the console let it go")
t.ui_close(p)
t.tick()
t.run_seconds(3)
t.run_seconds(3)

t.move(p, "east")
t.run_ticks(5)
t.move(p, "east")
t.run_ticks(5)
t.click(p, 9, 1, assert(t.target_at(p, 9, 1)))
t.tick()
panel = ui_controls.state(p)
assert(holds(hardwired(panel), fan), "and the wire has it back")
assert(#hardwired(panel) == 4, "the room is whole again: " .. #hardwired(panel))
