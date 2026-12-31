-- Canonical paint registries shared by decals, conduits, floor presets,
-- and in-game painting tools. Department-matched decal hues pull directly
-- from `@lib/colors/palette`.
local palette = require("@lib/colors/palette")

local paints = {}

export type PaintEntry = {
    read id: string,
    read hex: string,
}

local function entry(id: string, hex: string): PaintEntry
    return table.freeze({ id = id, hex = hex })
end

-- Floor-decal paints: tg's `/obj/effect/turf_decal/tile/*` subtypes
-- (code/game/objects/effects/decals/turfdecal/tilecoloring.dm). Alpha is
-- declared per decal (`trim_opacity`, `mark_opacity`), so tg's per-paint
-- alpha exceptions for `bar` (130) and `neutral` (50) normalize to 110.
local decal_colors: { PaintEntry } = {
    entry("blue", palette.departments.medical.hex),     -- #52B4E9, tilecoloring.dm:45-47
    entry("dark_blue", "#486091"),                        -- :52-54
    entry("green", "#9FED58"),                            -- :60-62
    entry("dark_green", "#439C1E"),                       -- :68-70
    entry("yellow", "#EFB341"),                           -- :76-78
    entry("red", palette.departments.security.hex),       -- #DE3A3A, :84-86
    entry("dark_red", "#B11111"),                         -- :92-94
    entry("bar", "#791500"),                              -- :100-103 (alpha 130 dropped)
    entry("purple", "#D381C9"),                           -- :109-111
    entry("brown", "#A46106"),                            -- :117-119
    entry("neutral", "#D4D4D4"),                          -- :125-128 (alpha 50 dropped)
    entry("white", "#FFFFFF"),                            -- trimline/white & paintable decals
    entry("dark", "#0E0F0F"),                             -- :134-136
}
table.freeze(decal_colors)

local decal_defaults: { string } = table.freeze({
    "blue", "red", "yellow", "green", "dark", "neutral",
})

paints.decal = table.freeze({
    colors = decal_colors,
    defaults = decal_defaults,
    -- tg alpha for a tile or trimline decal (tilecoloring.dm:5, :170).
    -- Markings and stripes take the base 255 (decal.dm:54-59).
    trim_opacity = 110,
    mark_opacity = 255,
    -- Wound-handler-only deck-pool red (BLOOD_COLOR_RED, colors.dm:225).
    -- Kept out of `colors` so the painter dial never exposes blood paint.
    blood_hex = "#AA1010",
})

-- Pipe paints: names and order follow tg's `GLOB.pipe_paint_colors`
-- (code/_globalvars/lists/piping_colors_lists.dm:2-15), plus white.
local pipe_colors: { PaintEntry } = {
    entry("omni", "#EEEEEE"),
    entry("green", "#50BE5F"),
    entry("blue", "#5491E8"),
    entry("red", "#F04137"),
    entry("orange", "#DDA257"),
    entry("cyan", "#62C6CE"),
    entry("dark", "#55585C"),
    entry("yellow", "#F0DA50"),
    entry("brown", "#AC9672"),
    entry("pink", "#DC79B4"),
    entry("purple", "#9F6CA8"),
    entry("violet", "#997ACE"),
    entry("white", "#EDEAE3"),
}
table.freeze(pipe_colors)

local pipe_defaults: { string } = table.freeze({
    "cyan", "red", "white", "blue", "dark",
})

paints.pipe = table.freeze({
    colors = pipe_colors,
    defaults = pipe_defaults,
})

local floor_colors: { PaintEntry } = {
    entry("white", "#FFFFFF"),
    entry("gray", "#979797"),
    entry("dark", "#414246"),
}
table.freeze(floor_colors)

paints.floor = table.freeze({
    white = "#FFFFFF",
    gray = "#979797",
    dark = "#414246",
    titanium_white = "#F1EAEC",
    titanium_blue = "#72BFE8",
    nonslip_yellow = "#FFC40C",
    colors = floor_colors,
})

return table.freeze(paints)
