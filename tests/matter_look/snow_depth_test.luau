-- HCN snow shows how deep it lies (content/matter_appearances.luau `snow`):
-- a bare floor, a thin cover, then drifts, up to the 30 L wind can pile.
-- Its frost is laid in vacuum-cold air so none of it warms before the read.
local ML_PER_MOL = 27.025 / 0.9 -- content/substances/petrochemicals/hcn.luau

-- What a client draws for `ml` of snow: each part's rung and shade.
local function picture(ml: number): string
    t.world(
        string.format(
            [==[(
    name: "snow tray",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [(
        rows: ["#####", "#...#", "#####"],
        structures: [(1, 1, "player_spawn")],
        painted: [(1, 1, "cold"), (2, 1, "cold"), (3, 1, "snow")],
    )],
    roof: [".....", ".....", "....."],
    blends: {
        "cold": (rows: [("n2:gas", 100.0)], temperature_k: 94.0, amount: total),
        "snow": (rows: [("n2:gas", 100.0), ("hcn:solid", %.6f)], temperature_k: 94.0, amount: total),
    },
)]==],
            ml / ML_PER_MOL
        ),
        0
    )
    local player = t.join()
    t.tick()
    local parts: { string } = {}
    for _, part in t.seen_matter(player, 3, 1) do
        parts[#parts + 1] = `{part.rung}{part.tint}`
    end
    return table.concat(parts, " ")
end

assert(picture(20) == "", "a trace leaves the floor bare")
local DEPTHS_ML = { 100, 1000, 5000, 20000, 32000 }
local seen: { [string]: number } = {}
for _, ml in DEPTHS_ML do
    local drawn = picture(ml)
    assert(drawn ~= "", `{ml} mL of snow is drawn`)
    assert(seen[drawn] == nil, `{ml} mL looks like {tostring(seen[drawn])} mL: {drawn}`)
    seen[drawn] = ml
end
