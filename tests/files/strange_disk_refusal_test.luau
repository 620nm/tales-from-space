local ui_controls = require("@helpers/ui_controls")
local ui_files = require("@helpers/ui_files")
local rows, text, number = ui_controls.rows, ui_controls.text, ui_controls.number

-- The engine caps one mod at 16 live tone sequences. Seventeen terminals
-- each open a strange disk's `Adam.HC`: the seventeenth sequence answers
-- `sound.sequence.done` refused, so that device rows no playback, keeps
-- its file skipped while capacity frees, and plays once the file reopens
-- (`content/lib/file_readers/strange_disk.luau`).
local DEVICES = 17
local LIMIT = 16

local function wide_map(): string
    local machines, conduits = {}, {}
    for x = 1, DEVICES do
        table.insert(machines, ("(%d, 1, \"programming_terminal\")"):format(x))
    end
    for x = 1, DEVICES + 2 do
        for y = 1, 3 do
            for _, channel in ipairs({ "l1", "l2" }) do
                table.insert(
                    conduits,
                    ("(x: %d, y: %d, conduit: \"power\", channel: \"%s\", kind: \"cable\", facing: 15)"):format(
                        x,
                        y,
                        channel
                    )
                )
            end
        end
    end
    local wall = string.rep("#", DEVICES + 4)
    local floor = string.rep(".", DEVICES + 1)
    local roof = string.rep(".", DEVICES + 4)
    -- An outlet row under the walkway keeps every terminal in an outlet's reach.
    return ([==[(
    name: "strange refusal hall",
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
                "%s",
                "#%so#",
                "#%sg#",
                "#%s#",
                "%s",
            ],
            structures: [(1, 2, "player_spawn"), (%d, 2, "apn")],
            machines: [%s],
            conduits: [%s],
        ),
    ],
    roof: [
        "%s",
        "%s",
        "%s",
        "%s",
        "%s",
    ],
)]==]):format(
        wall,
        floor,
        floor,
        string.rep("o", DEVICES) .. "..",
        wall,
        DEVICES + 1,
        table.concat(machines, ", "),
        table.concat(conduits, ", "),
        roof,
        roof,
        roof,
        roof,
        roof
    )
end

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

local function playing_rows(value: boolean): number
    local count = 0
    for _, row in ipairs(t.ledger_rows("lunatic/tfs:strange_disk_audio")) do
        local fields = row.fields :: { [string]: unknown }
        if fields.playing == value then
            count += 1
        end
    end
    return count
end

local function refused_limit(): number
    local count = 0
    for _, row in ipairs(t.ledger_rows("ScriptEffectRefused")) do
        local fields = row :: { [string]: unknown }
        if fields.why == "owner_limit" then
            count += 1
        end
    end
    return count
end

local function walk_to_x(player: number, target_x: number): ()
    for _ = 1, 64 do
        local x, _ = t.pos(player)
        if x == target_x then
            return
        end
        t.move(player, if x < target_x then "east" else "west")
        t.run_ticks(12)
    end
    local x, y = t.pos(player)
    error(("player failed to reach x=%d (at %d,%d)"):format(target_x, x, y))
end

-- One viewer per terminal: dock a strange disk, open the terminal, open Adam.HC.
local function open_strange(player: number, target_x: number): ()
    walk_to_x(player, target_x)
    local x, y = t.pos(player)
    local terminal = assert(t.target_at(player, x, y - 1, "programming_terminal"))
    t.give(player, "floppy_disk.strange")
    t.tick()
    t.click(player, x, y - 1, terminal)
    t.tick()
    t.click(player, x, y - 1, terminal)
    t.tick()
    ui_files.address(player, file_addr(player, "media", "Adam", "HC"), "open")
    t.run_seconds(1)
end

t.world(wide_map(), 7)
local viewers = {}
for _ = 1, DEVICES do
    table.insert(viewers, t.join())
end
t.tick()
t.run_seconds(3)

for index = 1, LIMIT do
    open_strange(viewers[index], index)
end
t.run_seconds(2)
assert(playing_rows(true) == LIMIT, ("sixteen sequences start, got %d"):format(playing_rows(true)))

-- ---- the seventeenth sequence is refused: no playback row ------------
local last = viewers[DEVICES]
open_strange(last, DEVICES)
assert(playing_rows(true) == LIMIT, "a refused sequence rows no playback")
assert(refused_limit() == 1, "the engine rows the owner limit once")

-- ---- freed capacity leaves the refused file skipped ------------------
t.ui_close(viewers[1])
t.tick()
assert(playing_rows(false) == 1, "closing a playing viewer stops its playback")
assert(playing_rows(true) == LIMIT, "the refused device does not retry on its own")

-- ---- reopening the refused file plays it -----------------------------
t.ui_close(last)
t.tick()
assert(playing_rows(false) == 1, "closing a refused viewer rows no stop")
local x, y = t.pos(last)
t.click(last, x, y - 1, assert(t.target_at(last, x, y - 1, "programming_terminal")))
t.tick()
ui_files.address(last, file_addr(last, "media", "Adam", "HC"), "open")
t.run_seconds(1)
assert(playing_rows(true) == LIMIT + 1, "reopening the refused file starts playback")

assert(#t.script_errors() == 0, "the refusal branch ran without script errors")
