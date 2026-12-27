-- Builds the pack's roof originals from the drawn sources (a membrane panel,
-- a parapet in half-edges, a patch and a flashing strip). Sources are read,
-- never written. Run from the pack root:
--   aseprite -b --script-param src=<dir with roof_*.aseprite> \
--     --script-param out=assets/originals/art/turf --script tools/art/roof/import.lua
--
-- Adds what the bake and the engine's `edge_join` need beyond the drawing:
-- the panel's tag as `idle-s` (the `Slice` recipe reads a facing), one whole
-- edge a side for the editor's swatch, and each inside-corner half with its
-- corner square, which lies 8 px past the tile.
local src, out = app.params.src, app.params.out
assert(src and out, "pass src= and out=")

local TILE, REACH = 32, 8
local STEP = { n = { 0, -1 }, e = { 1, 0 }, s = { 0, 1 }, w = { -1, 0 } }
local OPPOSITE = { n = "s", s = "n", e = "w", w = "e" }
local ENDS = { { "n", { "w", "e" } }, { "e", { "n", "s" } }, { "s", { "w", "e" } }, { "w", { "n", "s" } } }

local function open(name)
  return assert(app.open(app.fs.joinPath(src, name .. ".aseprite")), "missing " .. name)
end

local function save(sprite, name)
  sprite:saveCopyAs(app.fs.joinPath(out, name .. ".aseprite"))
end

local function frame_of(sprite, tag_name)
  for _, tag in ipairs(sprite.tags) do
    if tag.name == tag_name then return tag.fromFrame end
  end
  error("no tag " .. tag_name)
end

local function flat(sprite, tag_name)
  local image = Image(sprite.spec)
  image:drawSprite(sprite, frame_of(sprite, tag_name))
  return image
end

-- `inner_ne` or, as it may be spelled, the letters the other way round.
local function inner_tag(a, b)
  return "inner_" .. ((a == "n" or a == "s") and a .. b or b .. a)
end

local panel = open("roof_membrane")
assert(panel.width == 2 * TILE and panel.height == 6 * TILE, "the panel is 2x6 tiles")
panel.tags[1].name = "idle-s"
save(panel, "roof_membrane")

for _, name in ipairs({ "roof_patch", "roof_flashing" }) do save(open(name), name) end

local parapet = open("roof_parapet")
assert(parapet.width == TILE and parapet.height == TILE, "parapet pieces are one tile")
save(parapet, "roof_parapet")

-- One tagged document, a frame a picture.
local function document(name, size, pictures)
  local sprite = Sprite(size, size, ColorMode.RGB)
  sprite:setPalette(parapet.palettes[1])
  local layer = sprite.layers[1]
  layer.name = "wall"
  for index, picture in ipairs(pictures) do
    if index > 1 then sprite:newEmptyFrame() end
    sprite:newCel(layer, index, picture.image, Point(0, 0))
    sprite:newTag(index, index).name = picture.tag
  end
  save(sprite, name)
end

local whole, corners = {}, {}
for _, row in ipairs(ENDS) do
  local edge, ends = row[1], row[2]
  local image = flat(parapet, edge .. "_" .. ends[1] .. "_run")
  image:drawImage(flat(parapet, edge .. "_" .. ends[2] .. "_run"))
  whole[#whole + 1] = { tag = edge, image = image }
  for _, stop in ipairs(ends) do
    local size = TILE + 2 * REACH
    local wide = Image(size, size, ColorMode.RGB)
    wide:drawImage(flat(parapet, edge .. "_" .. stop .. "_run"), Point(REACH, REACH))
    local step = STEP[stop]
    wide:drawImage(flat(parapet, inner_tag(edge, OPPOSITE[stop])),
      Point(REACH + TILE * step[1], REACH + TILE * step[2]))
    corners[#corners + 1] = { tag = edge .. "_" .. stop .. "_inner", image = wide }
  end
end
document("roof_parapet_edges", TILE, whole)
document("roof_parapet_corners", TILE + 2 * REACH, corners)
