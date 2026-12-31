local ui_controls = require("@helpers/ui_controls")

-- Who may name a color, and what an uncolored decal carries.
--
-- The pack declares `decal_colors.free = { map = true, play = false }`
-- (content/compositions.luau), which is one ruling in two halves: a
-- MAPPER may reach outside the palette, a crewman with a spray gun may
-- not. This spec holds both halves of it -- the map's freedom, and the
-- painter's want of a control to be unfree with.

-- ---------------------------------------------------------------
-- One plated strip, authored with the three kinds of color a decal
-- row can carry: a palette paint, a raw #RRGGBB, and none at all.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "authored decals",
    legend: {
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'w': (composition: (components: [(component: "station_base"), (component: "floor_tiles", color: Some("#FFFFFF"))])),
        'n': (composition: (components: [(component: "station_base"), (component: "nonslip_floor")])),
        't': (composition: (components: [(component: "station_base"), (component: "textured_floor", color: Some("#414246"))])),
        'e': (composition: (components: [(component: "station_base"), (component: "textured_floor_edge_n", color: Some("#414246"))])),
        'l': (composition: (components: [(component: "station_base"), (component: "textured_floor_large", color: Some("#FFFFFF"))])),
    },
    levels: [
        (
            rows: [
                "######",
                "#ooow#",
                "#onoo#",
                "#toel#",
                "######",
            ],
            structures: [(1, 1, "player_spawn")],
            items: [(1, 1, "decal_painter")],
            decals: [
                (x: 1, y: 1, decal: "trim", paint: Some("blue")),
                (x: 2, y: 1, decal: "trim", color: Some("#AABBCC")),
                (x: 3, y: 1, decal: "hazard_line"),
                (x: 4, y: 1, decal: "mark_arrow", facing: Some(4)),
                (x: 1, y: 2, decal: "tile_corner", paint: Some("blue"), facing: Some(1)),
                (x: 1, y: 2, decal: "tile_corner", paint: Some("red"), facing: Some(4)),
                (x: 1, y: 2, decal: "tile_corner", paint: Some("yellow"), facing: Some(2)),
                (x: 1, y: 2, decal: "tile_corner", paint: Some("green"), facing: Some(8)),
                (x: 2, y: 2, decal: "tile_alternating", paint: Some("white"), facing: Some(4)),
                (x: 3, y: 2, decal: "hazard_line", paint: Some("white")),
                (x: 4, y: 2, decal: "mark_square_fill", paint: Some("blue")),
                (x: 2, y: 3, decal: "hazard_line.warningline", paint: Some("red")),
                (x: 4, y: 3, decal: "mark_caution", paint: Some("yellow"), facing: Some(1)),
            ],
        ),
    ],
    roof: [
        "######",
        "######",
        "######",
        "######",
        "######",
    ],
)]==],
    7
)

local p = t.join()
t.tick()

-- ---- a palette paint is named, not spelled ----
local palette = t.decals_at(1, 1)[1]
assert(palette.paint == "blue" and palette.color == nil, "a paint id stays an id")

-- ---- and a map may spell one out ----
--
-- `free.map = true` is the whole reason this row loads at all. The
-- record keeps it as the raw color it was authored as, with no paint
-- id to pretend it came off the shelf.
local free = t.decals_at(2, 1)[1]
assert(free.color == "#AABBCC", "the map named a color of its own: " .. tostring(free.color))
assert(free.paint == nil, "and it is not a palette entry")

-- Two colors are two decals, never one run, so neither tile borrows
-- the other's seam: both draw their own box.
assert(table.concat(palette.sprites, "+") == "decal_trim_box", "the blue tile stands alone")
assert(table.concat(free.sprites, "+") == "decal_trim_box", "and so does the hand-mixed one")

-- ---- untinted hazard stripes keep their baked yellow default + dark overlay ----
local stripes = t.decals_at(3, 1)[1]
assert(stripes.decal == "hazard_line", "the stripes loaded")
assert(stripes.paint == nil and stripes.color == nil, "and keep their baked default yellow untinted")
assert(
    table.concat(stripes.sprites, "+") == "decal_hazard_box+decal_hazard_dark_box",
    "hazard_line emits both base and untinted dark overlay"
)

