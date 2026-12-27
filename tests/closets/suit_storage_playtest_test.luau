-- The stocked suit storage unit in a map tried from the editor. Pack moves
-- stay inside a playtest, so this is where a unit assembled by them would
-- drop its parts: everything arrives in its place, and hands still move it.
local LIVE = [==[(
    name: "storage playtest live room",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(rows: ["#####", "#...#", "#####"], structures: [(3, 1, "player_spawn", { "fallback": true })])],
    roof: [".....", ".....", "....."],
)]==]
local POSTED = [==[(
    name: "storage playtest",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: ["####", "#..#", "####"],
            structures: [(1, 1, "player_spawn", { "fallback": true }), (2, 1, "suit_storage_unit.hea")],
        ),
    ],
    roof: ["....", "....", "...."],
)]==]

t.world(LIVE, 7)
local p = t.join()
t.run_ticks(3)
local post = t.post_playtest(p, POSTED)
assert(post.accepted, `the post is accepted: {post.reason}`)
local stands = t.inspect(t.body_id(p), "EntityPlane") :: { plane: number }
assert(stands.plane == post.plane, "the body stands in the playtest")
t.run_seconds(1)

local function loose(): string
    local found: { string } = {}
    for _, id in { "hea_suit", "hea_helmet", "power_cell", "power_cell.tier_2" } do
        if t.count_items(id) > 0 then
            found[#found + 1] = id
        end
    end
    return table.concat(found, ",")
end

local HEAD: SpecItemSite =
    { Seat = { owner = { root = "Body", path = {} }, seat = "headwear", at = { Index = 0 } } }

local x, y = t.pos(p)
local function click()
    t.click(p, x + 1, y, assert(t.target_at(p, x + 1, y, "suit_storage_unit.hea")))
    t.run_ticks(3)
end

assert(loose() == "", "nothing lies on the deck: " .. loose())
t.use_item(p, assert(t.target_at(p, x + 1, y, "suit_storage_unit.hea")), "secondary")
t.run_ticks(3)
assert(loose() == "", "opening spills nothing: " .. loose())
click()
assert(t.hands(p).held == "hea_helmet", "the helmet comes to hand")
t.equip(p)
t.run_ticks(3)
click()
assert(t.hands(p).held == "hea_suit", "then the suit")
t.equip(p)
t.run_ticks(3)
t.use_item_site(p, HEAD, "alt_primary")
t.run_ticks(3)
assert(t.hands(p).held == "power_cell", "the helmet came with its cell, and gives it up")
t.interact_item(p, HEAD)
t.run_ticks(3)
assert(t.hands(p).held == nil, "and takes it back")
assert(loose() == "", "still nothing on the deck: " .. loose())
assert(#t.script_errors() == 0, "no handler failed")
