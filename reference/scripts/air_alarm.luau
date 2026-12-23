-- What an air alarm tells its network. Stock: every cause it finds, each at
-- its worst. The host does the sending: it repeats a standing warning, says
-- once when one ends, and keeps the lamp and the voice on this box to itself.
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
-- cause out to keep quiet about it.

local say = {}
for _, reading in readings do
    local cause = reading.cause
    if cause and not say[cause] then
        say[cause] = reading.level
    end
end
return say
