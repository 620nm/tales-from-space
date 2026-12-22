-- Author script for rig_template.aseprite (Aseprite batch Lua).
-- Usage: aseprite -b --script rig_template.lua   (writes it beside this file)
-- A starting document for art with rig marks: a gray bench whose slab dips
-- under a lid. Rename, repaint or delete any layer; the rules are in
-- docs/art-reference/rig-marks-guide.md.

local W, H = 32, 32
-- Slab dip in pixels: frame 1 is the `idle` tag, the rest are `act`.
local DIPS = { 0, 0, 3, 1, 0 }
local MOMENT = 3 -- the frame the cue and the region mark

local function hex(rgb)
  return app.pixelColor.rgba(rgb >> 16, (rgb >> 8) & 255, rgb & 255, 255)
end

local OUTLINE, DARK, MID, LIGHT = hex(0x151824), hex(0x474a5b), hex(0x606375), hex(0xc5c7d4)
local GLOW = hex(0xffd60e)
local POSITION, AIM = hex(0xff0000), hex(0x00ff00)

local function canvas()
  local image = Image(W, H, ColorMode.RGB)
  image:clear(app.pixelColor.rgba(0, 0, 0, 0))
  return image
end

local function rect(image, x0, y0, x1, y1, color)
  for y = y0, y1 do
    for x = x0, x1 do
      image:putPixel(x, y, color)
    end
  end
end

local function box(image, x0, y0, x1, y1, fill, lit)
  rect(image, x0, y0, x1, y1, OUTLINE)
  rect(image, x0 + 1, y0 + 1, x1 - 1, y1 - 1, fill)
  rect(image, x0 + 1, y0 + 1, x1 - 1, y0 + 1, lit)
end

local function below(dip)
  local image = canvas()
  box(image, 4, 20, 27, 30, DARK, MID)
  box(image, 6, 14 + dip, 25, 20 + dip, MID, LIGHT)
  return image
end

local function point(dip)
  local image = canvas()
  image:putPixel(16, 16 + dip, POSITION)
  image:putPixel(16, 10 + dip, AIM)
  return image
end

local function region(dip)
  local image = canvas()
  rect(image, 8, 13 + dip, 23, 13 + dip, GLOW)
  return image
end

local function above()
  local image = canvas()
  box(image, 3, 23, 28, 28, MID, LIGHT)
  return image
end

local function cue()
  local image = canvas()
  rect(image, 0, 0, 2, 2, GLOW)
  return image
end

local here = app.fs.filePath(debug.getinfo(1, "S").source:sub(2))
local sprite = Sprite(W, H, ColorMode.RGB)

-- The pack palette, then the two mark colors as its last two swatches.
local palette = Palette({
  fromFile = app.fs.joinPath(here, "../../../../docs/art-reference/palettes/tales-from-space.gpl"),
})
local swatches = #palette
palette:resize(swatches + 2)
palette:setColor(swatches, Color({ r = 255, g = 0, b = 0, a = 255 }))
palette:setColor(swatches + 1, Color({ r = 0, g = 255, b = 0, a = 255 }))
sprite:setPalette(palette)

for frame = 2, #DIPS do
  sprite:newEmptyFrame(frame)
end
for frame = 1, #DIPS do
  sprite.frames[frame].duration = 0.1
end

-- Bottom to top. `draw(dip, frame)` answers an image, or nil for no cel.
local LAYERS = {
  { "art_below", below },
  { "@point:hold", point },
  { "@region:glow", function(dip, frame) return frame == MOMENT and region(dip) or nil end },
  { "art_above", above },
  { "@cue:hit", function(_, frame) return frame == MOMENT and cue() or nil end },
}

for index, row in ipairs(LAYERS) do
  local layer = index == 1 and sprite.layers[1] or sprite:newLayer()
  layer.name = row[1]
  for frame, dip in ipairs(DIPS) do
    local image = row[2](dip, frame)
    if image then
      sprite:newCel(layer, frame, image, Point(0, 0))
    end
  end
end

for _, row in ipairs({ { "idle", 1, 1 }, { "act", 2, #DIPS } }) do
  local tag = sprite:newTag(row[2], row[3])
  tag.name = row[1]
  tag.aniDir = AniDir.FORWARD
end

sprite:saveAs(app.fs.joinPath(here, "rig_template.aseprite"))
for _, layer in ipairs(sprite.layers) do
  local frames = {}
  for frame = 1, #DIPS do
    frames[frame] = layer:cel(frame) and "x" or "-"
  end
  print(layer.name, table.concat(frames, " "))
end
print("palette", #sprite.palettes[1])
