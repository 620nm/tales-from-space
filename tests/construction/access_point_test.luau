local laptop = require("@helpers/laptop")
local ui_controls = require("@helpers/ui_controls")

-- Building an access point, and then working its lock.
--
-- The ladder is `machine_frame`'s ladder said against a wall: two
-- sheets, five lengths of cable, a board, the parts the board's product
-- asks for, and a screwdriver -- with the frame refusing the last step
-- by NAME while anything is missing. What is new is the part it asks
-- for: a network card, which is where the finished box's ADDRESS comes
-- from (docs/DEVICES.md §5a). A socket with no card in it is a box on
-- no network at all, and the assembly will not close over an empty one.
--
-- Then the lock, which is two different facts depending on where the
-- box came from. What opens THIS one is never written in the file: it
-- is the placement's own `access` word (docs/DEVICES.md §8). So a box a
-- player screwed together has no key -- still a lock, still worked only
-- by somebody standing at it -- while one the station was built with
-- wants the access requirement its placement names. Both halves are below, in that
-- order, because the first is what an engineer meets first.
--
-- THE BENCH IS WIRED, and has to be: an access point is a corded
-- appliance, and no panel on a dead cord takes a press. So there is a
-- plant, a controller and a port along the back wall of every world
-- in this file, two tiles from where the box hangs.

local NEEDS_LAPTOP = "Its interface answers only a laptop. Click it with an open, running laptop."

local function said(p, line)
    for _, m in ipairs(t.messages(p)) do
        if m == line then
            return true
        end
    end
    return false
end

-- `t.messages` DRAINS, so a block asking two questions of one moment
-- captures the traffic once and asks both of the list.
local function among(lines: { string }, needle: string)
    for _, m in ipairs(lines) do
        if m:find(needle, 1, true) then
            return true
        end
    end
    return false
end

-- Every toggle row on one field, in the order the panel drew them.
local function rows(ui: ui_controls.Record, field)
    local out: { ui_controls.Record } = {}
    for _, row in ipairs(ui_controls.rows(ui.toggles or {})) do
        if row.field == field then
            out[#out + 1] = row
        end
    end
    return out
end

-- ---------------------------------------------------------------
-- 1. THE LADDER, on a wall, with everything it needs at the
--    builder's feet.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "mount bench",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#Gao..#",
                "#######",
            ],
            structures: [(4, 1, "player_spawn"), (2, 2, "apc")],
            items: [
                (4, 1, "metal"),
                (4, 1, "cable_coil"),
                (4, 1, "machine_board.access_point"),
                (4, 1, "network_card"),
                (4, 1, "screwdriver"),
                (4, 1, "crowbar"),
                (5, 1, "laptop"),
            ],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    7
)

local p = t.join()
t.run_ticks(10)

local function take(id: string)
    t.click(p, 4, 1, assert(t.target_at(p, 4, 1, id)))
    t.run_ticks(2)
    assert(t.hands(p).held == id, "expected " .. id .. " in hand")
end

local function put_down()
    t.drop(p)
    t.run_ticks(2)
end

local function work(id, seconds)
    t.click(p, 4, 1, assert(t.target_at(p, 4, 1, id)))
    t.run_seconds(seconds)
end

take("metal")
ui_controls.build(p, "metal", "wall_frame", 4, 0)
t.run_seconds(4.5)
assert(assert(t.structure_at(4, 1)).id == "wall_frame", "two sheets make the box")

put_down()
take("cable_coil")
work("wall_frame", 2.5)
assert(assert(t.structure_at(4, 1)).state == "wired", "and five lengths of cable wire it")

put_down()
take("machine_board.access_point")
work("wall_frame", 0.5)
assert(assert(t.structure_at(4, 1)).state == "boarded", "the board says what it is becoming")

