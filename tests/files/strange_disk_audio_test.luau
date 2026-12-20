local power = require("@helpers/power")
local ui_controls = require("@helpers/ui_controls")
local ui_files = require("@helpers/ui_files")
local rows, text, number = ui_controls.rows, ui_controls.text, ui_controls.number

-- Opening a strange disk's `Adam.HC` starts a looping tone sequence on
-- the viewing terminal (`content/lib/file_readers/strange_disk.luau`),
-- keeps it playing across multiple viewers and multiple open `.HC` files
-- until the last `.HC` viewer leaves, and stops it when switching away,
-- closing, ejecting the disk, or unpowering the terminal.
local CLOSET = [==[(
    name: "strange audio closet",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "######",
                "#o...#",
                "#...g#",
                "######",
            ],
            structures: [
                (2, 1, "player_spawn"),
                (1, 2, "apc"),
            ],
            machines: [
                (3, 1, "programming_terminal"),
            ],
            items: [
                (2, 1, "floppy_disk.strange"),
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
    ],
)]==]

local function file_addr(viewer: number, store: string, name: string, ext: string): string
    local ui = ui_controls.state(viewer)
    for _, row in ipairs(rows(ui.files)) do
        if row.store == store and row.name == name and row.ext == ext then
            return text(row.store)
                .. ":"
                .. string.format("%d", number(row.uid))
                .. ":"
                .. text(row.binding)
        end
    end
    error(("missing file %s:%s.%s"):format(store, name, ext))
end

local function note_count_of(value: unknown): number?
    if type(value) == "number" then
        return value
    end
    if type(value) == "string" then
        return tonumber(value)
    end
    return nil
end

local function audio_events(): { { [string]: unknown } }
    local out: { { [string]: unknown } } = {}
    for _, row in ipairs(t.ledger_rows("lunatic/tfs:strange_disk_audio")) do
        table.insert(out, row.fields :: { [string]: unknown })
    end
    return out
end

t.world(CLOSET, 7)
local alice = t.join()
local bob = t.join()
t.tick()
t.run_seconds(3)

