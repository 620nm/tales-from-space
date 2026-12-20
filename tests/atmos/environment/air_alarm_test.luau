local laptop = require("@helpers/laptop")
local power = require("@helpers/power")
local ui_controls = require("@helpers/ui_controls")

-- THE AIR ALARM: one wall box that a room's plumbing answers to.
--
-- tg gives a vent pump no window at all. Its direction, its pressure
-- check and its two bounds are written by the AREA's air alarm
-- (`vent_pump.dm:24-30`), and the alarm finds what it drives by area
-- and nothing else (`my_area.air_vents`, `my_area.air_scrubbers`,
-- code/modules/atmospherics/machinery/air_alarm/_air_alarm.dm:315,332).
--
-- This engine has no areas, so the alarm is a HUB on the device forest
-- and the room's machines JOIN it. What that buys is asserted here and
-- nowhere else:
--
--   * an alarm holding nothing proxies nothing;
--   * a joined machine's whole settings pane appears under the alarm,
--     in an explicit control panel named for the machine and its address;
--   * a dial turned on the ALARM is the machine's dial;
--   * the machine's own casing goes read-only and says who has it;
--   * a lock over the alarm takes every one of those away again;
--   * and the class word keeps the comms boxes out of all of it.
--
-- What a vent DOES with a setpoint is vent_panel_test.luau's; who may
-- join what is network_test.luau's. This file is the seam between them.

local ONE_ATM = 101.325
local TUNED = 150.0

-- UI labels are tagged: `plain` carries display text; `keyed` carries a
-- namespaced reference and args. Assertions keep those shapes distinct.
local function near(a: number, b: number, slack: number, what: string)
    assert(math.abs(a - b) < slack, what .. ": " .. tostring(a) .. " vs " .. tostring(b))
end

-- The document's own node on its network: `address` or `state`.
local function link(ui: ui_controls.Record, key: string): string?
    if ui.link == nil then
        return nil
    end
    local value = ui_controls.record(ui.link)[key]
    if key == "state" then
        return ui_controls.label_reference(value, "structural")
    end
    return ui_controls.text(value)
end

local function rows(ui: ui_controls.Record, field)
    local out: { ui_controls.Record } = {}
    for _, row in ipairs(ui_controls.rows(ui.toggles or {})) do
        if row.field == field then
            out[#out + 1] = row
        end
    end
    return out
end

local function dial(ui: ui_controls.Record, field: string): ui_controls.Record?
    local address, prop = field:match("^([^/]+)/(.+)$")
    if address == nil or prop == nil then
        return nil
    end
    for _, panel in ipairs(ui_controls.linked(ui)) do
        if panel.address == address and type(panel.live) == "table" then
            local live_prop = ui_controls.record(panel.live)[prop]
            if type(live_prop) == "table" then
                return ui_controls.record(live_prop)
            end
        end
    end
    return nil
end

-- The explicit identity of a named machine's linked control panel.
local function proxied(ui: ui_controls.Record, name: string): (string?, string?)
    for _, panel in ipairs(ui_controls.linked(ui)) do
        local panel_name = ui_controls.text(panel.name)
        if panel_name == name then
            return panel_name, ui_controls.text(panel.address)
        end
    end
    return nil, nil
end

-- Every linked endpoint disclosed on the alarm's `live.linked` feed.
local function scoped(ui: ui_controls.Record): { ui_controls.Record }
    return ui_controls.linked(ui)
end

-- ---------------------------------------------------------------
-- THE BENCH. A plated room with the plumbing on show: a vent fed by a
-- pump off a canister, a scrubber on a waste main, and along the same
-- wall the two boxes that are NOT atmospherics -- an access point and
-- a transceiver, both live, both unjoined, both well inside the
-- alarm's reach. They are the class test, and they are here
-- rather than in a second bench because "in range and refused anyway"
-- is the only thing worth asserting about them.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "air alarm bench",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'a': (composition: (components: [(component: "station_base")])),
        'g': (composition: (components: [(component: "station_base")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            // One socket in the middle of the room, because three of the five
            // devices here hang on a CORD rather than on the cable under them
            // and a mount out of cord range is a mount with no address
            // (docs/POWER.md).
            rows: [
                "################",
                "#..............#",
                "#.......o......#",
                "#............ag#",
                "################",
            ],
            items: [(7, 2, "id_engineering"), (9, 2, "laptop")],
            // The waste main runs out under the west wall, so the scrubber has
            // somewhere to put what it takes (tests/room_devices_test.luau).
            conduits: [
                (x: 0, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 1, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 13, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 14, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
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
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 10, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 13, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (7, 2, "player_spawn"),
                (2, 1, "vent", { "channel": "l3" }),
                (3, 1, "pump", "running", { "dir": "west", "target_kpa": 900.0 }),
                (4, 1, "connector_port", { "pipe": "west" }),
                (4, 1, "canister", { "blend": "canister_air" }),
                (2, 2, "air_scrubber"),
                // The card is spelled out rather than left to the socket's
                // default, because this box is nothing at all without one and a
                // bench should say so (docs/map-properties/placements.md,
                // "Sockets").
                (6, 1, "air_alarm", { "access": "station.engineering", "device_link_1": "network_card", "mount": "north" }),
                (9, 1, "access_point", { "mount": "north" }),
                (13, 3, "apc"),
            ],
            machines: [(11, 1, "transceiver")],
        ),
    ],
    blends: {
        "canister_air": (rows: [("o2", 392.86967015394526), ("n2", 1477.93828296008)], temperature_k: 293.15, amount: per_m3),
    },

)]==],
    7
)

