local ui_controls = require("@helpers/ui_controls")
local slot_rows = require("@helpers/slot_rows")
local ui_files = require("@helpers/ui_files")
local record, rows = ui_controls.record, ui_controls.rows
local text, number = ui_controls.text, ui_controls.number

-- The first program slot: a guest script filtering the lines that cross a
-- tower (docs/files/scriptable-machine.md, docs/diegetic-scripting/
-- attribution.md §11).
--
-- The transceiver declares a host store, a drive that reads nothing but
-- program text, and one program slot -- `carry`, the relay stage a line's
-- words pass through (content/machines/transceiver.luau,
-- lib/radio_relay.luau). This spec drives the whole lifecycle the way a
-- crewman would: write a filter on A:, bind it, hear the line come out
-- the other side rewritten; then the drop, the fault, the edit of a
-- RUNNING program, and the delete guard. The corridor fixture is
-- radio_coverage_test.luau's: one keyed tower, a speaker beside it, a
-- listener inside the tower's clear band and outside every local
-- circle, so whatever the listener hears is what the tower settled on.
--
-- The contract under test (lib/radio_relay.luau `carry`): the guest
-- sees `{ content, channel, source, pass }` and its answer is honored
-- as -- a `text`/`channel` pair rewrites, `pass == false` drops the
-- line, and anything else (nil, a fault, a malformed table) passes the
-- words UNCHANGED. Fail-open is the point: delivery matters more than
-- the script, and the fault is on the record either way.

local function said(p, line)
    for _, m in ipairs(t.messages(p)) do
        if m == line then
            return true
        end
    end
    return false
end

local function heard(p, line)
    for _, m in ipairs(t.messages(p)) do
        if m:find(line, 1, true) then
            return true
        end
    end
    return false
end

-- The corridor (distances per lib/radio.luau): speaker (1,1) -> tower
-- (2,1) uplinks; speaker -> listener (20,1) is 19, outside the local
-- circle; tower -> listener is 18, well inside the clear band, so the
-- tower's settled words arrive whole.
t.world(
    [==[(
    name: "program corridor",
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
                "#######################",
                "#.....................#",
                "#Gao..................#",
                "#######################",
            ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "assistant" }),
                (3, 1, "player_spawn", { "jobs": "engineer" }),
                (20, 1, "player_spawn", { "jobs": "medic" }),
                (2, 2, "apn"),
            ],
            items: [
                (1, 1, "encryption_key.medical"),
                (20, 1, "encryption_key.medical"),
            ],
            machines: [
                (2, 1, "transceiver", { "encryption_1": "encryption_key.medical" }),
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
        ".......................",
        ".......................",
        ".......................",
        ".......................",
    ],
)]==],
    0
)

local speaker = t.join("assistant")
local operator = t.join("engineer")
local listener = t.join("medic")
t.run_seconds(1.0)

-- The speaker and the listener carry the Lifeline key; the operator's
-- hands stay EMPTY, because a held key clicked on the tower is a part
-- gesture, not a panel one.
local function pocket(p)
    local x, y = t.pos(p)
    t.click(p, x, y, assert(t.target_at(p, x, y, "encryption_key.medical")))
    t.run_ticks(2)
    assert(t.hands(p).held == "encryption_key.medical", "the key is in hand")
end
pocket(speaker)
pocket(listener)

local function drain_all()
    local _ = t.messages(speaker)
    local _ = t.messages(operator)
    local _ = t.messages(listener)
end