-- Dock the strange disk into the powered terminal.
t.click(alice, 2, 1, assert(t.target_at(alice, 2, 1, "floppy_disk.strange")))
t.run_ticks(2)
t.click(alice, 3, 1, assert(t.target_at(alice, 3, 1, "programming_terminal")))
t.tick()
assert(#audio_events() == 0, "docking a strange disk alone does not start playback")

-- Open the terminal and create an ordinary markdown file on the host.
t.click(alice, 3, 1, assert(t.target_at(alice, 3, 1, "programming_terminal")))
t.tick()
ui_files.create(alice, "host", "md", "notes")
t.tick()
assert(#audio_events() == 0, "ordinary files trigger no strange-disk playback")

-- ---- opening Adam.HC starts playback --------------------------------
ui_files.address(alice, file_addr(alice, "media", "Adam", "HC"), "open")
t.tick()
local events = audio_events()
assert(#events == 1, ("opening Adam.HC starts one sequence, got %d"):format(#events))
assert(events[1].playing == true, "first audio event marks playback started")
local note_count = note_count_of(events[1].notes)
assert(
    note_count ~= nil and note_count > 0 and note_count <= 128,
    "started sequence carries bounded generated notes"
)

-- ---- two viewers keep playback alive until the second closes --------
t.click(bob, 3, 1, assert(t.target_at(bob, 3, 1, "programming_terminal")))
t.tick()
ui_files.address(bob, file_addr(bob, "media", "Adam", "HC"), "open")
t.tick()
assert(#audio_events() == 1, "a second viewer opening Adam.HC does not restart playback")

t.ui_close(alice)
t.tick()
assert(#audio_events() == 1, "closing the first viewer leaves playback running for the second")

t.ui_close(bob)
t.tick()
events = audio_events()
assert(#events == 2, ("closing the last viewer stops playback, got %d events"):format(#events))
assert(events[2].playing == false, "second audio event marks playback stopped")

-- ---- switching away to another file stops playback ------------------
t.click(alice, 3, 1, assert(t.target_at(alice, 3, 1, "programming_terminal")))
t.tick()
ui_files.address(alice, file_addr(alice, "media", "Adam", "HC"), "open")
t.tick()
events = audio_events()
assert(#events == 3 and events[3].playing == true, "reopening Adam.HC starts playback again")

ui_files.address(alice, file_addr(alice, "host", "notes", "md"), "open")
t.tick()
events = audio_events()
assert(#events == 4 and events[4].playing == false, "switching to notes.md stops playback")

-- ---- ejecting the disk while viewing stops playback -----------------
ui_files.address(alice, file_addr(alice, "media", "Adam", "HC"), "open")
t.tick()
events = audio_events()
assert(#events == 5 and events[5].playing == true, "switching back to Adam.HC resumes playback")

ui_controls.press(alice, "/drive/media/eject")
t.tick()
events = audio_events()
assert(#events == 6 and events[6].playing == false, "ejecting the strange disk stops playback")

-- ---- two .HC files on the same device fall back when one closes -----
-- Re-dock the ejected disk and copy Adam.HC onto the terminal's host
-- store so alice and bob can view two distinct .HC files at once.
t.ui_close(alice)
t.tick()
if t.hands(alice).held ~= "floppy_disk.strange" then
    t.swap_hands(alice)
    t.tick()
end
assert(t.hands(alice).held == "floppy_disk.strange", "ejected strange disk returned to alice's hand")
t.click(alice, 3, 1, assert(t.target_at(alice, 3, 1, "programming_terminal")))
t.tick()
t.click(alice, 3, 1, assert(t.target_at(alice, 3, 1, "programming_terminal")))
t.tick()
ui_files.address(alice, file_addr(alice, "media", "Adam", "HC"), "copy")
t.tick()

ui_files.address(alice, file_addr(alice, "media", "Adam", "HC"), "open")
t.tick()
events = audio_events()
assert(#events == 7 and events[7].playing == true, "opening media Adam.HC starts playback")

t.click(bob, 3, 1, assert(t.target_at(bob, 3, 1, "programming_terminal")))
t.tick()
ui_files.address(bob, file_addr(bob, "host", "Adam", "HC"), "open")
t.tick()
events = audio_events()
assert(
    #events == 9 and events[8].playing == false and events[9].playing == true,
    ("opening a second .HC file switches active playback, got %d events"):format(#events)
)

t.ui_close(bob)
t.tick()
events = audio_events()
assert(
    #events == 11 and events[10].playing == false and events[11].playing == true,
    ("closing bob's .HC file falls back to alice's still-open Adam.HC, got %d events"):format(
        #events
    )
)
local fallback_notes = note_count_of(events[11].notes)
assert(
    fallback_notes ~= nil and fallback_notes > 0 and fallback_notes <= 128,
    "fallback playback carries bounded generated notes"
)

t.ui_close(alice)
t.tick()
events = audio_events()
assert(
    #events == 12 and events[12].playing == false,
    ("closing the remaining .HC viewer stops playback, got %d events"):format(#events)
)

-- ---- unpowering the terminal while viewing Adam.HC stops playback ---
t.click(alice, 3, 1, assert(t.target_at(alice, 3, 1, "programming_terminal")))
t.tick()
ui_files.address(alice, file_addr(alice, "media", "Adam", "HC"), "open")
t.tick()
events = audio_events()
assert(#events == 13 and events[13].playing == true, "reopening Adam.HC starts playback before outage")

power.cut({ { 4, 2 } }, { { 1, 2 } })
t.run_seconds(1.5)
events = audio_events()
assert(
    #events == 14 and events[14].playing == false,
    ("unpowering the terminal while viewing Adam.HC stops playback, got %d events"):format(#events)
)

assert(#t.script_errors() == 0, "strange-disk audio lifecycle ran without script errors")
