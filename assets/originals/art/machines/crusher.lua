-- Deterministic author script for crusher.aseprite (Aseprite batch Lua).
-- Usage: aseprite -b --script crusher.lua   (writes crusher.aseprite beside it)
-- A hydraulic press, 32x64. Its housing never changes; the platen carries
-- the load at `@point:bed` and the ram slides out of the top housing.
-- Colors are tales-from-space.gpl swatches, except the red point pixel.
-- Marks: the engine's docs/assets/rig-marks.md.

local W, H = 32, 64
local HOUSING_LIP = 14 -- lowest row of the top housing; the ram exits below it
local WELL_FLOOR = 56  -- lowest row of the well the platen sinks into

local function hex(rgb)
  return app.pixelColor.rgba(rgb >> 16, (rgb >> 8) & 255, rgb & 255, 255)
end

local M = {
  hex(0x151824), hex(0x212330), hex(0x373a4b), hex(0x474a5b),
  hex(0x606375), hex(0x9497ab), hex(0xc5c7d4), hex(0xd5d7e0),
}
local STRIPE_DARK, STRIPE_LIGHT = hex(0x262626), hex(0xd2d53d)
local PAPER, NEEDLE = hex(0xf1ead4), hex(0xad2931)
local COPPER = { hex(0x6e371e), hex(0xa45729), hex(0xf0b06e) }
local HOT, WARM, EMBER = hex(0xfff3a6), hex(0xffd60e), hex(0xf08a45)
local MARK = hex(0xff0000)

-- `ram` is the ram's lowest row, `sink` how far the platen is pushed down.
-- The first pose is the `idle` tag, the rest are `strike`.
local POSES = {
  { ram = 22, sink = 0 },
  { ram = 20, sink = 0 },
  { ram = 31, sink = 0 },
  { ram = 50, sink = 0, sparks = true, cue = true },
  { ram = 54, sink = 4, sparks = true },
  { ram = 52, sink = 2, sparks = true },
  { ram = 43, sink = 0 },
  { ram = 31, sink = 0 },
  { ram = 22, sink = 0 },
}

local function canvas()
  local image = Image(W, H, ColorMode.RGB)
  image:clear(app.pixelColor.rgba(0, 0, 0, 0))
  return image
end

local function rect(image, x0, y0, x1, y1, color)
  for y = math.max(y0, 0), math.min(y1, H - 1) do
    for x = x0, x1 do
      image:putPixel(x, y, color)
    end
  end
end

local function both(image, x0, y0, x1, y1, color)
  rect(image, x0, y0, x1, y1, color)
  rect(image, W - 1 - x1, y0, W - 1 - x0, y1, color)
end

-- A polished upright cylinder, outlined, centered on the canvas.
local function rod(image, half, y0, y1)
  both(image, 16 - half, y0, 16 - half, y1, M[1])
  both(image, 17 - half, y0, 17 - half, y1, M[5])
  both(image, 18 - half, y0, 14, y1, M[6])
  both(image, 15, y0, 15, y1, M[8])
end

local function draw_frame()
  local image = canvas()
  -- Back panel and guide rails.
  rect(image, 2, 15, 29, 49, M[1])
  rect(image, 7, 15, 24, 49, M[2])
  both(image, 9, 20, 9, 49, M[3])
  both(image, 3, 15, 3, 49, M[5])
  both(image, 4, 15, 4, 49, M[7])
  both(image, 5, 15, 5, 49, M[5])
  -- Top housing: lit cap, then the front face.
  rect(image, 1, 0, 30, HOUSING_LIP, M[1])
  rect(image, 0, 1, 31, HOUSING_LIP - 1, M[1])
  rect(image, 1, 1, 30, 5, M[7])
  rect(image, 2, 1, 29, 1, M[8])
  rect(image, 10, 2, 21, 5, M[5])
  rect(image, 11, 1, 20, 3, M[6])
  rect(image, 12, 1, 19, 1, M[8])
  rect(image, 1, 6, 30, 6, M[6])
  rect(image, 1, 7, 30, 12, M[5])
  rect(image, 1, 12, 30, 12, M[4])
  rect(image, 1, 13, 30, 13, M[3])
  -- Vent slots, the copper feed line and the pressure gauge.
  for _, y in ipairs({ 8, 10 }) do
    rect(image, 4, y, 9, y, M[2])
  end
  rect(image, 14, 7, 17, 12, COPPER[2])
  rect(image, 15, 7, 15, 10, COPPER[3])
  rect(image, 14, 11, 17, 11, COPPER[1])
  rect(image, 22, 7, 27, 12, M[2])
  rect(image, 23, 8, 26, 11, PAPER)
  rect(image, 23, 11, 26, 11, M[6])
  rect(image, 24, 10, 24, 10, NEEDLE)
  rect(image, 25, 9, 25, 9, NEEDLE)
  -- Base: the dark well, then the front face and feet.
  rect(image, 0, 50, 31, 62, M[1])
  rect(image, 1, 50, 30, WELL_FLOOR, M[2])
  both(image, 1, 50, 2, WELL_FLOOR, M[4])
  rect(image, 1, 57, 30, 57, M[7])
  rect(image, 1, 58, 30, 60, M[5])
  rect(image, 1, 61, 30, 61, M[4])
  both(image, 3, 59, 4, 59, M[3])
  rect(image, 11, 59, 20, 59, M[3])
  both(image, 2, 63, 7, 63, M[1])
  return image
end