-- ---- four differently-colored tile_corner decals stack on one tile ----
local corners = t.decals_at(1, 2)
assert(#corners == 4, "four tile_corner facings stack on one tile: " .. #corners)
local corner_sprites: { [string]: string? } = {}
for _, row in ipairs(corners) do
    assert(row.decal == "tile_corner", "stacked corner decal id")
    corner_sprites[row.facing] = table.concat(row.sprites, "+")
end
assert(corner_sprites.n == "decal_tile_corner_nw", "north facing draws NW corner")
assert(corner_sprites.e == "decal_tile_corner_ne", "east facing draws NE corner")
assert(corner_sprites.s == "decal_tile_corner_se", "south facing draws SE corner")
assert(corner_sprites.w == "decal_tile_corner_sw", "west facing draws SW corner")

-- ---- alternating pattern, white hazard line, and tinted marks ----
local alt = t.decals_at(2, 2)[1]
assert(alt.decal == "tile_alternating" and alt.paint == "white", "tile_alternating accepts white paint")
assert(table.concat(alt.sprites, "+") == "decal_tile_alternating_ne_sw", "east facing draws NE+SW")
local white_stripes = t.decals_at(3, 2)[1]
assert(white_stripes.decal == "hazard_line" and white_stripes.paint == "white", "hazard_line accepts white paint")
assert(
    table.concat(white_stripes.sprites, "+") == "decal_hazard_box+decal_hazard_dark_box",
    "white hazard_line keeps its dark overlay"
)
local hz_base, hz_dark = nil, nil
for _, seen in ipairs(t.seen_composition(p, 3, 2)) do
    if seen.sprite == "decal_hazard_box" then hz_base = seen end
    if seen.sprite == "decal_hazard_dark_box" then hz_dark = seen end
end
assert(hz_base ~= nil and hz_base.color == "#FFFFFF", "white hazard_line tints base #FFFFFF")
assert(hz_dark ~= nil and hz_dark.color == nil and not hz_dark.pickable, "hazard_line dark overlay stays untinted and unpickable")
local blank_stripes = t.decals_at(2, 3)[1]
assert(blank_stripes.decal == "hazard_line.warningline" and blank_stripes.paint == "red", "hazard_line.warningline accepts departmental paint")
assert(table.concat(blank_stripes.sprites, "+") == "decal_hazard_box", "hazard_line.warningline emits no dark overlay")
local sq = t.decals_at(4, 2)[1]
assert(sq.decal == "mark_square_fill" and sq.paint == "blue", "mark_square_fill accepts departmental paint")

-- ---- white_floor and dark textured_floor disclose tinted bases and untinted floor_seam ----
local white_seen = t.seen_composition(p, 4, 1)
local white_base, white_seam = nil, nil
for _, seen in ipairs(white_seen) do
    if seen.sprite == "floor" then white_base = seen end
    if seen.sprite == "floor_seam" then white_seam = seen end
end
assert(white_base ~= nil and white_base.color == "#FFFFFF", "white_floor tints floor base #FFFFFF")
assert(white_seam ~= nil and white_seam.color == nil and not white_seam.pickable, "floor_seam stays untinted and unpickable")
local tex_base, tex_seam = nil, nil
for _, seen in ipairs(t.seen_composition(p, 1, 3)) do
    if seen.sprite == "textured_floor" then tex_base = seen end
    if seen.sprite == "floor_seam" then tex_seam = seen end
end
assert(tex_base ~= nil and tex_base.color == "#414246", "dark textured_floor tints base #414246")
assert(tex_seam ~= nil and tex_seam.color == nil and not tex_seam.pickable, "textured_floor shares untinted floor_seam")
local edge_base, edge_seam = nil, nil
for _, seen in ipairs(t.seen_composition(p, 3, 3)) do
    if seen.sprite == "textured_floor_edge_n" then edge_base = seen end
    if seen.sprite == "floor_edge_n_seam" then edge_seam = seen end
end
assert(edge_base ~= nil and edge_base.color == "#414246", "dark textured_floor_edge_n tints base #414246")
assert(edge_seam ~= nil and edge_seam.color == nil and not edge_seam.pickable, "floor_edge_n_seam stays untinted and unpickable")
local large_base, large_seam = nil, nil
for _, seen in ipairs(t.seen_composition(p, 4, 3)) do
    if seen.sprite == "textured_floor_large" then large_base = seen end
    if seen.sprite == "floor_large_seam" then large_seam = seen end
end
assert(large_base ~= nil and large_base.color == "#FFFFFF", "white textured_floor_large tints base #FFFFFF")
assert(large_seam ~= nil and large_seam.color == nil and not large_seam.pickable, "floor_large_seam stays untinted and unpickable")
assert(#t.decals_at(4, 3) == 1, "textured_floor_large accepts decals")

-- A mark is aimed rather than shaped: the map's cardinal bit comes back
-- as the letter the scripting surface speaks.
local arrow = t.decals_at(4, 1)[1]
assert(arrow.facing == "e", "the authored bit is the facing: " .. arrow.facing)
assert(table.concat(arrow.sprites, "+") == "decal_mark_arrow_e", "and picks the art")

-- ---- the other half: a crewman has no such freedom ----
--
-- `free.play = false`, so a raw color reaching `sim.decal.place` is
-- refused where the placement compiles. Nothing in this pack can put
-- one there: the painter's Paint dial is the palette and only the
-- palette, with no custom entry and no color wheel beside it, which is
-- tg's `set_painting_tool_color` (decal_painter.dm:135-138) deliberately
-- not ported. The engine's own refusal is covered by the engine's
-- `crates/lunatic-server/src/sim/decal_mutation/tests.rs` and
-- `sim/tests/script_v1_decals.rs`; what a spec here can hold is that
-- the pack offers no way to ask.
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "decal_painter")))
t.run_ticks(2)
t.use_self(p)
t.tick()
local swatches: { string } = {}
local data = ui_controls.record(ui_controls.state(p).data)
for _, dial in ipairs(ui_controls.rows(data.dials)) do
    if dial.key == "paint" then
        for _, opt in ipairs(ui_controls.rows(dial.options)) do
            table.insert(swatches, ui_controls.text(opt.label))
        end
    end
end
assert(#swatches == 13, "thirteen buttons on the paint dial: " .. #swatches)
for _, name in ipairs(swatches) do
    assert(name:sub(1, 1) ~= "#", "every one of them is a palette id, not a color: " .. name)
end