t.set_environment({ sink_k = 293.15, insolation = 0 })
local p = t.join()
t.tick()
t.run_seconds(1)

-- Every machine on this bench stands on the north row and every walk
-- is along the south one, so the crewman is always a step away from
-- whatever they are about to touch. Reach is real here: a panel is
-- something you open by standing at the box.
local function walk_to(x)
    for _ = 1, 24 do
        local at = t.pos(p)
        if at == x then
            return
        end
        local direction: "east" | "west" = if at < x then "east" else "west"
        t.move(p, direction)
        t.run_ticks(4)
    end
    error("could not walk to x=" .. x .. ", stuck at " .. t.pos(p))
end

local function open(x, y, id)
    t.ui_close(p)
    t.tick()
    walk_to(x)
    t.click(p, x, y, assert(t.target_at(p, x, y, id)))
    t.tick()
    local panel = ui_controls.state(p)
    assert(
        panel ~= nil,
        tostring(id or "the machine") .. " at " .. x .. "," .. y .. " wears a panel"
    )
    return panel
end

-- ---------------------------------------------------------------
-- 1. THE TWO BOXES THAT ARE NOT ATMOSPHERICS, first, because their
--    addresses are what the rest of the file needs to prove a
--    NEGATIVE. Both draw the `link` module, so both print their own
--    address to anybody standing at them -- an identifier and never a
--    credential (docs/devices/addresses.md).
-- ---------------------------------------------------------------
-- The access point answers only a held laptop; its lock screen still
-- prints the address.
walk_to(9)
laptop.ready(p, 9, 2)
local point =
    link(assert(laptop.connect(p, 9, 1, "access_point"), "the laptop connects"), "address")
