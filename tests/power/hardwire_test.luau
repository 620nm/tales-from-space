local laptop = require("@helpers/laptop")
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
-- the cable itself, and an access point with a card of its own. Nobody
-- joins anything; the wire does all of it. Both fans are nearer the wire
-- than the access point, so neither goes to that by itself.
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
                (7, 1, "access_point", { "device_link_1": "network_card" }),
                (9, 1, "apn"),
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
            items: [(8, 2, "laptop")],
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
--    access point with its own card are all under it, each drawn as
--    wired in rather than as something to let go of.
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
-- 3. A HUB MAY STILL TAKE ONE. The access point is a hub two tiles
--    from the fan on the cable, and that fan is on its candidate list
--    despite already being bound: what the wire sewed is exactly what
--    an engineer is allowed to move (../lunatic/docs/devices/joining.md).
--    The FITTING is not, and never will be. An access point answers a
--    held laptop and nothing else.
-- ---------------------------------------------------------------
t.move(p, "west")
t.run_ticks(5)
t.move(p, "west")
t.run_ticks(5)
laptop.ready(p, 8, 2)
laptop.connect(p, 7, 1, "access_point")
laptop.unlock(p)
t.run_ticks(2)
local hub = laptop.ui(p)
local hub_mac = ui_controls.text(ui_controls.record(hub.link).address)
assert(holds(members, hub_mac), "the access point is one of the four")

-- The panel above it is a row with no press: it is already the access point's
-- parent, and a hub with no `accepts` hides nothing by class.
local above = row_for(hub, "link_join", panel_mac)
assert(
    above == nil or ui_controls.unavailable(above) ~= nil,
    "the panel above it is nothing a press takes"
)
local fitting: string? = nil
local fan: string? = nil
for _, held in members do
    local offer = row_for(hub, "link_join", held)
    if offer ~= nil then
        assert(ui_controls.unavailable(offer) == nil, "a fan on the wire is there to be taken")
        fan = fan or held
    elseif held ~= hub_mac then
        assert(fitting == nil, "only the fitting is on nobody's list")
        fitting = held
    end
end
assert(fitting ~= nil, "one member is on nobody's list")
local taken = assert(fan, "the access point has something to take")
laptop.toggle(p, "link_join", taken)
t.tick()
hub = laptop.ui(p)
assert(row_for(hub, "link_drop", taken) ~= nil, "the access point holds it now")
assert(row_for(hub, "link_join", taken) == nil, "and no longer offers it")
laptop.close(p)
t.drop(p)
t.run_ticks(2)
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
assert(not holds(hardwired(panel), taken), "the panel let the fan go")
assert(#hardwired(panel) == 3, "and holds the other three: " .. #hardwired(panel))
t.ui_close(p)
t.tick()

-- ---------------------------------------------------------------
-- 4. AND HANDS IT BACK. Release the fan at the access point and the wire
--    takes it again on the next pass -- nobody re-wired anything, and
--    the panel never stopped feeding it. A device released from a
--    hub falls to the panel behind it rather than off the network
--    altogether.
-- ---------------------------------------------------------------
t.move(p, "west")
t.run_ticks(5)
t.move(p, "west")
t.run_ticks(5)
laptop.take(p, 7, 2)
laptop.connect(p, 7, 1, "access_point")
laptop.toggle(p, "link_drop", taken)
t.tick()
assert(row_for(laptop.ui(p), "link_drop", taken) == nil, "the access point let it go")
laptop.close(p)
t.drop(p)
t.run_ticks(2)
t.run_seconds(3)
t.run_seconds(3)

t.move(p, "east")
t.run_ticks(5)
t.move(p, "east")
t.run_ticks(5)
t.click(p, 9, 1, assert(t.target_at(p, 9, 1)))
t.tick()
panel = ui_controls.state(p)
assert(holds(hardwired(panel), taken), "and the wire has it back")
assert(#hardwired(panel) == 4, "the room is whole again: " .. #hardwired(panel))
