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
                (13, 3, "apn"),
            ],
            machines: [(11, 1, "transceiver")],
        ),
    ],
    roof: [
        "................",
        "................",
        "................",
        "................",
        "................",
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

-- ---------------------------------------------------------------
-- 9. PURE AIR ALARM POLICY: TG TLV TABLES, PRESETS, PARSERS, AND
--    MODE WRITES (`content/lib/atmos/air_alarm_policy.luau`).
-- ---------------------------------------------------------------
local alarm_policy = t.content_module("atmos/air_alarm_policy") :: any

-- Default TLV rows and presets (`air_alarm_thresholds.dm:66-117`).
local p_std = alarm_policy.default_tlv("pressure", "standard")
near(p_std.hazard_min, 20, 1e-6, "standard pressure hazard_min")
near(p_std.warning_min, 50, 1e-6, "standard pressure warning_min")
near(p_std.warning_max, 325, 1e-6, "standard pressure warning_max")
near(p_std.hazard_max, 550, 1e-6, "standard pressure hazard_max")

local t_std = alarm_policy.default_tlv("temperature", "standard")
near(t_std.hazard_min, 270.15, 1e-6, "standard temp hazard_min")
near(t_std.warning_min, 280.15, 1e-6, "standard temp warning_min")
near(t_std.warning_max, 313.15, 1e-6, "standard temp warning_max")
near(t_std.hazard_max, 340.15, 1e-6, "standard temp hazard_max")

local o2_std = alarm_policy.default_tlv("o2", "standard")
near(o2_std.hazard_min, 16, 1e-6, "o2 hazard_min")
near(o2_std.warning_min, 19, 1e-6, "o2 warning_min")
assert(o2_std.warning_max == -1 and o2_std.hazard_max == -1, "o2 has no upper bound")

local co2_std = alarm_policy.default_tlv("co2", "standard")
assert(co2_std.warning_min == -1 and co2_std.hazard_min == -1, "co2 has no lower bound")
near(co2_std.warning_max, 5, 1e-6, "co2 warning_max")
near(co2_std.hazard_max, 10, 1e-6, "co2 hazard_max")

for _, poison in alarm_policy.DANGEROUS_GASES do
    local row = alarm_policy.default_tlv(poison, "standard")
    near(row.warning_max, 0.2, 1e-6, poison .. " dangerous warning_max")
    near(row.hazard_max, 0.5, 1e-6, poison .. " dangerous hazard_max")
end
for _, ignored_gas in { "n2", "water", "iodine" } do
    local row = alarm_policy.default_tlv(ignored_gas, "standard")
    assert(
        row.warning_min == -1
            and row.hazard_min == -1
            and row.warning_max == -1
            and row.hazard_max == -1,
        ignored_gas .. " defaults to no_checks"
    )
end

local t_cold = alarm_policy.default_tlv("temperature", "cold_room")
near(t_cold.hazard_min, 219.15, 1e-6, "cold_room temp hazard_min")
near(t_cold.warning_min, 239.15, 1e-6, "cold_room temp warning_min")
near(t_cold.warning_max, 279.15, 1e-6, "cold_room temp warning_max")
near(t_cold.hazard_max, 299.15, 1e-6, "cold_room temp hazard_max")
local p_cold = alarm_policy.default_tlv("pressure", "cold_room")
near(p_cold.hazard_min, ONE_ATM * 0.8, 1e-4, "cold_room pressure hazard_min")
near(p_cold.hazard_max, ONE_ATM * 1.2, 1e-4, "cold_room pressure hazard_max")
local t_kitchen = alarm_policy.default_tlv("temperature", "kitchen")
near(t_kitchen.warning_min, 239.15, 1e-6, "kitchen temp warning_min")
near(t_kitchen.hazard_max, 340.15, 1e-6, "kitchen temp hazard_max")
local p_nocheck = alarm_policy.default_tlv("pressure", "no_checks")
assert(p_nocheck.hazard_min == -1 and p_nocheck.hazard_max == -1, "no_checks ignores pressure")

-- Inclusive TLV boundary checks (`air_alarm_thresholds.dm:22-32`).
assert(alarm_policy.check_value(p_std, 20.0) == "hazard", "inclusive hazard_min")
assert(alarm_policy.check_value(p_std, 20.1) == "warning", "above hazard_min is warning")
assert(alarm_policy.check_value(p_std, 50.0) == "warning", "inclusive warning_min")
assert(alarm_policy.check_value(p_std, 50.1) == "none", "inside nominal band")
assert(alarm_policy.check_value(p_std, 325.0) == "warning", "inclusive warning_max")
assert(alarm_policy.check_value(p_std, 550.0) == "hazard", "inclusive hazard_max")
assert(alarm_policy.check_value(p_nocheck, 0.0) == "none", "TLV_VALUE_IGNORE disables checks")

-- Matter evaluation: gas-only denominator, absent O2 detection, and warnings.
local eval_ok = alarm_policy.evaluate_matter({
    pressure_kpa = 101.325,
    temp_k = 293.15,
    moles = 100.0,
    contents = { o2 = { gas = 21.0 }, n2 = { gas = 79.0 } },
}, nil, "standard")
assert(eval_ok.danger == "none" and eval_ok.warning_key == nil, "normal air is calm")

local eval_liquid = alarm_policy.evaluate_matter({
    pressure_kpa = 101.325,
    temp_k = 293.15,
    moles = 5000.0,
    contents = { o2 = { gas = 21.0 }, n2 = { gas = 79.0 }, water = { liquid = 4900.0 } },
}, nil, "standard")
assert(eval_liquid.danger == "none", "condensed liquid moles do not dilute gas partial pressures")

local eval_n2_only = alarm_policy.evaluate_matter({
    pressure_kpa = 101.325,
    temp_k = 293.15,
    moles = 100.0,
    contents = { n2 = { gas = 100.0 } },
}, nil, "standard")
assert(eval_n2_only.danger == "hazard", "absent O2 in pressurized room triggers hazard")

local eval_co2_warn = alarm_policy.evaluate_matter({
    pressure_kpa = 100.0,
    temp_k = 293.15,
    moles = 100.0,
    contents = { o2 = { gas = 22.0 }, n2 = { gas = 72.0 }, co2 = { gas = 6.0 } },
}, nil, "standard")
assert(eval_co2_warn.danger == "warning", "6 kPa CO2 triggers minor warning")

local eval_plasma_warn = alarm_policy.evaluate_matter({
    pressure_kpa = 100.0,
    temp_k = 293.15,
    moles = 100.0,
    contents = { o2 = { gas = 22.0 }, n2 = { gas = 77.7 }, plasma = { gas = 0.3 } },
}, nil, "standard")
assert(eval_plasma_warn.danger == "warning", "0.3 kPa plasma triggers minor warning")

local eval_plasma_haz = alarm_policy.evaluate_matter({
    pressure_kpa = 100.0,
    temp_k = 293.15,
    moles = 100.0,
    contents = { o2 = { gas = 22.0 }, n2 = { gas = 77.4 }, plasma = { gas = 0.6 } },
}, nil, "standard")
assert(eval_plasma_haz.danger == "hazard", "0.6 kPa plasma triggers major hazard")

-- All eight tg pressure/temperature hazard warnings (`_air_alarm.dm:602-624`).
local wk = alarm_policy.WARNING_KEYS
assert(alarm_policy.warning_key_for(p_std, t_std, 10, 250) == wk.low_pressure_low_temp, "low P + low T")
assert(alarm_policy.warning_key_for(p_std, t_std, 10, 360) == wk.low_pressure_high_temp, "low P + high T")
assert(alarm_policy.warning_key_for(p_std, t_std, 600, 360) == wk.high_pressure_high_temp, "high P + high T")
assert(alarm_policy.warning_key_for(p_std, t_std, 600, 250) == wk.high_pressure_low_temp, "high P + low T")
assert(alarm_policy.warning_key_for(p_std, t_std, 10, 293) == wk.low_pressure, "low P only")
assert(alarm_policy.warning_key_for(p_std, t_std, 600, 293) == wk.high_pressure, "high P only")
assert(alarm_policy.warning_key_for(p_std, t_std, 101, 250) == wk.low_temp, "low T only")
assert(alarm_policy.warning_key_for(p_std, t_std, 101, 360) == wk.high_temp, "high T only")

-- Threshold command parsing & mutation.
local parsed_set = assert(alarm_policy.parse_threshold_set("pressure warning_min 80"))
assert(parsed_set.metric == "pressure" and parsed_set.bound == "warning_min" and parsed_set.value == 80, "set parses")
local parsed_off = assert(alarm_policy.parse_threshold_set("o2 hazard_min off"))
assert(parsed_off.value == -1, "off maps to TLV_VALUE_IGNORE")
assert(alarm_policy.parse_threshold_set("pressure warning_min -99") == nil, "negative value rejected")
assert(alarm_policy.parse_threshold_set("pressure bogus 10") == nil, "unknown bound rejected")
assert(alarm_policy.parse_threshold_set("pressure warning_min nan") == nil, "NaN rejected")
local ov = alarm_policy.apply_threshold_edit({}, parsed_set, "standard")
near(ov.pressure.warning_min, 80, 1e-6, "override stored")
local parsed_rst = assert(alarm_policy.parse_threshold_reset("pressure warning_min"))
ov = alarm_policy.apply_threshold_edit(ov, parsed_rst, "standard")
assert(ov.pressure == nil, "reset back to default prunes override row")

-- Vent & scrubber mode property mapping, including unclipped rank-2 max_kpa
-- and skipping liquid-only sumps (`floor_kpa == nil`).
local vent_now_clipped = {
    on = { value = true },
    release_below_kpa = { value = ONE_ATM, min = 0, max = ONE_ATM },
    target_kpa = { value = ONE_ATM, min = ONE_ATM, max = 109.431 },
    siphon_above_kpa = { value = 109.431, min = ONE_ATM, max = 4500.0 },
}
local vent_draft = assert(alarm_policy.vent_values_for_mode("draft", vent_now_clipped))
near(vent_draft.target_kpa, ONE_ATM * 2, 1e-4, "draft uses unclipped rank-2 ceiling")
near(vent_draft.release_below_kpa, ONE_ATM * 2, 1e-4, "draft release_below_kpa = 2 atm")
near(vent_draft.siphon_above_kpa, ONE_ATM * 2 * 1.08, 1e-3, "draft dead band scales")
local vent_refill = assert(alarm_policy.vent_values_for_mode("refill", vent_now_clipped))
near(vent_refill.target_kpa, ONE_ATM * 3, 1e-4, "refill targets 3 atm")
local vent_flood = assert(alarm_policy.vent_values_for_mode("flood", vent_now_clipped))
near(vent_flood.target_kpa, 4500.0, 1e-4, "flood opens to full ceiling")
local vent_vsiphon = assert(alarm_policy.vent_values_for_mode("vent_siphon", vent_now_clipped))
assert(vent_vsiphon.on == true and vent_vsiphon.siphon_above_kpa == 0.0, "vent_siphon empties via vent")
for _, off_mode in { "cycle", "siphon", "panic_siphon", "off" } do
    local vw = assert(alarm_policy.vent_values_for_mode(off_mode, vent_now_clipped))
    assert(vw.on == false, off_mode .. " shuts vents off")
end

local all_gases = {
    "o2", "n2", "co2", "ammonia", "chlorine", "fluorine", "hcn", "hydrogen",
    "n2o", "plasma", "tritium", "uf6", "bromine", "ethane", "ethanol", "iodine",
    "methane", "water", "extra_19",
}
local scrub_now = {
    on = { value = true },
    whole_air = { value = true },
    floor_kpa = { value = 100.0, min = 0, max = 4500.0 },
    rate_lps = { value = 5.0, min = 0, max = 200.0 },
    service = { value = "1", options = { "1", "5", "9" } },
    filter = { value = { "co2" }, options = all_gases },
}
local sc_contam = assert(alarm_policy.scrubber_values_for_mode("contaminated", scrub_now))
assert(sc_contam.whole_air == false and sc_contam.service == "9", "contaminated widens sieve")
assert(#sc_contam.filter == 16, "contaminated caps filter at MAX_FILTER_SUBSTANCES (16)")
assert(table.find(sc_contam.filter, "o2") == nil and table.find(sc_contam.filter, "n2") == nil, "contaminated spares o2/n2")
assert(table.find(sc_contam.filter, "co2") ~= nil and table.find(sc_contam.filter, "plasma") ~= nil, "contaminated prioritizes co2 & poisons")
local sump_now = { on = { value = true }, whole_air = { value = true }, rate_lps = { value = 5.0, min = 0, max = 50.0 } }
assert(alarm_policy.scrubber_values_for_mode("panic_siphon", sump_now) == nil, "liquid sump pump skipped")
assert(alarm_policy.should_cycle_replace("cycle", 5.066) == true, "cycle auto-replaces below 0.05 atm")
assert(alarm_policy.should_cycle_replace("cycle", 5.067) == false, "cycle waits at or above 0.05 atm")
assert(alarm_policy.should_cycle_replace("siphon", 0.5) == false, "siphon does not auto-refill")

-- ---------------------------------------------------------------
-- 10. LIVE AIR ALARM MODES, REACH-PROXY ISOLATION, LOCK GATING,
--     AND CYCLE AUTO-REFILL.
-- ---------------------------------------------------------------
local function status_of(player: number, x: number, y: number): ui_controls.Record
    local target = assert(t.target_at(player, x, y, "air_alarm"), "air_alarm target visible")
    return ui_controls.record(t.field(target, "lunatic/tfs:air_alarm_status"))
end

local function linked_live(ui_state: ui_controls.Record, name: string): ui_controls.Record
    for _, panel_entry in ui_controls.linked(ui_state) do
        if ui_controls.text(panel_entry.name) == name then
            return ui_controls.record(panel_entry.live)
        end
    end
    error("missing linked panel for " .. name)
end

local function live_val(live_table: ui_controls.Record, prop: string): unknown
    return ui_controls.record(live_table[prop]).value
end

local function step_x(player: number, target_x: number)
    for _ = 1, 16 do
        local at_x = t.pos(player)
        if at_x == target_x then
            return
        end
        local dir: "east" | "west" = if at_x < target_x then "east" else "west"
        t.move(player, dir)
        t.run_ticks(4)
    end
    error("could not step to x=" .. target_x)
end

t.world(
    [==[(
    name: "air alarm modes bench",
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
            rows: [
                "##########",
                "#...#....#",
                "#.o.#..ag#",
                "##########",
            ],
            items: [(1, 2, "id_engineering")],
            conduits: [
                // Waste main (l2, 9 lengths = 0.83 m3 with port); scrubber claims (2, 1).
                (x: 0, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 0, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 1, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 2, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 4, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 5, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                (x: 6, y: 2, conduit: "pipe", channel: "l2", kind: "standard", facing: 15),
                // Supply main (l4) from canister in utility room into joined vent at (3, 1).
                (x: 4, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                (x: 5, y: 1, conduit: "pipe", channel: "l4", kind: "standard", facing: 15),
                // Power backbone (l2) and room circuit (l1).
                (x: 7, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "player_spawn"),
                (1, 1, "air_alarm", { "access": "station.engineering", "device_link_1": "network_card", "mount": "north" }),
                (2, 1, "air_scrubber", "scrubbing"),
                (3, 1, "vent"),
                // Unjoined sibling vent on the same APN; unpiped on l3 so it never
                // moves air during Cycle while remaining inspectable in-room.
                (3, 2, "vent", { "channel": "l3" }),
                (6, 1, "connector_port", { "channel": "l4", "pipe": "west" }),
                (6, 1, "canister", { "blend": "canister_air", "open": true }),
                (7, 2, "apn"),
            ],
            links: [(1, 1, 2, 1), (1, 1, 3, 1)],
        ),
    ],
    roof: [
        "..........",
        "..........",
        "..........",
        "..........",
    ],
    blends: {
        "canister_air": (rows: [("o2", 392.86967015394526), ("n2", 1477.93828296008)], temperature_k: 293.15, amount: per_m3),
    },
)]==],
    7
)

t.set_round_flag("lunatic/tfs:breathing", false)
t.set_environment({ sink_k = 293.15, insolation = 0 })
local mp = t.join()
t.tick()
t.run_seconds(1)

-- Boot settled to normal lamp and teal indicator light.
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_lit_n", "boot sprite is lit north mount")
local boot_light = assert(t.light_at(1, 1), "alarm indicator light exists")
assert(boot_light.lit and boot_light.color == "#00FFCC", "boot glow is normal teal")
local boot_status = status_of(mp, 1, 1)
assert(boot_status.mode == "filtering" and boot_status.danger == "none" and boot_status.preset == "standard", "boot status defaults")

-- Locked alarm refuses mode switches.
t.click(mp, 1, 2, assert(t.target_at(mp, 1, 2, "id_engineering")))
t.run_ticks(2)
t.click(mp, 1, 1, assert(t.target_at(mp, 1, 1, "air_alarm")))
t.run_ticks(2)
ui_controls.details(mp)
ui_controls.script_action(mp, "mode_off")
t.run_ticks(2)
assert(status_of(mp, 1, 1).mode == "filtering", "locked alarm refuses mode_off")

-- Unlock and drive every standard mode across the two joined machines.
ui_controls.toggle(mp, "link_lock")
t.run_ticks(2)
ui_controls.details(mp)

local function ledger_int(raw: unknown): number?
    if type(raw) == "number" then
        return raw
    end
    if type(raw) == "string" then
        return tonumber(raw)
    end
    return nil
end

local mode_ledger_before = #t.ledger_rows("lunatic/tfs:air_alarm_mode")
ui_controls.script_action(mp, "mode_off")
t.run_ticks(2)
local mstate = ui_controls.state(mp)
assert(status_of(mp, 1, 1).mode == "off", "mode switched to off")
assert(live_val(linked_live(mstate, "air vent"), "on") == false, "off shuts joined vent")
assert(live_val(linked_live(mstate, "air scrubber"), "on") == false, "off shuts joined scrubber")
local mode_rows = t.ledger_rows("lunatic/tfs:air_alarm_mode")
assert(#mode_rows == mode_ledger_before + 1, "mode switch recorded on ledger")
local last_mode_fields = ui_controls.record(mode_rows[#mode_rows].fields)
assert(last_mode_fields.mode == "off" and ledger_int(last_mode_fields.members) == 2, "ledger records mode and 2 joined members")

ui_controls.script_action(mp, "mode_draft")
t.run_ticks(2)
mstate = ui_controls.state(mp)
local vl = linked_live(mstate, "air vent")
local sl = linked_live(mstate, "air scrubber")
assert(status_of(mp, 1, 1).mode == "draft", "mode switched to draft")
assert(live_val(vl, "on") == true, "draft enables vent")
near(ui_controls.number(live_val(vl, "target_kpa")), ONE_ATM * 2, 0.01, "draft vent target = 2 atm")
near(ui_controls.number(live_val(vl, "release_below_kpa")), ONE_ATM * 2, 0.01, "draft vent release = 2 atm")
assert(live_val(sl, "on") == true and live_val(sl, "whole_air") == true, "draft sets scrubber to whole-air siphon")
near(ui_controls.number(live_val(sl, "floor_kpa")), 0.0, 0.01, "draft drops scrubber floor to 0")
near(ui_controls.number(live_val(sl, "rate_lps")), 200.0, 0.01, "draft sets scrubber rate to 200 L/s")
assert(live_val(sl, "service") == "1", "draft keeps scrubber single-tile")

ui_controls.script_action(mp, "mode_refill")
t.run_ticks(2)
mstate = ui_controls.state(mp)
vl = linked_live(mstate, "air vent")
sl = linked_live(mstate, "air scrubber")
assert(status_of(mp, 1, 1).mode == "refill", "mode switched to refill")
near(ui_controls.number(live_val(vl, "target_kpa")), ONE_ATM * 3, 0.01, "refill vent target = 3 atm")
assert(live_val(sl, "whole_air") == false and live_val(sl, "service") == "1", "refill returns scrubber to CO2 sieve")
near(ui_controls.number(live_val(sl, "floor_kpa")), 100.0, 0.01, "refill restores scrubber floor")

ui_controls.script_action(mp, "mode_contaminated")
t.run_ticks(2)
mstate = ui_controls.state(mp)
vl = linked_live(mstate, "air vent")
sl = linked_live(mstate, "air scrubber")
assert(status_of(mp, 1, 1).mode == "contaminated", "mode switched to contaminated")
near(ui_controls.number(live_val(vl, "target_kpa")), ONE_ATM, 0.01, "contaminated vent target = 1 atm")
assert(live_val(sl, "whole_air") == false and live_val(sl, "service") == "9", "contaminated widens scrubber")
near(ui_controls.number(live_val(sl, "rate_lps")), 200.0, 0.01, "contaminated scrubber runs at 200 L/s")
local contam_filter = live_val(sl, "filter") :: { string }
assert(#contam_filter == 16, "contaminated selects all 16 non-o2/n2 gases: " .. #contam_filter)
assert(table.find(contam_filter, "o2") == nil and table.find(contam_filter, "n2") == nil, "contaminated spares o2/n2")
assert(table.find(contam_filter, "co2") ~= nil and table.find(contam_filter, "plasma") ~= nil, "contaminated scrubs co2 and plasma")

ui_controls.script_action(mp, "mode_siphon")
t.run_ticks(2)
mstate = ui_controls.state(mp)
assert(live_val(linked_live(mstate, "air vent"), "on") == false, "siphon shuts vent")
assert(live_val(linked_live(mstate, "air scrubber"), "whole_air") == true, "siphon runs whole-air")
assert(live_val(linked_live(mstate, "air scrubber"), "service") == "1", "siphon keeps service = 1")

ui_controls.script_action(mp, "mode_panic_siphon")
t.run_ticks(2)
mstate = ui_controls.state(mp)
assert(live_val(linked_live(mstate, "air vent"), "on") == false, "panic_siphon shuts vent")
assert(live_val(linked_live(mstate, "air scrubber"), "whole_air") == true, "panic_siphon runs whole-air")
assert(live_val(linked_live(mstate, "air scrubber"), "service") == "9", "panic_siphon enables widenet")

ui_controls.script_action(mp, "mode_filtering")
t.run_ticks(2)
mstate = ui_controls.state(mp)
vl = linked_live(mstate, "air vent")
sl = linked_live(mstate, "air scrubber")
assert(status_of(mp, 1, 1).mode == "filtering", "mode returned to filtering")
assert(live_val(vl, "on") == true, "filtering enables vent")
near(ui_controls.number(live_val(vl, "target_kpa")), ONE_ATM, 0.01, "filtering vent target = 1 atm")
assert(live_val(sl, "whole_air") == false and live_val(sl, "service") == "1", "filtering sets normal sieve")
local filt_list = live_val(sl, "filter") :: { string }
assert(#filt_list == 1 and filt_list[1] == "co2", "filtering scrubs co2 only")

-- Unjoined sibling vent on the same APN was never mutated by any mode switch.
t.ui_close(mp)
t.tick()
step_x(mp, 2)
t.click(mp, 3, 2, assert(t.target_at(mp, 3, 2, "vent")))
t.run_ticks(2)
local sib_live = ui_controls.live(ui_controls.state(mp))
assert(live_val(sib_live, "on") == true, "unjoined sibling vent stayed on")
near(ui_controls.number(live_val(sib_live, "target_kpa")), ONE_ATM, 0.01, "unjoined sibling vent stayed at 1 atm")
assert(live_val(sib_live, "controller") == nil, "unjoined sibling vent has no controller")

-- Cycle mode: depressurize below 0.05 atm while locked and closed, then verify
-- automatic switch back to Filtering and room refill.
t.ui_close(mp)
t.tick()
step_x(mp, 1)
t.click(mp, 1, 1, assert(t.target_at(mp, 1, 1, "air_alarm")))
t.run_ticks(2)
ui_controls.details(mp)
ui_controls.script_action(mp, "mode_cycle")
t.run_ticks(2)
assert(status_of(mp, 1, 1).mode == "cycle", "mode entered cycle")
ui_controls.toggle(mp, "link_lock")
t.run_ticks(2)
t.ui_close(mp)
t.tick()

local cycled = false
local min_pressure = 999.0
for _ = 1, 120 do
    t.run_seconds(1)
    t.set_health(mp, { brute = 0, burn = 0, oxy = 0, tox = 0 })
    local p_now = t.room_pressure(1, 1) or 0
    if p_now < min_pressure then
        min_pressure = p_now
    end
    if status_of(mp, 1, 1).mode == "filtering" then
        cycled = true
        break
    end
end
assert(cycled, "cycle auto-replaced to filtering below 0.05 atm (min p=" .. tostring(min_pressure) .. ")")
assert(min_pressure < 20.0, "room depressurized before cycle auto-refill: " .. tostring(min_pressure))
for _ = 1, 10 do
    t.run_seconds(2)
    t.set_health(mp, { brute = 0, burn = 0, oxy = 0, tox = 0 })
end
local refilled_pressure = t.room_pressure(1, 1) or 0
assert(
    refilled_pressure > 60.0 and refilled_pressure > min_pressure + 30.0,
    "vent resumed refilling room after cycle: " .. tostring(min_pressure) .. " -> " .. tostring(refilled_pressure)
)
t.click(mp, 1, 1, assert(t.target_at(mp, 1, 1, "air_alarm")))
t.run_ticks(2)
ui_controls.toggle(mp, "link_lock")
t.run_ticks(2)
mstate = ui_controls.state(mp)
assert(live_val(linked_live(mstate, "air vent"), "on") == true, "cycle auto-refill re-enabled vent")
assert(live_val(linked_live(mstate, "air scrubber"), "whole_air") == false, "cycle auto-refill returned scrubber to filtering")
assert(live_val(linked_live(mstate, "air scrubber"), "service") == "1", "cycle auto-refill cleared widenet")
assert(#t.script_errors() == 0, "zero script errors during mode bench")

-- ---------------------------------------------------------------
-- 11. LIVE THRESHOLD TRIGGERS, SPOKEN WARNINGS, AND PRESETS.
-- ---------------------------------------------------------------
local function has_message(player: number, needle: string): boolean
    for _, line in t.messages(player) do
        if string.find(line, needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

t.world(
    [==[(
    name: "air alarm thresholds bench",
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
            rows: [
                "######",
                "#....#",
                "#.oag#",
                "######",
            ],
            items: [(1, 2, "id_engineering")],
            conduits: [
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "player_spawn"),
                (1, 1, "air_alarm", { "access": "station.engineering", "device_link_1": "network_card", "mount": "north" }),
                (3, 2, "apn"),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==],
    7
)

t.set_round_flag("lunatic/tfs:breathing", false)
t.set_environment({ sink_k = 293.15, insolation = 0 })
local tp = t.join()
t.tick()
t.run_seconds(1)

assert(status_of(tp, 1, 1).danger == "none", "starts normal")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_lit_n", "starts teal lit")

t.click(tp, 1, 2, assert(t.target_at(tp, 1, 2, "id_engineering")))
t.run_ticks(2)
t.click(tp, 1, 1, assert(t.target_at(tp, 1, 1, "air_alarm")))
t.run_ticks(2)
ui_controls.toggle(tp, "link_lock")
t.run_ticks(2)
ui_controls.details(tp)

-- Manual alarm trigger and reset.
ui_controls.script_action(tp, "alarm_trigger")
t.run_ticks(2)
assert(status_of(tp, 1, 1).danger == "hazard", "manual trigger raises hazard")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_hazard_n", "hazard lamp face")
assert(assert(t.light_at(1, 1)).color == "#FF0022", "hazard red glow")

ui_controls.script_action(tp, "alarm_reset")
t.run_ticks(2)
assert(status_of(tp, 1, 1).danger == "none", "manual reset clears hazard")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_lit_n", "normal lamp restored")

-- Custom TLV edits: minor warning, major hazard + spoken broadcast, reset, and invalid refusal.
local tlv_rows_before = #t.ledger_rows("lunatic/tfs:air_alarm_threshold")
ui_controls.script_input(tp, "set_threshold", "pressure warning_min 110")
t.run_ticks(2)
assert(status_of(tp, 1, 1).danger == "warning", "pressure <= 110 custom warning_min triggers minor warning")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_warning_n", "warning lamp face")
assert(assert(t.light_at(1, 1)).color == "#FFAA00", "warning yellow glow")

t.run_seconds(0.6)
ui_controls.script_input(tp, "set_threshold", "pressure hazard_min 105")
t.run_ticks(2)
assert(status_of(tp, 1, 1).danger == "hazard", "pressure <= 105 custom hazard_min triggers major hazard")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_hazard_n", "major hazard lamp face")
assert(#t.ledger_rows("lunatic/tfs:air_alarm_threshold") == tlv_rows_before + 2, "both TLV edits recorded")

t.run_seconds(1.5)
assert(has_message(tp, "Danger! Low pressure detected."), "sweep broadcasts spoken low-pressure hazard")

ui_controls.script_input(tp, "reset_threshold", "pressure")
t.run_ticks(2)
assert(status_of(tp, 1, 1).danger == "none", "resetting pressure TLV restores calm")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_lit_n", "normal lamp after TLV reset")

t.run_seconds(0.6)
ui_controls.script_input(tp, "set_threshold", "pressure warning_min -99")
t.run_ticks(2)
assert(status_of(tp, 1, 1).danger == "none", "invalid negative TLV input refused cleanly")

-- Gas threshold escalation (CO2 minor -> major) and presets (`no_checks` / `standard`).
for _, tile_xy in { { 1, 1 }, { 2, 1 }, { 3, 1 }, { 4, 1 }, { 1, 2 }, { 2, 2 }, { 3, 2 } } do
    assert(t.foul_room(tile_xy[1], tile_xy[2], "co2", 10.0), "inject minor CO2")
end
t.run_seconds(4)
assert(status_of(tp, 1, 1).danger == "warning", "7.1 kPa CO2 triggers minor warning")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_warning_n", "CO2 warning face")

for _, tile_xy in { { 1, 1 }, { 2, 1 }, { 3, 1 }, { 4, 1 }, { 1, 2 }, { 2, 2 } } do
    assert(t.foul_room(tile_xy[1], tile_xy[2], "co2", 10.0), "inject major CO2")
end
t.run_seconds(4)
assert(status_of(tp, 1, 1).danger == "hazard", "13.2 kPa CO2 triggers major hazard")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_hazard_n", "CO2 hazard face")

ui_controls.script_action(tp, "preset_no_checks")
t.run_ticks(2)
assert(status_of(tp, 1, 1).preset == "no_checks" and status_of(tp, 1, 1).danger == "none", "no_checks silences gas hazard")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_lit_n", "no_checks restores normal lamp")

ui_controls.script_action(tp, "preset_standard")
t.run_ticks(2)
assert(status_of(tp, 1, 1).preset == "standard" and status_of(tp, 1, 1).danger == "hazard", "standard restores hazard")

-- Cold room preset (`259.15 K` at `101.325 kPa`).
t.world(
    [==[(
    name: "air alarm cold room bench",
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
            rows: [
                "######",
                "#....#",
                "#.oag#",
                "######",
            ],
            items: [(1, 2, "id_engineering")],
            painted: [
                (1, 1, "cold_air"), (2, 1, "cold_air"), (3, 1, "cold_air"), (4, 1, "cold_air"),
                (1, 2, "cold_air"), (2, 2, "cold_air"), (3, 2, "cold_air"), (4, 2, "cold_air"),
            ],
            conduits: [
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 2, "player_spawn"),
                (1, 1, "air_alarm", { "access": "station.engineering", "device_link_1": "network_card", "mount": "north" }),
                (3, 2, "apn"),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
    blends: {
        "cold_air": (rows: [("o2", 9.876), ("n2", 37.152)], temperature_k: 259.15, amount: per_m3),
    },
)]==],
    7
)

t.set_round_flag("lunatic/tfs:breathing", false)
t.set_environment({ sink_k = 259.15, insolation = 0 })
local cp = t.join()
t.tick()
t.run_seconds(1.5)

assert(status_of(cp, 1, 1).danger == "hazard", "259.15 K cold room trips standard temperature hazard")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_hazard_n", "cold room starts on hazard face")
assert(has_message(cp, "Danger! Low temperature detected."), "cold room broadcasts low-temperature warning")

t.click(cp, 1, 2, assert(t.target_at(cp, 1, 2, "id_engineering")))
t.run_ticks(2)
t.click(cp, 1, 1, assert(t.target_at(cp, 1, 1, "air_alarm")))
t.run_ticks(2)
ui_controls.toggle(cp, "link_lock")
t.run_ticks(2)
ui_controls.details(cp)
ui_controls.script_action(cp, "preset_cold_room")
t.run_ticks(2)
assert(status_of(cp, 1, 1).preset == "cold_room" and status_of(cp, 1, 1).danger == "none", "cold_room preset clears 259.15 K alarm")
assert(assert(t.structure_at(1, 1)).sprite == "air_alarm_lit_n", "cold_room preset restores teal lamp")
assert(assert(t.light_at(1, 1)).color == "#00FFCC", "cold_room preset restores teal glow")
assert(#t.script_errors() == 0, "zero script errors across all air alarm tests")
