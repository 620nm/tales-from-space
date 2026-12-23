-- Stock program of an area power box: what the room keeps as the cell runs
-- down, and when the power alarm is up.
--
-- It runs when something below changes, and keeps nothing between runs.
--   event  kind: "start" the first time this program runs here, then "change"
--   power  percent: what is left in the cell, a whole number from 0 to 100
--          charging, tripped, low (the room is on stored power): true or false
--          alarm: whether the alarm is up now
--          gates: which of equipment, lighting and environment are on now
--
-- It must return all of this, and nothing else, or the box uses its own rules:
--   gates  equipment, lighting and environment, each true (on) or false (off)
--   alarm  true while the power alarm should be up
--   say    true to let a box with a network card report to its network
--
-- An empty cell switches everything off, and an empty cell or a tripped breaker
-- raises the alarm, whatever this says.

-- Each keeps running while the cell is at or above this percent.
local EQUIPMENT_FROM = 30
local LIGHTING_FROM = 15
local ENVIRONMENT_FROM = 0 -- doors, vents and scrubbers go last

-- Once up, the alarm stays up until the cell is above this percent.
local ALARM_CLEARS_ABOVE = 75

local percent = power.percent

return {
    gates = {
        equipment = percent >= EQUIPMENT_FROM,
        lighting = percent >= LIGHTING_FROM,
        environment = percent >= ENVIRONMENT_FROM,
    },
    alarm = power.tripped
        or percent < EQUIPMENT_FROM
        or (power.alarm and percent <= ALARM_CLEARS_ABOVE),
    say = true,
}