laptop.close(p)
t.drop(p)
t.run_ticks(2)
assert(point ~= nil and #point == 17, "the access point has an address: " .. tostring(point))
-- A machine rather than a structure, so the hit-test names the tile and
-- not an id (tests/network_test.luau's router).
local relay = link(open(11, 1, nil), "address")
assert(relay ~= nil and #relay == 17, "and so does the transceiver: " .. tostring(relay))
assert(relay ~= point, "two boxes, two addresses")

-- ---------------------------------------------------------------
-- 2. A SHUT ALARM PROXIES NOTHING.
--
-- It is a hub with a card in it, so it has an address and a state; it
-- holds nobody, so there is nothing to draw. The reach pane is not
-- "empty rows": it is NO SECTION AT ALL, which is the difference
-- between a console reporting an empty room and a console that has not
-- been given one.
-- ---------------------------------------------------------------
local panel = open(6, 1, "air_alarm")
local alarm = link(panel, "address")
assert(alarm ~= nil and #alarm == 17, "the alarm's own address is on it: " .. tostring(alarm))
assert(link(panel, "state") == "link.state.online", "a hub tops its own tree")
assert(not rows(panel, "link_lock")[1].on, "and a fresh boot finds every lock shut")
assert(proxied(panel, "air vent") == nil, "and no machine is drawn under it")
assert(#scoped(panel) == 0, "not one row on it belongs to something else")

-- ---------------------------------------------------------------
-- 3. THE CLAIM OPENS IT, AND WHAT IT OFFERS IS ATMOSPHERICS ONLY.
--
-- Three machines stand inside the alarm's reach with a setting worth turning
-- -- the vent, the pump feeding it and the scrubber -- and so do two
-- network boxes. `accepts = { "atmos" }` is the whole difference: a
-- refused class is not a refused PRESS, it is never offered, so a
-- crewman reading this panel is not told what they may not have
-- (docs/content-schema/link.md).
-- ---------------------------------------------------------------
t.ui_close(p)
t.tick()
walk_to(7)
t.click(p, 7, 2, assert(t.target_at(p, 7, 2, "id_engineering")))
t.run_ticks(2)
assert(t.hands(p).held == "id_engineering", "the engineering ID is in hand")

panel = open(6, 1, "air_alarm")
ui_controls.toggle(p, "link_lock")
t.tick()
panel = ui_controls.state(p)
assert(rows(panel, "link_lock")[1].on, "the engineering access opens it")

local candidates: { string } = {}
for _, row in ipairs(rows(panel, "link_join")) do
    candidates[#candidates + 1] = ui_controls.text(row.option)
    assert(row.option ~= point, "the access point is not on offer: wrong class")
    assert(row.option ~= relay, "and neither is the transceiver")
end
assert(#candidates == 3, "the vent, the pump and the scrubber, and nothing else: " .. #candidates)

-- Undisclosed rows cannot generate a player gesture.
local before = #t.ledger_rows("link_denied")
assert(not pcall(function()
    ui_controls.toggle(p, "link_join", point)
end), "access point has no rendered join control")
t.tick()
assert(not pcall(function()
    ui_controls.toggle(p, "link_join", relay)
end), "transceiver has no rendered join control")
t.tick()
panel = ui_controls.state(p)
assert(#rows(panel, "link_drop") == 0, "neither box is on the alarm")
for _, row in ipairs(rows(panel, "link_join")) do
    assert(row.option ~= point and row.option ~= relay, "and neither is on offer after the press")
end
assert(
    #t.ledger_rows("link_denied") == before,
    "a press no row owns is not a gesture, so there was nothing to refuse"
)

-- ---------------------------------------------------------------
-- 4. THE JOIN, AND THE ROOM APPEARS ON THE CONSOLE.
--
-- One explicit control panel per machine, carrying the machine name AND
-- its address, because two vents in one room are told apart by that pair
-- and a round log names only the address.
-- ---------------------------------------------------------------
for _, mac in ipairs(candidates) do
    ui_controls.toggle(p, "link_join", mac)
    t.tick()
end
panel = ui_controls.state(p)
assert(#rows(panel, "link_drop") == 3, "the alarm holds all three")

local vent_name, vent = proxied(panel, "air vent")
assert(vent_name == "air vent" and vent ~= nil, "the vent carries its explicit identity")
assert(#vent == 17, "the control panel carries its address: " .. vent)
local scrubber_name, scrubber = proxied(panel, "air scrubber")
assert(scrubber_name == "air scrubber" and scrubber ~= nil, "and the scrubber carries its explicit identity")
local pump_name = proxied(panel, "pump")
assert(pump_name == "pump", "and the pump carries its explicit identity")
assert(proxied(panel, "radio transceiver") == nil, "the transceiver is in nobody's reach")

-- ---------------------------------------------------------------
-- 5. A DIAL ON THE ALARM IS THE VENT'S DIAL.
--
-- The whole point of the box, in one press. The row key is the
-- machine's address and the machine's own field name, so the alarm
-- invents no vocabulary: `target_kpa` here is `target_kpa` there.
-- ---------------------------------------------------------------
local key = vent .. "/target_kpa"
near(
    ui_controls.number(assert(dial(panel, key)).value),
    ONE_ATM,
    0.001,
    "the vent opens on tg's external_pressure_bound"
)

ui_controls.set(p, vent .. "/siphon_above_kpa", 200.0)
t.run_seconds(0.6)
ui_controls.set(p, key, TUNED)
t.run_ticks(2)
panel = ui_controls.state(p)
near(
    ui_controls.number(assert(dial(panel, key)).value),
    TUNED,
    0.001,
    "and the alarm moved it to a hundred and fifty"
)
-- The proxy reuses the vent module's own `apply`, so the row is the
-- one a hand on the casing would have left and names the MACHINE
-- rather than the console (sim/ui/settings/vent.rs).
local turned = t.ledger_rows("machine_setpoint")
local moved = false
for _, row in ipairs(turned) do
    if row.field == "target_kpa" and math.abs(ui_controls.number(row.value) - TUNED) < 0.001 then
        moved = true
    end
end
assert(
    moved,
    "a press through the proxy lands on the record like any other: " .. #turned .. " rows"
)

-- ---------------------------------------------------------------
-- 5b. REMOTE FILTER CAP (16) AND FORGED REMOTE PAYLOAD HARDENING.
-- ---------------------------------------------------------------
local errs_before = #t.script_errors()
local refused_before = #t.ledger_rows("script_effect_refused")
local scrubber_entry: ui_controls.Record? = nil
for _, entry in ipairs(ui_controls.linked(ui_controls.state(p))) do
    if entry.address == scrubber then
        scrubber_entry = entry
        break
    end
end
local sfilter = ui_controls.record(assert(ui_controls.record(assert(scrubber_entry).live).filter))
local soptions = sfilter.options :: { string }
local selected_map: { [string]: boolean } = {}
local selected_count = 0
for _, held in ipairs(sfilter.value :: { string }) do
    selected_map[held] = true
    selected_count += 1
end
local extra_gas: string? = nil
for _, opt in ipairs(soptions) do
    if not selected_map[opt] then
        if selected_count < 16 then
            ui_controls.toggle(p, assert(scrubber) .. "/filter", opt)
            t.run_seconds(0.6)
            selected_map[opt] = true
            selected_count += 1
        elseif extra_gas == nil then
            extra_gas = opt
        end
    end
end
assert(extra_gas ~= nil, "scrubber has a 17th gas option beyond cap")
ui_controls.toggle(p, assert(scrubber) .. "/filter", extra_gas)
t.run_seconds(0.6)
local latest_scrubber: ui_controls.Record? = nil
for _, entry in ipairs(ui_controls.linked(ui_controls.state(p))) do
    if entry.address == scrubber then
        latest_scrubber = entry
        break
    end
end
local final_filter = ui_controls.record(assert(ui_controls.record(assert(latest_scrubber).live).filter)).value :: { string }
assert(#final_filter == 16, "remote 17th filter click stays capped at 16: " .. #final_filter)
assert(#t.script_errors() == errs_before, "remote 17th filter click raises zero script errors")
assert(#t.ledger_rows("script_effect_refused") == refused_before, "remote 17th filter click emits zero refusals")

-- Pure resolver checks for forged keys, non-remote properties, unknown options,
-- 17th filter cap, and non-finite numeric strings.
local pipe_panel = t.content_module("pipe_panel") :: any
local sixteen: { string } = {}
local seventeen_opts: { string } = {}
for i = 1, 17 do
    local g = "g" .. tostring(i)
    table.insert(seventeen_opts, g)
    if i <= 16 then
        table.insert(sixteen, g)
    end
end
local sample_now = {
    on = { value = false },
    overclocked = { value = false },
    powered = { value = true },
    line_kpa = { value = 101.3, min = 0, max = 5000 },
    controller = { value = nil },
    service = { value = "1", options = { "1", "5", "9" } },
    filter = { value = sixteen, options = seventeen_opts },
    rate_lps = { value = 50, min = 0, max = 200 },
}
for _, bad_key in ipairs({ "overclocked", "powered", "line_kpa", "controller", "rate_lps", "bogus" }) do
    assert(pipe_panel.resolve_remote_write("remote_toggle", bad_key, nil, sample_now) == nil, `remote_toggle rejects {bad_key}`)
end
for _, bad_key in ipairs({ "overclocked", "powered", "line_kpa", "on", "bogus" }) do
    assert(pipe_panel.resolve_remote_write("remote_set", bad_key, "10", sample_now) == nil, `remote_set rejects {bad_key}`)
end
assert(pipe_panel.resolve_remote_write("remote_choice", "filter", "not_a_gas", sample_now) == nil, "unknown remote filter option rejected")
assert(pipe_panel.resolve_remote_write("remote_choice", "filter", "g17", sample_now) == nil, "17th remote filter substance rejected")
local shrunk = assert(pipe_panel.resolve_remote_write("remote_choice", "filter", "g1", sample_now))
assert(#shrunk.filter == 15, "deselecting from 16 succeeds with 15")
assert(pipe_panel.resolve_remote_write("remote_choice", "service", "99", sample_now) == nil, "unknown remote service rejected")
assert(pipe_panel.resolve_remote_write("remote_choice", "service", "1", sample_now) == nil, "unchanged remote service skipped")
assert(pipe_panel.resolve_local_write("filter", "not_a_gas", sample_now) == nil, "unknown local filter option rejected")
assert(pipe_panel.resolve_local_write("filter", "g17", sample_now) == nil, "17th local filter substance rejected")
for _, bad_num in ipairs({ "nan", "inf", "-inf", "1e400", "abc" }) do
    assert(pipe_panel.resolve_remote_write("remote_set", "rate_lps", bad_num, sample_now) == nil, `remote_set rejects {bad_num}`)
    assert(pipe_panel.resolve_local_write("rate_lps", bad_num, sample_now) == nil, `local_write rejects {bad_num}`)
end

-- ---------------------------------------------------------------
-- 6. AND THE VENT'S OWN CASING IS READ-ONLY.
--
-- This is the half that makes the console mean something. A machine
-- somebody else is driving must not also be a machine a passer-by
-- reaches down and re-sets, and it must SAY who has it -- an address
-- being the only thing anybody can act on afterwards.
-- ---------------------------------------------------------------
local casing = open(2, 1, "vent")
local controller = ui_controls.record(assert(ui_controls.live(casing).controller, "it names who controls it"))
assert(
    controller.value == alarm,
    "and names the box that has it: " .. tostring(controller.value)
)
assert(ui_controls.node(p, "/controlled") ~= nil, "the casing draws the remote-control notice")
assert(ui_controls.node(p, "/toggle/on/switch").disabled == true, "a paired vent disables its local switch")
assert(ui_controls.node(p, "/set/target_kpa/value").disabled == true, "and its local dials too")

-- ---------------------------------------------------------------
-- 7. LOCK IT AGAIN AND THE ROOM GOES AWAY WITH THE ROSTER.
--
-- A shut lock hides the alarm's members, and the proxied machines ARE
-- its members: hiding one and drawing the other would be a lock that
-- protects a list and hands over the controls it names
-- (docs/tgui/modules.md).
-- ---------------------------------------------------------------
panel = open(6, 1, "air_alarm")
ui_controls.toggle(p, "link_lock")
t.tick()
panel = ui_controls.state(p)
assert(not rows(panel, "link_lock")[1].on, "the alarm is shut again")
assert(proxied(panel, "air vent") == nil, "and the room is off the console")
assert(dial(panel, key) == nil, "with no dial left to turn")
assert(link(panel, "address") == alarm, "the address stays: it was never the secret")

-- ---------------------------------------------------------------
-- 8. AND THE BOX SAYS ALL OF THIS FROM ACROSS THE ROOM.
--
-- tg draws this panel shut with a teal lamp over it and draws NO lamp
-- at all while it is unpowered, broken or shorted
-- (_air_alarm.dm:557, :526-527). The engine derives two states off
-- the cord and the forest and they land on exactly those two pictures,
-- so a crewman walking past reads "this room's console is dead" without
-- opening anything (`appearance.device`,
-- docs/content-schema/appearance.md).
--
-- The face is a MOUNT face throughout: the box is hung north and stays
-- hung north through every swap, which is the half a flat picture would
-- silently break.
-- ---------------------------------------------------------------
t.ui_close(p)
t.tick()
assert(
    assert(t.structure_at(6, 1)).sprite == "air_alarm_lit_n",
    "fed and on the air, so the lamp is on: " .. tostring(assert(t.structure_at(6, 1)).sprite)
)
assert(
    assert(t.structure_at(9, 1)).sprite == "access_point_n",
    "and the comms box beside it draws standby: " .. tostring(assert(t.structure_at(9, 1)).sprite)
)

-- Drop the supply. Both boxes hang on cords off the one socket in the
-- middle of the room, so both go dark together -- and they go dark by
-- two different pictures, because each names its own art.
power.cut({ { 14, 3 } }, { { 13, 3 } })
t.run_seconds(2)
assert(
    assert(t.structure_at(6, 1)).sprite == "air_alarm_n",
    "a dead cord is tg's no-lamp face: " .. tostring(assert(t.structure_at(6, 1)).sprite)
)
assert(
    assert(t.structure_at(9, 1)).sprite == "access_point_off_n",
    "and the comms box wears its own: " .. tostring(assert(t.structure_at(9, 1)).sprite)
)
