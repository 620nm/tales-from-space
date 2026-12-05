local clock = require("@helpers/clock")
local ui_controls = require("@helpers/ui_controls")

local function script_data(panel: ui_controls.Record): ui_controls.Record
    return ui_controls.record(panel.data)
end

-- Player seam for a paper copy: the script document supplies controls while
-- the native document job owns admission, timing, stock, and output.
local function control(player: number, channel: string, suffix: string)
    local address = assert(t.ui_document(player, channel), "document address is available")
    return "doc/" .. address.document .. "/" .. address.generation .. suffix
end

t.world(
    [==[(
    name: "copy room",
    legend: { '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])), '#': (composition: (components: [(component: "station_base"), (component: "wall")])), 'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)), 'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])), 'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)) },
    levels: [
        (
            rows: ["#######", "#Gao..#", "#.....#", "#.....#", "#######"],
            structures: [(4, 2, "player_spawn"), (0, 0, "apc"), (1, 0, "apc"), (2, 0, "apc"), (3, 0, "apc"), (4, 0, "apc"), (5, 0, "apc"), (6, 0, "apc"), (0, 1, "apc"), (1, 1, "apc"), (2, 1, "apc"), (4, 1, "apc"), (5, 1, "apc"), (6, 1, "apc"), (0, 2, "apc"), (1, 2, "apc"), (2, 2, "apc"), (3, 2, "apc"), (4, 2, "apc"), (5, 2, "apc"), (6, 2, "apc"), (0, 3, "apc"), (1, 3, "apc"), (2, 3, "apc"), (3, 3, "apc"), (4, 3, "apc"), (5, 3, "apc"), (6, 3, "apc"), (0, 4, "apc"), (1, 4, "apc"), (2, 4, "apc"), (3, 4, "apc"), (4, 4, "apc"), (5, 4, "apc"), (6, 4, "apc")],
            machines: [(4, 1, "photocopier")],
            items: [
                (4, 2, "paper"), (3, 2, "four_color_pen"),
                (4, 3, "paper_bin"), (3, 3, "toner_cartridge"),
            ],
            conduits: [
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
)]==],
    0
)

local p = t.join()
-- Everything said to the player since the last drain, as one text.
local function said(): string
    return table.concat(t.messages(p), "\n")
end
t.run_ticks(3)
local paper = assert(t.target_at(p, 4, 2, "paper"), "a sheet is available")
t.click(p, 4, 2, paper)
t.run_ticks(5)
-- A blank sheet is read-only until a real held writer is applied.
t.ui_close(p, "writing")
local pen = assert(t.target_at(p, 3, 2, "four_color_pen"), "a writer is available")
t.click(p, 3, 2, pen)
t.run_ticks(2)
if t.hands(p).held ~= "four_color_pen" then
    t.swap_hands(p)
    t.run_ticks(1)
end
assert(t.hands(p).held == "four_color_pen", "the writer is held")
-- A writer is no medium for the copier's drive (lib/media_drive.luau): it
-- declines, and the pen stays in hand with nothing said of the slot.
t.messages(p)
t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "photocopier")))
t.run_ticks(2)
assert(t.hands(p).held == "four_color_pen", "a declined medium stays in hand")
local lines = said()
assert(
    not lines:find("It is locked.", 1, true) and not lines:find("There is already", 1, true),
    "and nothing is said of the slot"
)
t.use_self(p)
t.run_ticks(1)
t.use_on_other(p)
t.run_ticks(2)
local draft = control(p, "writing", "/paper/draft")
t.ui_edit(p, draft, "copy this")
t.ui_press(p, control(p, "writing", "/paper/commit"))
t.run_ticks(2)
local written_panel =
    ui_controls.record(assert(t.ui(p, "writing"), "the source writer remains open after commit"))
local written_data = script_data(written_panel)
local committed = ui_controls.rows(written_data.committed)
assert(
    #committed == 1 and committed[1].text == "copy this",
    "the copier source contains the committed text"
)
assert(
    ui_controls.record(committed[1].style).color == "#FF0000",
    "the source keeps the pen's selected color"
)
t.drop(p)
t.run_ticks(1)
t.swap_hands(p)
t.run_ticks(1)
t.ui_close(p, "writing")
assert(t.hands(p).held == "paper", "the written source sheet is active")

local copier = assert(t.target_at(p, 4, 1, "photocopier"), "the copier is present")
t.drop(p)
t.run_ticks(1)
-- Open the provider before loading the medium; the panel remains focused
-- while the player picks up the sheet and clicks the drive.
t.click(p, 4, 1, copier)
t.run_ticks(3)
assert(t.ui(p, "copier"), "the copier opens before loading")
local floor_paper = assert(t.target_at(p, 4, 2, "paper"), "the written sheet is on the floor")
t.click(p, 4, 2, floor_paper)
t.run_ticks(1)
assert(t.hands(p).held == "paper", "the source sheet is picked up before loading")
t.click(p, 4, 1, copier)
t.run_ticks(2)
assert(t.hands(p).held == nil, "the source sheet is docked")
local panel =
    ui_controls.record(assert(t.ui(p, "copier"), "the copier panel refreshes after loading"))
local data = script_data(panel)
assert(
    data.kind == "copier" and data.count == 1 and data.mode == "bw",
    "the copier exposes one BW copy as its default"
)
assert(data.paper == 30 and data.toner == 30, "the copier starts with counted supplies")
assert(#ui_controls.rows(data.original) > 0, "the copier previews the written source")
assert(data.busy ~= true, "the copier is idle before the copy")
assert(
    panel.status == nil or ui_controls.number(panel.status) >= 2,
    "the copier provider is actionable"
)
local papers_before = t.count_items("paper")

-- Loading consumes the hand-held sheet; copying is a native 4 s job
-- (content/lib/printing.luau `copy_seconds`, exact at every integer rate).
local copy_control = control(p, "copier", "/copy")
t.ui_press(p, copy_control)
t.run_ticks(2)
local started = ui_controls.state(p, "copier")
local started_data = script_data(started)
assert(started_data.busy == true, "the copier enters its native job")
t.run_ticks(clock.deadline_ticks(4.0) - 3)
assert(t.count_items("paper") == papers_before, "no output appears before the 4 s page")
t.run_ticks(1)
assert(t.count_items("paper") == papers_before + 1, "one completed copy lands on the machine tile")
data = script_data(ui_controls.state(p, "copier"))
assert(
    data.paper == 29 and data.toner == 29,
    "one paper and one toner are charged per completed copy batch"
)

-- A color batch preserves the source presentation and charges once per
-- output page. The source stays docked between batches.
local count_control = control(p, "copier", "/count")
t.ui_edit(p, count_control, "2")
t.ui_press(p, count_control, "change")
local mode_control = control(p, "copier", "/mode")
t.ui_edit(p, mode_control, "color")
t.ui_press(p, mode_control, "change")
t.run_ticks(1)
data = script_data(ui_controls.state(p, "copier"))
assert(data.count == 2 and data.mode == "color", "the copier accepts a two-page color batch")
-- The drive (lib/media_drive.luau) is locked while a job runs: the first
-- copy, offered to it then, stays in hand and the copier says so.
local first_copy = assert(t.target_at(p, 4, 1, "paper"), "the first copy is on the copier")
t.click(p, 4, 1, first_copy)
t.run_ticks(1)
t.ui_close(p, "writing")
assert(t.hands(p).held == "paper", "the first copy is held")
local batch_before = t.count_items("paper")
t.ui_press(p, control(p, "copier", "/copy"))
t.run_ticks(1)
t.messages(p)
t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "photocopier")))
t.run_ticks(1)
assert(t.hands(p).held == "paper" and said():find("It is locked.", 1, true), "a running job locks the drive")
t.run_ticks(clock.deadline_ticks(8.0))
assert(
    t.count_items("paper") == batch_before + 2,
    "a two-page batch completes one page per 4 s"
)
t.ui_close(p, "copier")
copier =
    assert(t.target_at(p, 4, 1, "photocopier"), "the copier remains reachable after a color batch")