-- THE REFUSAL NAMES THE CARD. The board spells no component of its own
-- (docs/CONTENT-SCHEMA.md §1.10b) -- what the assembly is short of is
-- read off the SOCKETS of the thing the board builds, and the socket an
-- access point has is the one its address comes out of.
put_down()
take("screwdriver")
local _ = t.messages(p)
work("wall_frame", 4.5)
local heard = table.concat(t.messages(p), " | ")
assert(
    heard:find("It still needs 1 x network card.", 1, true),
    "the screwdriver says the box has no address yet, got: " .. heard
)
assert(assert(t.structure_at(4, 1)).id == "wall_frame", "and nothing was assembled")

put_down()
take("network_card")
work("wall_frame", 0.5)
assert(t.hands(p).held == nil, "the card goes into the socket whole")

-- ...and then the one length of cable the board itself asks for, which
-- is the stack material no socket holds.
take("cable_coil")
work("wall_frame", 0.5)
assert(t.hands(p).held == "cable_coil", "a stack gives up a unit and stays in the hand")

put_down()
take("screwdriver")
work("wall_frame", 4.5)
local box = t.structure_at(4, 1)
assert(box ~= nil and box.id == "access_point", "the assembly becomes what its board named")
-- The DARK north face: still bolted to the wall it was framed against,
-- and drawn off because a box built on a bench with no grid under it
-- has a dead cord (`appearance.device`,
-- docs/content-schema/appearance.md). The wall is in the suffix, the
-- power is in the stem, and both are being asserted here.
assert(box.sprite == "access_point_off_n", "bolted to its wall and drawn dead")
assert(t.structure_at(4, 0) == nil, "and still nothing standing on the wall")
assert(t.ledger_has("StructureStep", "wall_frame", "finished"), "and the assembly is on the record")

-- ---------------------------------------------------------------
-- 2. THE LAPTOP, AND A LOCK WITH NO KEY.
--
-- A bare hand gets no window here: the interface answers only a held,
-- running laptop, and the box says so on hover and aloud. A fresh boot
-- finds every lock shut and this one was never placed by a map, so
-- nothing names an access requirement for it -- the laptop's first screen is the
-- lock, which says what this box is and not one word behind it.
-- ---------------------------------------------------------------
put_down()
-- Long enough for the box to find the socket behind it and start
-- drawing: no panel on a dead cord takes a press.
t.run_seconds(2.0)
local hinted_box = assert(t.target_at(p, 4, 1, "access_point"))
local hinted = false
for _, action in ipairs(t.action_hints(p, { Entity = hinted_box })) do
    if action.id == "needs_laptop" then
        hinted = true
        assert(
            action.implement and action.implement.sprite == "laptop_on",
            "the hint pictures an open, powered laptop"
        )
    end
end
assert(hinted, "a bare hand reads that the box wants a laptop")
local _ = t.messages(p)
t.click(p, 4, 1, hinted_box)
t.tick()
assert(
    t.ui(p) == nil and t.ui(p, "programming") == nil,
    "an access point opens nothing for a bare hand"
)
assert(said(p, NEEDS_LAPTOP), "and says what it wants: " .. table.concat(t.messages(p), " | "))

