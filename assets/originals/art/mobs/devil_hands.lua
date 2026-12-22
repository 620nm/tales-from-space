-- Paints each devil hand as a rig point: `@point:hand_l` and `@point:hand_r`,
-- one red pixel in the fist on every base and attack frame, none on death.
-- North paints the pair under all art, the other facings the pair over it,
-- so a held item draws behind the body only when its back is turned.
-- Replaces the marks already there, in place:
--   aseprite -b --script <absolute path of this file>
-- Contract: the engine's `docs/assets/rig-marks.md`.

-- Canvas pixels {x, y} per facing: the base frame, then attack frames 1 to 5.
local grips = {
  devil = {
    s = {
      l = { {24, 33}, {28, 9}, {11, 29}, {7, 33}, {19, 32}, {24, 33} },
      r = { {6, 33}, {3, 16}, {2, 31}, {2, 31}, {4, 33}, {6, 33} },
    },
    n = {
      l = { {6, 33}, {2, 9}, {19, 29}, {23, 33}, {11, 32}, {6, 33} },
      r = { {24, 33}, {27, 16}, {28, 31}, {28, 31}, {26, 33}, {24, 33} },
    },
    e = {
      l = { {24, 32}, {25, 17}, {10, 31}, {10, 31}, {19, 31}, {24, 32} },
      r = { {17, 33}, {3, 10}, {26, 27}, {24, 36}, {18, 36}, {17, 33} },
    },
    w = {
      l = { {13, 33}, {27, 10}, {4, 27}, {6, 36}, {12, 36}, {13, 33} },
      r = { {6, 32}, {5, 17}, {20, 31}, {20, 31}, {11, 31}, {6, 32} },
    },
  },
  arch_devil = {
    s = {
      l = { {40, 45}, {42, 12}, {18, 38}, {14, 44}, {30, 44}, {40, 45} },
      r = { {6, 45}, {4, 21}, {4, 41}, {4, 43}, {5, 46}, {6, 45} },
    },
    n = {
      l = { {6, 45}, {4, 12}, {28, 38}, {32, 44}, {16, 44}, {6, 45} },
      r = { {40, 45}, {42, 21}, {42, 41}, {42, 43}, {41, 46}, {40, 45} },
    },
    e = {
      l = { {36, 42}, {37, 25}, {14, 41}, {14, 45}, {35, 43}, {36, 42} },
      r = { {27, 45}, {4, 13}, {40, 36}, {35, 50}, {28, 50}, {27, 45} },
    },
    w = {
      l = { {19, 45}, {42, 13}, {6, 36}, {11, 50}, {18, 50}, {19, 45} },
      r = { {10, 42}, {9, 25}, {32, 41}, {32, 45}, {11, 43}, {10, 42} },
    },
  },
}

local here = app.fs.filePath(debug.getinfo(1, "S").source:gsub("^@", ""))
local red = Image(1, 1, ColorMode.RGB)
red:drawPixel(0, 0, app.pixelColor.rgba(255, 0, 0, 255))

local function first_frame(sprite, name)
  for _, tag in ipairs(sprite.tags) do
    if tag.name == name then return tag.fromFrame.frameNumber end
  end
  error(sprite.filename .. " has no tag " .. name)
end

local function add_layer(sprite, name, bottom)
  local layer = sprite:newLayer()
  layer.name = name
  if bottom then layer.stackIndex = 1 end
  return layer
end

for name, facings in pairs(grips) do
  local sprite = assert(app.open(app.fs.joinPath(here, name .. ".aseprite")))
  for i = #sprite.layers, 1, -1 do
    local layer = sprite.layers[i]
    if layer.name:find("^@") then sprite:deleteLayer(layer) end
  end
  for _, hand in ipairs({ "l", "r" }) do
    local mark = "@point:hand_" .. hand
    local under, over = add_layer(sprite, mark, true), add_layer(sprite, mark, false)
    for facing, hands in pairs(facings) do
      local layer = facing == "n" and under or over
      local base = first_frame(sprite, "base-" .. facing)
      local attack = first_frame(sprite, "attack-" .. facing)
      for pose, at in ipairs(hands[hand]) do
        local frame = pose == 1 and base or attack + pose - 2
        sprite:newCel(layer, frame, red, Point(at[1], at[2]))
      end
    end
  end
  sprite:saveAs(sprite.filename)
  sprite:close()
end
