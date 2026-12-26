local clock = require("@helpers/clock")
local ui_controls = require("@helpers/ui_controls")
local laptop = require("@helpers/laptop")
local ui_files = require("@helpers/ui_files")

-- The door a controller drives answers to the guest, not to its own
-- access requirement (docs/scripting/controllers.md, "Who a door answers to").
--
-- `content/fixtures/airlock.luau` allows every actor-less
-- `access.permission` request, and a program's command carries no actor.
-- So: one leaf, one empty-handed crewman, two paths. By hand the
-- engineering requirement refuses them; through the host the same leaf opens
-- for the same hand. The gate on the second path is reaching the box
-- and loading a program -- the panel's lock and the host's own `access`
-- word -- and this host, placed with none, has no key to ask for.
--
-- The order matters and is the regression this pins: the hand's
-- refusal runs the same transform the command does. A transform that
-- answers a hand with nothing faults; the fault falls back to the plain
-- default and rows a ScriptError each time (the engine's
-- docs/access/authorize.md, "Faults fall back"), and the script_error check
-- below fails on it.
--
-- The guest is the shortest one that answers the question: a press
-- opens every joined door. The shipped cycle program
-- (reference/scripts/airlock.luau) is programmable_airlock_test.luau's.

-- Authored straight onto the host's own `files`/`editor` panes, the
-- short route the box already carries: the laptop contact in
-- programmable_airlock_test.luau is there to fetch the DISK's fixed
-- original, and nothing here wants an original.
local PROGRAM = "if event.kind ~= 'button' then return { commands = {} } end "
    .. "if event.sequence == 1 then "
    .. "for _, d in ipairs(devices) do "
    .. "if d.kind == 'button' then return { commands = {{ mac = d.mac, op = 'open', id = 'wrong' }}, accepted = true, status = 'idle' } end "
    .. "end "
    .. "end "
    .. "local c = {} "
    .. "for _, d in ipairs(devices) do "
    .. "if d.kind == 'door' then table.insert(c, { mac = d.mac, op = 'open', id = 'open' }) end "
    .. "end "
    .. "return { commands = c, accepted = true, status = 'idle' }"

t.world(
    [==[(
    name: "keyed doorway",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'A': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "#########",
                "#.......#",
                "#GAo....#",
                "#########",
            ],
            items: [(5, 1, "laptop")],
            structures: [
                (5, 1, "player_spawn"),
                (4, 2, "access_point", { "device_link_1": "network_card", "mount": "south" }),
                (6, 2, "airlock_button", { "mount": "south" }),
                (6, 1, "airlock.engineering"),
                (2, 2, "apn"),
            ],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        ".........",
        ".........",
        ".........",
        ".........",
    ],
)]==],
    7
)

local crew = t.join()
t.run_seconds(1.0)

local function ui()
    return laptop.ui(crew)
end
local function rows(doc: ui_controls.Record, field: string): { ui_controls.Record }
    local out: { ui_controls.Record } = {}
    for _, row in ipairs(ui_controls.rows(doc.toggles or {})) do
        if row.field == field then
            table.insert(out, row)
        end
    end
    return out
end

-- The leaf carries the engineering access requirement and is powered, shut
-- and free to move, so nothing but that requirement can stop a hand.
assert(assert(t.structure_at(6, 1)).id == "airlock.engineering", "the variant that says `access`")
local door = assert(t.door_at(6, 1))
assert(door.powered and not door.open and not door.latches.bolted, "powered, shut, unbolted")