laptop.ready(p, 5, 1)
local panel = laptop.connect(p, 4, 1, "access_point")
assert(panel and panel.contact_locked, "the laptop meets the lock screen first")
assert(panel.stores == nil and panel.program_slots == nil, "with no file or program slot behind it")
assert(
    panel.link and #ui_controls.text(ui_controls.record(panel.link).address) == 17,
    "with the address a round log will name"
)
local lock = rows(panel, "link_lock")
assert(#lock == 1 and not lock[1].on, "a lock row, shut, because a fresh boot finds them all shut")
assert(#rows(panel, "link_join") == 0, "and a shut lock offers nothing to join")

laptop.unlock(p)
t.tick()
panel = laptop.ui(p)
assert(not panel.contact_locked and panel.stores ~= nil, "the same session goes straight in")
assert(rows(panel, "link_lock")[1].on, "a lock with no key opens for whoever is standing at it")
assert(#t.ledger_rows("link_locked") == 1, "and the lock is on the record either way")

-- An unlocked box is an operable box: the roster and the candidates
-- ride the workspace beside the files. Nothing has joined this box,
-- and the one thing in range is the PANEL feeding the bench -- a hub
-- in its own right the moment it carries a card.
--
-- It is LISTED, and GRAYED: the wire already hung this box under that
-- panel, so taking it would close a loop, and what the forest's SHAPE
-- refuses is drawn carrying its reason rather than hidden
-- (../lunatic/docs/devices/joining.md). A box whose one candidate is
-- hidden reads as a box standing alone, which is the thing the ruling
-- is against.
local function non_laptop_rows(panel_ui: ui_controls.Record, field: string): { ui_controls.Record }
    local out: { ui_controls.Record } = {}
    for _, row in rows(panel_ui, field) do
        local subject = row.subject
        if type(subject) ~= "table" or (subject :: { name: unknown }).name ~= "laptop" then
            out[#out + 1] = row
        end
    end
    return out
end

assert(#non_laptop_rows(panel, "link_drop") == 0, "no other device has joined it")
local candidates = non_laptop_rows(panel, "link_join")
assert(#candidates == 1, "the room's own panel, and nothing else: " .. #candidates)
assert(
    ui_controls.label_reference(candidates[1].label, "structural") == "link.candidate.hub",
    "listed as the hub it is"
)
local why = ui_controls.unavailable(candidates[1])
assert(
    why == "link.unavailable.would_cycle",
    "grayed, because it already feeds this box: " .. tostring(why)
)
local non_laptop_pressable = 0
for _, row in ui_controls.pressable(panel, "link_join") do
    local subject = row.subject
    if type(subject) ~= "table" or (subject :: { name: unknown }).name ~= "laptop" then
        non_laptop_pressable += 1
    end
end
assert(non_laptop_pressable == 0, "and no press on the bench panel would land")

-- ...AND THE ROW IS INERT. A client that ignores the graying finds a
-- node that is really there and carries no gesture at all, and the
-- forest does not move for it. There is no pressable candidate on this
-- bench to control against, so the probes are the record and the
-- roster: the electrical pass's own sew of this box under that panel
-- is already a `link_accepted` row, which is what says the ledger
-- probe can see joins at all.
local panel_mac = ui_controls.text(candidates[1].option)
local sewn = #t.ledger_rows("link_accepted")
local refused = #t.ledger_rows("link_denied")
assert(sewn > 0, "the wire's own sew is on the record: " .. sewn)
assert(
    ui_controls.press_inert(p, "link_join", panel_mac, "programming") == why,
    "the drawn row answers with the reason and no control"
)
t.tick()
panel = laptop.ui(p)
assert(#non_laptop_rows(panel, "link_drop") == 0, "the box took nothing new")
assert(#t.ledger_rows("link_accepted") == sewn, "and wrote no join of its own")
assert(
    #t.ledger_rows("link_denied") == refused,
    "nor a refusal: a row nobody can press is not a gesture"
)
assert(#ui_controls.parts(panel) > 0, "and the parts it was built from ride beside them")
assert(panel.media_slot == nil, "the box has no disk slot")
local creatable = ui_controls.record(ui_controls.record(panel.create).host)
local creatable_count = 0
for _, kind in pairs(creatable) do
    creatable_count += 1
    assert(kind == "disl", "its A: makes guest source only")
end
assert(creatable_count == 1, "its A: exposes exactly one creatable file type")
laptop.close(p)

-- ---------------------------------------------------------------
-- 3. AND BACK APART. The crowbar takes the whole assembly off,
--    leaving the frame on its wall -- and the card comes back because
--    the SOCKET says what comes out, not the `yields` list.
-- ---------------------------------------------------------------
put_down()
take("crowbar")
local coil_before = t.count_items("cable_coil")

-- A TOOL CLICK IS NOT A QUESTION. The crowbar's own step answers the
-- click, so the refusal the laptop hint raises is `resolved` and the
-- box keeps quiet (content/fixtures/access_point.luau).
local _ = t.messages(p)
work("access_point", 4.5)
local during = t.messages(p)
local said_during = table.concat(during, " | ")
assert(
    among(during, "You start prying the access point apart."),
    "the crowbar step ran: " .. said_during
)
assert(not among(during, NEEDS_LAPTOP), "and the box asked for no laptop: " .. said_during)
local left = t.structure_at(4, 1)
assert(left ~= nil and left.id == "wall_frame", "a frame is what is left on the wall")
assert(left.state == "empty", "standing in its first state, as anything a step leaves does")
assert(left.sprite == "wall_frame_n", "and still facing the wall it was bolted to")
assert(t.count_items("machine_board.access_point") == 1, "the board comes back")
assert(t.count_items("network_card") == 1, "and so does the card, address and all")
assert(t.count_items("cable_coil") == coil_before + 1, "with the wiring as its own pile")

-- ---------------------------------------------------------------
-- 4. A LOCK WITH A KEY. The same entry, placed by a map that names a
--    access requirement for it -- which is where a lock's key comes from and the
--    only place it can (docs/DEVICES.md §8).
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "keyed bench",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#Gao..#",
                "#######",
            ],
            items: [(5, 1, "id_engineering"), (5, 1, "laptop")],
            structures: [(5, 1, "player_spawn"), (4, 1, "access_point", { "access": "station.engineering", "mount": "north" }), (2, 2, "apc")],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".......",
        ".......",
        ".......",
        ".......",
    ],
)]==],
    7
)

local eng = t.join()
t.run_ticks(10)

laptop.ready(eng, 5, 1)
panel = laptop.connect(eng, 4, 1, "access_point")
assert(panel and panel.contact_locked, "the mapped box greets the laptop with the same lock screen")
assert(not rows(panel, "link_lock")[1].on, "shut, as every lock is at boot")

-- No access card in either hand, and it stays shut. Opening it is checked
-- against whoever is standing there, on the tick the lock moves.
laptop.unlock(eng)
t.tick()
panel = laptop.ui(eng)
assert(
    panel.contact_locked and not rows(panel, "link_lock")[1].on,
    "and it does not open without an access card"
)
local denials = t.ledger_rows("link_denied")
assert(#denials == 1 and denials[1].why == "access", "the refusal names the rule it broke")
-- ...and the presser is told, in a modal over the lock screen, until OK.
assert(
    panel.refusal
        and ui_controls.label_reference(
            ui_controls.record(panel.refusal).text,
            "structural"
        ) == "link.access_denied",
    "the refusal rides the presser's window"
)
local scope = t.ui_document(eng, "programming")
assert(
    ui_controls.find(eng, "/refusal/ok", scope),
    "an Access denied dialog stands over the lock screen"
)
ui_controls.press(eng, "/refusal/ok", nil, scope)
assert(ui_controls.find(eng, "/refusal/ok", scope) == nil, "OK puts it away")

-- The access card itself, in the other hand -- worn or held, the check is the
-- same one an airlock makes, and the laptop stays the active hand.
t.click(eng, 5, 1, assert(t.target_at(eng, 5, 1, "id_engineering")))
t.run_ticks(2)
assert(t.hands(eng).held == "laptop", "the card went into the other hand")
laptop.unlock(eng)
t.tick()
panel = laptop.ui(eng)
assert(
    not panel.contact_locked and rows(panel, "link_lock")[1].on,
    "the access card opens it, straight into the workspace"
)
assert(panel.refusal == nil, "and the press that landed retires the refusal")
laptop.close(eng)

-- Shutting one is not checked at all: it takes nothing away that a
-- card cannot put back. The card goes down; the laptop comes back up.
t.swap_hands(eng)
t.run_ticks(2)
t.drop(eng)
t.run_ticks(2)
t.swap_hands(eng)
t.run_ticks(2)
panel = laptop.connect(eng, 4, 1, "access_point")
assert(panel and not panel.contact_locked, "still open for the next laptop")
laptop.toggle(eng, "link_lock")
t.tick()
panel = laptop.ui(eng)
assert(panel.contact_locked and not rows(panel, "link_lock")[1].on, "and anybody may shut it again")
