-- Report every cause at its worst. Close the room's firelocks on any
-- hazardous reading and release them when even the worst is only a warning.
-- The host repeats standing warnings and sends their clears.
--
-- `event.kind` is `boot`, `reading` (something changed) or `repeat`, and
-- `event.manual` is whether somebody pulled the alarm by hand.
-- `readings` is a list of { mac, class, level, cause, kPa, K }, worst first.
-- `level` is `hazard`, `warning` or `none`; a fixture that reads well has no
-- `cause`. A cause is `pressure`, `oxygen`, `toxic` or `temperature`.
-- `limits` is a list of { metric, cause, hazard_min, warning_min, warning_max,
-- hazard_max }, in kPa, or K for temperature.
--
-- Return a table of causes and levels, such as { toxic = "hazard" }. Leave a
-- cause out to keep quiet about it. Set firelocks to "close" or "open",
-- or leave it out to give no order. A close from any alarm wins.

local say = { firelocks = "open" }
for _, reading in readings do
    if reading.level == "hazard" then
        say.firelocks = "close"
    end
    local cause = reading.cause
    if cause and not say[cause] then
        say[cause] = reading.level
    end
end
return say