-- Idle again, the drive still holds the original: the copy stays out.
t.messages(p)
t.click(p, 4, 1, copier)
t.run_ticks(2)
assert(
    t.hands(p).held == "paper" and said():find("There is already", 1, true),
    "an occupied drive says what is in it"
)
t.drop(p)
t.run_ticks(1)
t.click(p, 4, 1, copier)
t.run_ticks(2)
data = script_data(ui_controls.state(p, "copier"))
assert(
    data.paper == 27 and data.toner == 27 and data.busy ~= true,
    "a two-page batch charges one paper and toner per output"
)
local color_output = assert(t.target_at(p, 4, 1, "paper"), "a color output is readable")
t.click(p, 4, 1, color_output)
t.run_ticks(2)
local color_window =
    ui_controls.record(assert(t.ui(p, "writing"), "the color output opens as paper"))
local color_data = script_data(color_window)
assert(
    ui_controls.record(ui_controls.rows(color_data.committed)[1].style).color == "#FF0000",
    "color output preserves the source style"
)
t.ui_close(p, "writing")
t.drop(p)
t.run_ticks(1)

-- Both refill containers use the same generic resource transfer seam.
local paper_bin = assert(t.target_at(p, 4, 3, "paper_bin"), "a paper bin is available")
t.use_item(p, paper_bin, "alt_primary")
t.run_ticks(1)
assert(t.hands(p).held == "paper_bin", "the paper bin is held")
copier = assert(t.target_at(p, 4, 1, "photocopier"), "the copier remains reachable")
t.click(p, 4, 1, copier)
t.run_ticks(2)
t.drop(p)
t.run_ticks(1)
data = script_data(ui_controls.state(p, "copier"))
assert(data.paper == 30, "a paper bin restores copier stock")

local toner = assert(t.target_at(p, 3, 3, "toner_cartridge"), "a toner cartridge is available")
t.click(p, 3, 3, toner)
t.run_ticks(1)
assert(t.hands(p).held == "toner_cartridge", "the toner cartridge is held")
copier = assert(t.target_at(p, 4, 1, "photocopier"), "the copier remains reachable for toner")
t.click(p, 4, 1, copier)
t.run_ticks(2)
t.drop(p)
t.run_ticks(1)
data = script_data(ui_controls.state(p, "copier"))
assert(data.toner == 30, "a toner cartridge restores copier stock")

-- Eject lands the docked source in the ACTIVE hand when both are empty,
-- even when the active hand is not the first one (lib/media_drive.luau).
local hands = t.hands(p)
assert(hands[1] == nil and hands[2] == nil, "both hands are empty")
if t.hands(p).active ~= 2 then
    t.swap_hands(p)
    t.run_ticks(1)
end
assert(t.hands(p).active == 2, "the second hand is active")
if not t.ui(p, "copier") then
    t.click(p, 4, 1, assert(t.target_at(p, 4, 1, "photocopier")))
    t.run_ticks(2)
end
t.ui_press(p, control(p, "copier", "/eject"))
t.run_ticks(2)
assert(t.hands(p).held == "paper", "the ejected source lands in the active hand")
assert(t.hands(p)[1] == nil, "the inactive first hand stays empty")