-- ---- by bump & click: refused --------------------------------------------
t.move(crew, "east")
t.run_ticks(5)
assert(not assert(t.door_at(6, 1)).open, "bumping refuses an empty-handed crewman")
local denied = t.ledger_rows("door_denied")
assert(#denied == 1, "and the refusal is on the record: " .. #denied)
assert(
    ui_controls.array(denied[1].at)[1] == 6 and ui_controls.array(denied[1].at)[2] == 1,
    "at the leaf's own tile"
)
local _ = t.messages(crew)
t.click(crew, 6, 1, assert(t.target_at(crew, 6, 1)))
t.run_ticks(4)
assert(not assert(t.door_at(6, 1)).open, "clicking refuses an empty-handed crewman too")
assert(
    table.concat(t.messages(crew), "\n"):find("Access denied.", 1, true) ~= nil,
    "and says so"
)
denied = t.ledger_rows("door_denied")
assert(#denied == 2, "the clicked refusal is on the record too: " .. #denied)
assert(
    ui_controls.array(denied[2].at)[1] == 6 and ui_controls.array(denied[2].at)[2] == 1,
    "at the leaf's own tile"
)
assert(#t.ledger_rows("script_error") == 0, "answering a hand is not a fault")

-- ---- install policy on the host ------------------------------------------
-- Through a held laptop. Placed with no `access` word, the lock opens
-- for whoever is standing at it (tests/hardwire_test.luau).
laptop.ready(crew, 5, 1)
assert(assert(laptop.connect(crew, 4, 2, "access_point")).contact_locked, "the host boots locked")
laptop.unlock(crew)
t.run_ticks(2)
assert(rows(ui(), "link_lock")[1].on, "an unkeyed host opens for anyone holding a laptop")

local joined = 0
while true do
    local candidate: string? = nil
    for _, row in ipairs(rows(ui(), "link_join")) do
        local subject = row.subject
        local is_laptop = type(subject) == "table" and (subject :: { name: unknown }).name == "laptop"
        if ui_controls.word(row.label) == "link.candidate.endpoint" and not is_laptop then
            candidate = ui_controls.text(row.option)
            break
        end
    end
    if not candidate then
        break
    end
    laptop.toggle(crew, "link_join", candidate)
    t.run_ticks(2)
    joined += 1
    assert(joined <= 2, "only the door and the button are in reach")
end
assert(joined == 2, "the door and the button hang off the host: " .. joined)

local _store = ui_controls.rows(ui().stores)[1].binding
ui_files.create(crew, "host", "disl", "opener")
t.run_ticks(2)
local uid = string.format("%d", ui_controls.number(ui_controls.record(ui().open).uid))
t.run_seconds(0.5) -- the pacing window on text acts (the engine's docs/TGUI.md)
ui_files.save(crew, PROGRAM)
t.run_ticks(2)
assert(
    ui_controls.record(ui().open).body == PROGRAM,
    "the guest's source is on the host's own disk"
)
ui_files.program(crew, "controller", uid)
t.run_ticks(2)
assert(
    ui_controls.word(ui_controls.rows(ui().program_slots)[1].state) == "program_slots.state.loaded",
    "and the controller slot runs it"
)
laptop.close(crew)
-- A button is pressed with an empty hand.
t.drop(crew)
t.run_ticks(2)

-- ---- through the host: refuse the wrong target, then open -----------------
local status_mark = #t.ledger_rows("entity_field_set")
t.click(crew, 6, 2, assert(t.target_at(crew, 6, 2, "airlock_button")))
t.run_ticks(clock.deadline_ticks(0.6) + 8) -- the guest run plus the 0.6 s leaf swing
local latest_status: string? = nil
local status_rows = t.ledger_rows("entity_field_set")
for i = status_mark + 1, #status_rows do
    local row = status_rows[i]
    if row.key == "lunatic/tfs:controller_status" then
        latest_status = tostring(row.value)
    end
end
assert(
    not assert(t.door_at(6, 1)).open and latest_status == "enum#3",
    "a linked button is still refused as a door command"
)

t.click(crew, 6, 2, assert(t.target_at(crew, 6, 2, "airlock_button")))
t.run_ticks(clock.deadline_ticks(0.6) + 8) -- the guest run plus the 0.6 s leaf swing
assert(
    assert(t.door_at(6, 1)).open,
    "the program opened the engineering leaf for the hand it just refused"
)
assert(#t.ledger_rows("door_denied") == 2, "and refused nothing on the way")

-- The presser carried no access card and the guest was told so: the leaf opened
-- despite `engineering = false`, not because of it. Transcript payload keys
-- and strings are bounded hashes; the program slot row carries the stable
-- provenance, while this checks no event body escaped into the transcript.
local loaded = t.ledger_rows("disl_program_loaded")
local installed = false
for _, row in ipairs(loaded) do
    if row.slot == "controller" and tostring(row.uid) == uid then
        installed = true
    end
end
assert(installed, "the run is joined to its installed program slot")
local runs = t.ledger_rows("disl_run")
assert(#runs > 0, "the press reached the guest")
local function contains_raw(value: unknown, marker: string): boolean
    if type(value) == "string" then
        return value:find(marker, 1, true) ~= nil
    end
    if type(value) ~= "table" then
        return false
    end
    for key, child in pairs(value) do
        if contains_raw(assert(key), marker) or contains_raw(child, marker) then
            return true
        end
    end
    return false
end
for _, row in ipairs(runs) do
    assert(not contains_raw(row.env, "button"), "the event body is bounded in the audit row")
    assert(not contains_raw(row.env, "engineering"), "the access body is bounded in the audit row")
end