-- ---- the panel: one program slot, nothing loaded ------------------------------
t.click(operator, 2, 1, assert(t.target_at(operator, 2, 1)))
t.tick()
local ui = record(assert(t.ui(operator), "a bare hand opens the tower's window"))
assert(ui.presentation == "panes", "the files module is the panes one")
local slots = rows(ui.program_slots)
assert(#slots == 1, "one declared program slot: " .. #slots)
assert(slots[1].id == "carry", "named for the stage it filters")
assert(
    ui_controls.label_reference(slots[1].state, "structural") == "program_slots.state.empty",
    "and it starts empty"
)
assert(slots[1].runs == 0 and slots[1].faults == 0, "with clean counters")

-- The tower reads program text only: the create control offers `disl`
-- on the host store and nothing else (no disk in the slot, and `md`
-- is a word this machine cannot read).
local host_formats = ui_controls.texts(record(ui.create).host)
assert(#host_formats == 1 and host_formats[1] == "disl", "the tower creates program text only")
assert(record(ui.create).media == nil, "and has no disk side until a disk is in it")

-- ---- write the filter on A: --------------------------------------------
-- The SHOUT filter: every line it touches comes out uppercase.
local SHOUT = "return { text = string.upper(content) }"
local stock_compiles = #t.ledger_rows("disl_compiled")
ui_files.create(operator, "host", "disl", "untitled")
t.tick()
ui = ui_controls.state(operator)
assert(
    ui.open and record(ui.open).store == "host" and record(ui.open).ext == "disl",
    "the new program is open on the host store"
)
local file = "host:"
    .. string.format("%d", number(record(ui.open).uid))
    .. ":"
    .. text(record(ui.open).binding)
local uid = number(record(ui.open).uid)
ui_files.save(operator, SHOUT)
t.tick()
ui = ui_controls.state(operator)
assert(record(ui.open).body == SHOUT, "the filter's source is on the disk of the tower")
assert(ui.editor and record(ui.editor).bound == false, "nothing runs it yet")

-- ---- check as you type ----------------------------------------------------
-- A `file_change` carries the WHOLE draft and answers with the native
-- check's markers on the same pane; a `file_revert` drops the draft.
-- Neither act is ledgered and neither touches the saved body.
local draft_input = ui_files.edit(operator, "return {")
t.ui_press(operator, draft_input, "change")
t.tick()
ui = ui_controls.state(operator)
assert(ui.editor and #rows(record(ui.editor).markers) == 1, "a broken draft checks as it is typed")
assert(
    rows(record(ui.editor).markers)[1].line == 1
        and #text(rows(record(ui.editor).markers)[1].message) > 0,
    "the marker names a line and a fault: " .. tostring(rows(record(ui.editor).markers)[1].message)
)
assert(record(ui.editor).body == "return {", "the editor shows the draft, not the saved body")
assert(record(ui.open).body == SHOUT, "the saved body is untouched by a draft")

ui_controls.press(operator, "/editor/revert")
ui_controls.press(operator, "/editor/guard/discard")
t.tick()
ui = ui_controls.state(operator)
assert(
    record(ui.editor).body == SHOUT and #rows(record(ui.editor).markers) == 0,
    "revert drops the draft and its markers"
)
assert(record(ui.open).body == SHOUT, "and the saved body is what remains")

-- ---- bind it ------------------------------------------------------------
ui_files.program(operator, "carry", uid)
t.tick()
ui = ui_controls.state(operator)
assert(
    ui_controls.label_reference(rows(ui.program_slots)[1].state, "structural") == "program_slots.state.loaded",
    "the program slot is loaded"
)
assert(
    rows(ui.program_slots)[1].file == "untitled.disl",
    "and names what it runs: " .. tostring(rows(ui.program_slots)[1].file)
)
assert(rows(ui.program_slots)[1].uid == uid, "the uid is the binding's identity")
assert(record(ui.editor).bound == true, "the open file knows a program slot is running it")

local loaded = slot_rows.of("disl_program_loaded", "carry")
assert(
    #loaded == 1 and loaded[1].uid == uid,
    "the load is on the record"
)
assert(
    loaded[1].machine == "radio transceiver",
    "naming the machine: " .. tostring(loaded[1].machine)
)
-- Stock programs compile at boot; this spec counts what it wrote itself.
local function compiled_here(): { SpecLedgerRow }
    local rows: { SpecLedgerRow } = {}
    for index, row in t.ledger_rows("disl_compiled") do
        if index > stock_compiles then
            rows[#rows + 1] = row
        end
    end
    return rows
end
local compiled = compiled_here()
assert(
    #compiled == 1 and compiled[1].source == SHOUT,
    "the load compiled the file's body, VERBATIM on the record"
)

-- ---- a line crosses it ---------------------------------------------------
drain_all()
t.say(speaker, ";hello there crew")
t.run_ticks(2)
assert(
    said(listener, "HELLO THERE CREW"),
    "the tower's words came out filtered: " .. table.concat(t.messages(listener), " | ")
)

local runs = slot_rows.of("disl_run", "carry")
assert(#runs == 1, "one run for one crossing: " .. #runs)
assert(
    runs[1].slot == "carry" and runs[1].hosting == "radio transceiver",
    "the transcript names its slot and its machine"
)
-- ScriptValue is externally tagged on the wire. Authored strings in a
-- transcript are length/hash summaries, so the radio assertion above owns
-- the returned text and this row assertion owns its bounded shape.
local function has_string_leaf(value: unknown): boolean
    if type(value) ~= "table" then
        return false
    end
    for _, child in pairs(record(value)) do
        if type(child) == "table" and record(child).String then
            return true
        end
        if has_string_leaf(child) then
            return true
        end
    end
    return false
end
assert(has_string_leaf(runs[1].value), "the answer remains a typed bounded string")

-- ---- a drop suppresses the line ------------------------------------------
-- Editing the RUNNING program is editing the file: the save recompiles
-- in place, and the next line meets the new program (atomic recompile).
t.run_seconds(0.5) -- the pacing window on text acts (docs/TGUI.md)
local DROP = "return { pass = false }"
ui_files.save(operator, DROP)
t.tick()
drain_all()
t.say(speaker, ";the tank room is leaking")
t.run_ticks(2)
assert(said(speaker, "the tank room is leaking"), "the speaker's own copy is local, untouched")
assert(#t.messages(listener) == 0, "a pass=false answer drops the line for the tree")

runs = slot_rows.of("disl_run", "carry")
local dropped = false
for _, child in pairs(record(record(runs[2].value).Map or {})) do
    if record(child).Bool == false then
        dropped = true
    end
end
assert(#runs == 2 and dropped, "the drop is a run like any other")
assert(#t.ledger_rows("disl_fault") == 0, "a drop is not a fault")
t.run_seconds(1.0) -- the pane republishes on the window cadence, not per line
ui = ui_controls.state(operator)
assert(
    rows(ui.program_slots)[1].runs == 2 and rows(ui.program_slots)[1].faults == 0,
    "the counters belong to the slot and survive the re-save: runs="
        .. tostring(rows(ui.program_slots)[1].runs)
        .. " faults="
        .. tostring(rows(ui.program_slots)[1].faults)
)

-- ---- a fault delivers the line UNCHANGED ---------------------------------
-- Fail-open: a broken script must not silence the radio, and the fault
-- is attack evidence on the record (docs/diegetic-scripting/
-- attribution.md §10).
t.run_seconds(0.5)
local BROKEN = "error('boom')"
ui_files.save(operator, BROKEN)
t.tick()
drain_all()
t.say(speaker, ";anyone copy")
t.run_ticks(2)
assert(
    said(listener, "anyone copy"),
    "a faulted filter passes the words as they stand: " .. table.concat(t.messages(listener), " | ")
)
local faults = t.ledger_rows("disl_fault")
assert(#faults == 1 and faults[1].fault == "error", "the fault is on the record")
assert(
    faults[1].slot == "carry" and faults[1].hosting == "radio transceiver",
    "attributed to the slot that ran it"
)
t.run_seconds(1.0) -- the window cadence again
ui = ui_controls.state(operator)
assert(
    rows(ui.program_slots)[1].runs == 3 and rows(ui.program_slots)[1].faults == 1,
    "the fault tally is the slot's, not the file's"
)

-- ---- the edit of a running program takes ----------------------------------
t.run_seconds(0.5)
local PREFIX = "return { text = 'filtered: ' .. content }"
ui_files.save(operator, PREFIX)
t.tick()
drain_all()
t.say(speaker, ";medical to the lab")
t.run_ticks(2)
assert(
    said(listener, "filtered: medical to the lab"),
    "the save recompiled the running program: " .. table.concat(t.messages(listener), " | ")
)
assert(
    #compiled_here() == 4,
    "every distinct body compiled is its own row, the old ones intact"
)

-- ---- a bound file cannot be deleted ---------------------------------------
ui_files.address(operator, file, "delete")
t.tick()
assert(
    heard(operator, "unload it first"),
    "deleting what a program slot runs refuses and SAYS so: "
        .. table.concat(t.messages(operator), " | ")
)
assert(#t.ledger_rows("file_deleted") == 0, "and nothing was deleted")
ui = ui_controls.state(operator)
assert(
    ui_controls.label_reference(rows(ui.program_slots)[1].state, "structural") == "program_slots.state.loaded",
    "still loaded"
)

-- ---- unload, and the tower is stock again ----------------------------------
ui_files.program(operator, "carry")
t.tick()
ui = ui_controls.state(operator)
assert(
    ui_controls.label_reference(rows(ui.program_slots)[1].state, "structural") == "program_slots.state.empty",
    "emptied"
)
local unloaded = t.ledger_rows("disl_program_unloaded")
assert(#unloaded == 1 and unloaded[1].uid == uid, "the unload is on the record")

drain_all()
t.say(speaker, ";stock hardware is honest hardware")
t.run_ticks(2)
assert(
    said(listener, "stock hardware is honest hardware"),
    "with nothing bound the words pass as they stand"
)
-- Three successful runs on the record (the faulting one is a
-- `disl_fault` row, not a transcript) and the unload added none.
assert(#slot_rows.of("disl_run", "carry") == 3, "an empty slot runs nothing")