local function draw_platen(sink)
  local image = canvas()
  rod(image, 5, 53 + sink, WELL_FLOOR)
  rect(image, 2, 35 + sink, 29, 35 + sink, M[1])
  rect(image, 1, 36 + sink, 30, 52 + sink, M[1])
  rect(image, 2, 36 + sink, 29, 47 + sink, M[6])
  rect(image, 2, 36 + sink, 29, 36 + sink, M[7])
  -- An inset wear plate, centered on the bed.
  rect(image, 6, 38 + sink, 25, 46 + sink, M[5])
  rect(image, 7, 39 + sink, 24, 45 + sink, M[6])
  rect(image, 2, 48 + sink, 29, 48 + sink, M[8])
  rect(image, 2, 49 + sink, 29, 50 + sink, M[5])
  rect(image, 2, 51 + sink, 29, 51 + sink, M[4])
  return image
end

local function draw_ram(bottom)
  local image = canvas()
  local top = bottom - 23
  -- Head: lit top plane, front face, hazard band, shoe.
  rect(image, 2, top, 29, top, M[1])
  rect(image, 1, top + 1, 30, bottom - 1, M[1])
  rect(image, 2, bottom, 29, bottom, M[1])
  rect(image, 2, top + 1, 29, top + 6, M[7])
  rect(image, 2, top + 1, 29, top + 1, M[8])
  rect(image, 2, top + 7, 29, top + 7, M[6])
  rect(image, 2, top + 8, 29, top + 14, M[5])
  both(image, 5, top + 9, 13, top + 13, M[3])
  both(image, 6, top + 10, 12, top + 13, M[4])
  rect(image, 2, top + 15, 29, top + 15, M[2])
  for y = top + 16, top + 19 do
    for x = 2, 29 do
      local light = (x + y - top) % 8 < 4
      image:putPixel(x, math.max(y, 0), light and STRIPE_LIGHT or STRIPE_DARK)
    end
  end
  rect(image, 2, top + 20, 29, top + 20, M[7])
  rect(image, 2, top + 21, 29, top + 21, M[5])
  rect(image, 2, top + 22, 29, top + 22, M[4])
  -- Rod, flanged onto the head.
  rect(image, 9, top + 2, 22, top + 5, M[4])
  rect(image, 9, top + 2, 22, top + 3, M[6])
  rod(image, 5, 0, top + 3)
  -- The part still inside the housing is not drawn.
  for y = 0, HOUSING_LIP do
    for x = 0, W - 1 do
      image:putPixel(x, y, app.pixelColor.rgba(0, 0, 0, 0))
    end
  end
  return image
end

-- Two rows along the shoe's lower edge, hottest in the middle.
local function draw_sparks(bottom)
  local image = canvas()
  rect(image, 1, bottom, 30, bottom + 1, EMBER)
  rect(image, 4, bottom, 27, bottom + 1, WARM)
  rect(image, 9, bottom, 22, bottom + 1, HOT)
  return image
end

local function draw_bed(sink)
  local image = canvas()
  image:putPixel(16, 42 + sink, MARK)
  return image
end

local function draw_cue()
  local image = canvas()
  rect(image, 0, 0, 3, 3, HOT)
  return image
end

local here = app.fs.filePath(debug.getinfo(1, "S").source:sub(2))
local sprite = Sprite(W, H, ColorMode.RGB)
sprite:setPalette(Palette({
  fromFile = app.fs.joinPath(here, "../../../../docs/art-reference/palettes/tales-from-space.gpl"),
}))
for frame = 2, #POSES do
  sprite:newEmptyFrame(frame)
end
for frame = 1, #POSES do
  sprite.frames[frame].duration = 0.1
end

-- Paints one layer; `draw(pose)` answers an image, or nil for no cel.
-- Neighboring frames with one picture share one linked cel.
local first = true
local function layer(name, draw)
  local target = first and sprite.layers[1] or sprite:newLayer()
  first = false
  target.name = name
  local previous, start = nil, 1
  local function link(last)
    if previous and last > start then
      app.activeLayer = target
      app.range:clear()
      app.range.layers = { target }
      local frames = {}
      for frame = start, last do
        frames[#frames + 1] = frame
      end
      app.range.frames = frames
      app.command.LinkCels()
    end
  end
  for frame, pose in ipairs(POSES) do
    local image = draw(pose)
    if not (image and previous and image:isEqual(previous)) then
      link(frame - 1)
      previous, start = image, frame
    end
    if image then
      sprite:newCel(target, frame, image, Point(0, 0))
    end
  end
  link(#POSES)
end

layer("frame", draw_frame)
layer("lower_piston", function(pose) return draw_platen(pose.sink) end)
layer("@point:bed", function(pose) return draw_bed(pose.sink) end)
layer("@region:sparks", function(pose) return pose.sparks and draw_sparks(pose.ram) or nil end)
layer("upper_piston", function(pose) return draw_ram(pose.ram) end)
layer("@cue:strike", function(pose) return pose.cue and draw_cue() or nil end)

for _, row in ipairs({ { "idle", 1, 1 }, { "strike", 2, #POSES } }) do
  local tag = sprite:newTag(row[2], row[3])
  tag.name = row[1]
  tag.aniDir = AniDir.FORWARD
end

sprite:saveAs(app.fs.joinPath(here, "crusher.aseprite"))
for _, target in ipairs(sprite.layers) do
  local ids = {}
  for frame = 1, #POSES do
    local cel = target:cel(frame)
    ids[frame] = cel and tostring(cel.image.id) or "-"
  end
  print(target.name, table.concat(ids, " "))
end
