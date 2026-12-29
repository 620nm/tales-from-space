-- The access requirements a map may key a placement with, empty for none:
-- the realms of `content/access/` and the forms the engine's
-- docs/access/realms.md spells.
local requirement_words = {}

requirement_words.WORDS = table.freeze({
    "",
    "station.engineering",
    "station.medical",
    "station.security",
    "station.command",
    "station.supply",
    "station.science",
    "station.research_director",
    "station.captain",
    "any:station.captain",
    "tfs_staff.kill",
    "tfs_staff.gib",
    "tfs_staff.weather",
}) :: { string }

return requirement_words
