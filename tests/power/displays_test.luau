local ui_controls = require("@helpers/ui_controls")

-- The two wall displays at their player seam: both arrive on their
-- wall brackets, the status board starts blank, its two bounded fields
-- become uppercase entity fields, bad text changes nothing, and Clear
-- returns it to the blank state. Clock digit composition, status line
-- layout, and the native one-second refresh cadence are engine tests;
-- no per-tick Luau runs here.

t.world(
    [==[(
    name: "display bench",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "######",
            ],
            structures: [
                (4, 1, "player_spawn"),
                (2, 1, "digital_clock", { "mount": "north" }),
                (3, 1, "status_display", { "mount": "north" }),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
)]==],
    0
)

local p = t.join()
t.tick()

local clock = t.structure_at(2, 1)
assert(clock and clock.id == "digital_clock", "the map stands up the shift clock")
assert(clock.sprite == "digital_clock_n", "the clock faces its north wall")
assert(#clock.overlays == 0, "clock digits are client-derived, not scripted overlays")

local status = assert(t.structure_at(3, 1))
assert(status and status.id == "status_display", "the map stands up the message board")
assert(status.sprite == "status_display_n", "the board faces its north wall")
assert(#status.overlays == 0, "status text is client-derived, not scripted overlays")
assert(
    status.fields["lunatic/tfs:display_line1"] == nil
        and status.fields["lunatic/tfs:display_line2"] == nil,
    "a new status display is blank"
)

t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "status_display")))
t.tick()
local panel = ui_controls.record(assert(t.ui(p)))
assert(
    panel
        and panel.document == "script"
        and ui_controls.record(panel.data).kind == "status_display",
    "clicking the board opens its declared controls"
)
local actions: { [string]: number } = {}
for _, row in ipairs(ui_controls.rows(assert(panel.actions))) do
    actions[ui_controls.text(row.id)] = ui_controls.number(row.input)
end
assert(actions.line1 == 40, "the top line is bounded to forty characters")
assert(actions.line2 == 40, "the bottom line is bounded to forty characters")
assert(actions.clear == 0, "Clear takes no text input")

ui_controls.script_input(p, "line1", "shift #3: go! @ 00:30")
t.tick()
status = assert(t.structure_at(3, 1))
assert(
    status.fields["lunatic/tfs:display_line1"] == "SHIFT #3: GO! @ 00:30",
    "the top line is stored in the uppercase form the face draws"
)
assert(
    status.fields["lunatic/tfs:display_line2"] == nil,
    "programming one line leaves the other blank"
)

ui_controls.script_input(p, "line2", "- eta -")
t.tick()
status = assert(t.structure_at(3, 1))
assert(
    status.fields["lunatic/tfs:display_line2"] == "- ETA -",
    "the lower line preserves the delimiters used for short-header emphasis"
)

local forty = "0123456789012345678901234567890123456789"
ui_controls.script_input(p, "line1", forty)
t.tick()
assert(
    assert(t.structure_at(3, 1)).fields["lunatic/tfs:display_line1"] == forty,
    "forty characters fit exactly"
)

local forty_one = forty .. "0"
ui_controls.script_input(p, "line1", forty_one)
t.tick()
assert(
    assert(t.structure_at(3, 1)).fields["lunatic/tfs:display_line1"] == forty,
    "the rendered input caps a forty-first character before submission"
)

-- The grammar starts with tg's command-console `reject_bad_text`
-- boundary (`code/game/machinery/computer/communications.dm:386-392`):
-- slashes, backslashes, angle brackets, non-ASCII text, and all-whitespace
-- strings cannot reach the bitmap face. These controls are single-line,
-- so they intentionally reject tab/newline and every other control too.
local bad_inputs = { "NO/ENTRY", "NO\\ENTRY", "NO<ENTRY", "NO>ENTRY", "NO\nENTRY", "CAFÉ", "   " }
for _, value in ipairs(bad_inputs) do
    ui_controls.script_input(p, "line1", value)
    t.tick()
    assert(
        assert(t.structure_at(3, 1)).fields["lunatic/tfs:display_line1"] == forty,
        "unrenderable status text changes nothing: " .. value
    )
end

ui_controls.script_action(p, "clear")
t.tick()
status = assert(t.structure_at(3, 1))
assert(
    status.fields["lunatic/tfs:display_line1"] == nil
        and status.fields["lunatic/tfs:display_line2"] == nil,
    "Clear restores the status display's blank state"
)
