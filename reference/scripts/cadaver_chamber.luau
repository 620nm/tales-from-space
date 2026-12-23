-- Stock program of a cadaver chamber: its lamp, and the alert for somebody
-- shut in alive.
--
-- It runs while the chamber is shut, powered and holding something, when
-- something below changes. It keeps nothing between runs.
--   event     kind: "start" the first time this program runs here, then "change"
--   contents  items: true with anything in it that is not a body
--             living: true with somebody alive in it
--             dead: how many bodies in it are dead
--
-- It must return both of these, and nothing else, or the chamber uses its own
-- rules:
--   lamp   "none", "items" or "bodies"
--   alert  true to sound the alert, once a minute at most
--
-- The lamp stays dark while somebody inside is alive, whatever this says.

local lamp = "none"
if contents.dead > 0 then
    lamp = "bodies"
elseif contents.items then
    lamp = "items"
end

return { lamp = lamp, alert = contents.living }
