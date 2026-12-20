local ui_controls = require("@helpers/ui_controls")

-- EVERY WORD A PLAYER READS COMES OUT OF THE CATALOG, and this is the
-- three ways it gets there.
--
--   1. A pack line: content emits a KEY and arguments, and the socket
--      resolves it for the one recipient reading it. The Luau file
--      spells no sentence at all (docs/LOCALIZATION.md 3).
--   2. A panel row: a document carries a typed structural reference and
--      the pack owns the word (docs/tgui/labels.md).
--   3. An engine line the pack would rather word itself: the engine
--      renders the mechanism plainly, `server_locale/en.json` overrides it,
--      and the override is what a crewman hears.
--
-- The three together are the claim the whole effort makes: nothing on
-- screen is a string the engine or the pack wrote in code.
--
-- SEED-PINNED so the die's face is a fact rather than a range; the
-- assertion below matches whichever line that face earns, because a
-- bad roll is its own sentence and not a clause glued onto this one.
t.world(
    [==[(
    name: "phrasebook",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'E': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Door)),
    },
    blends: {
        "canister_air": (rows: [("o2", 392.86967015394526), ("n2", 1477.93828296008)], temperature_k: 293.15, amount: per_m3),
    },
    levels: [
        (
            structures: [
                (1, 1, "player_spawn"),
                (2, 2, "canister", { "blend": "canister_air", "open": true }),
            ],
            rows: [
                "######",
                "#....#",
                "#...E#",
                "#....#",
                "######",
            ],
            items: [(1, 1, "d6")],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
        "......",
        "......",
    ],
)]==],
    2
)

local p = t.join()
t.tick()

local function tree_has_text(node: unknown, want: string): boolean
    if type(node) ~= "table" then
        return false
    end
    local rec = ui_controls.record(node)
    if rec.text == want or rec.label == want or rec.title == want or rec.value == want then
        return true
    end
    for _, child in pairs(rec) do
        if type(child) == "table" and tree_has_text(child, want) then
            return true
        end
    end
    return false
end

local function heard(who: number, needle: string): string?
    for _, line in ipairs(t.messages(who)) do
        if line:find(needle, 1, true) then
            return line
        end
    end
    return nil
end

-- ---------------------------------------------------------------
-- 1. A PACK LINE. The die's file names `items.d6.roll` and passes the
--    face; the sentence it comes out as is `locale/en.json`'s, and it
--    is English because this session asked for no other language.
-- ---------------------------------------------------------------
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "d6")))
t.tick()
assert(t.hands(p).held == "d6", "the die is in hand")
local _ = t.messages(p)
t.use_self(p)
t.run_ticks(2)
local rolled = heard(p, "You roll the d6. It lands on ")
assert(
    rolled ~= nil,
    "the roller is told what it landed on: " .. table.concat(t.messages(p), " | ")
)
-- The face is an ARGUMENT, so the number is in the sentence rather than
-- the sentence being built around it.
local face = rolled:match("It lands on (%d+)%.")
local face_number = if face then tonumber(face) else nil
assert(
    face_number ~= nil and face_number >= 1 and face_number <= 6,
    "with the face substituted into it: " .. rolled
)
t.drop(p)
t.run_ticks(2)

-- ---------------------------------------------------------------
-- 2. A PANEL ROW. Not one word of this document is engine prose: the
--    pack streams typed live properties and renders its labels from the
--    pack catalog (`locale/en.json`), while substance names stay the
--    pack's own nouns.
-- ---------------------------------------------------------------
t.click(p, 2, 2, assert(t.target_at(p, 2, 2)))
t.tick()
local ui = ui_controls.record(t.ui(p))
assert(ui ~= nil and ui.document == "script", "the canister opens its window")
assert(ui_controls.live_value(ui, "port_connected") == false, "a bottle standing on the deck is loose")
assert(ui_controls.live_value(ui, "valve_open") == true, "the valve starts open")

local tree = t.ui_tree(p)
assert(tree_has_text(tree, "port"), "port label comes from the pack catalog")
assert(tree_has_text(tree, "loose"), "loose value comes from the pack catalog")
assert(tree_has_text(tree, "release valve"), "valve label comes from the pack catalog")
assert(tree_has_text(tree, "regulator"), "regulator label comes from the pack catalog")
assert(tree_has_text(tree, "contents"), "contents heading comes from the pack catalog")

local matter = ui_controls.record(assert(ui_controls.live_value(ui, "matter.holder"), "matter.holder streams"))
-- What a substance is CALLED is the pack's own word and travels as
-- itself: content wrote it, so nothing looks it up.
local named = false
for _, state in ipairs(ui_controls.rows(matter.states or {})) do
    for _, row in ipairs(ui_controls.rows(state.rows or {})) do
        named = named or row.name == "oxygen"
    end
end
assert(named, "a substance keeps the name its own file gave it")
t.ui_close(p)
t.tick()

-- ---------------------------------------------------------------
-- 3. AN ENGINE LINE, IN THIS STATION'S WORDS. The engine renders
--    `engine.door.unpowered` as what stopped -- "It has no power to
--    move." -- and `server_locale/en.json` overrides it with the fiction. A
--    crewman hears the override and never the mechanism.
-- ---------------------------------------------------------------
local _ = t.messages(p)
for _ = 1, 4 do
    t.move(p, "east")
    t.run_ticks(5)
end
t.move(p, "south")
t.run_ticks(5)
t.move(p, "east")
t.run_ticks(5)
assert(not assert(t.door_at(4, 2)).open, "an airlock with no mains behind it stays shut")
assert(
    heard(p, "The airlock's motors are dead.") ~= nil,
    "and it is refused in the pack's words: " .. table.concat(t.messages(p), " | ")
)
assert(
    heard(p, "It has no power to move.") == nil,
    "never in the engine's, which the override replaced"
)

print(
    "localization: a keyed line, a document of ids, and the engine's own key said in the pack's words"
)
