-- What this light burns. It runs when one of its inputs changes, never while
-- the light is dark, and must answer from the inputs alone: lights running the
-- same program over the same inputs share one run. The inputs:
--
--   feed.source          "grid", or "store" on its own cell
--   feed.level           charge in its own cell, a whole number 0 to 10
--   feed.low             the power box feeding it is on stored power
--   warnings             { level, cause } rows from its room's air alarms, the
--                        worst first; level "hazard" or "warning"; cause
--                        "toxic", "temperature", "pressure" or "oxygen"
--   settings.color       its tube's color, or the one set from a laptop
--   settings.brightness  0 to 1: as set, or on its own cell what that can drive
--   beat                 a count of the times asked for by again_s, else nil
--
-- Return { color = "#RRGGBB", brightness = 0 to 1 }, and any of
--   pulse_s = 0, or a third of a second or longer, to pulse
--   pulse_min = 0 to 1, how much is left at the bottom of a pulse
--   again_s = 0.5 to 60, to run again that often. Lights with the same number
--             count the same beats: COLORS[(beat or 0) % #COLORS + 1]. Not
--             together with pulse_s.
-- A light changes three times a second at most and shows the last look asked for.
-- The light pays for its brightness. A wrong answer or a fault gives the light
-- its stock look until a run comes right.

-- Air that harms is red and pulses. Air that cannot be breathed is blue.
local HARMFUL = { color = "#FF2828", brightness = 1, pulse_s = 1.8, pulse_min = 0.25 }
local AIRLESS = { color = "#3060FF", brightness = 0.9 }
local HAZARDS = {
    toxic = HARMFUL,
    temperature = HARMFUL,
    pressure = AIRLESS,
    oxygen = AIRLESS,
}
local EMERGENCY_COLOR = "#C87A28"
local LOW_SHARE = 0.45

local worst = warnings[1]
if worst and worst.level == "hazard" then
    return HAZARDS[worst.cause]
end
if feed.source == "store" then
    return { color = EMERGENCY_COLOR, brightness = settings.brightness }
end
return {
    color = settings.color,
    brightness = settings.brightness * (if feed.low then LOW_SHARE else 1),
}
