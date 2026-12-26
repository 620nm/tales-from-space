local physical_profiles = require("@lib/physical_profiles")
local preserved_organ = require("@lib/medical/preserved_organ")
-- The heart (docs/BIOLOGY.md §1.2). An organ is an ITEM with an `organ`
-- block: it fits a socket, carries its own pool, and adds its tags to
-- that socket while it is seated. Take it out and the hole it leaves is
-- what every capacity reading its tag sees.
--
-- Pools and decay are STANDARD_ORGAN_THRESHOLD 100 / HEALING 50e-5 /
-- DECAY 111e-5 per second (code/__DEFINES/DNA.dm:137-140)
-- with the thresholds low 10 / high 45
-- (code/modules/surgery/organs/_organ.dm:32-33), unless this file says
-- otherwise below.
--
-- STANDARD_ORGAN_DECAY 111e-5 x 2.5
-- (code/modules/surgery/organs/internal/heart/_heart.dm:11): a heart
-- out of a chest is on a clock.
--
-- `vital = true` with `arrest_grace_s = 60` gives a living patient missing
-- their heart a cardiac arrest window while `blood.when_zero` accrues oxygen
-- and brute loss (`human/life.dm:292-295`, `_heart.dm:113-160`).
--
-- Death is latched separately by the plan's `deceased` property plus the
-- `arrested` condition (`band = { lo = 0, hi = 0 }`), keeping `organ.failing`
-- strictly for a genuinely ruined heart so the defibrillator can refuse one
-- (`DEFIB_FAIL_FAILING_HEART`, `carbon.dm:812-822`).
return {
    id = "organ_heart",
    category = "anatomy/organs",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.organ_heart.name",
    name = "heart",
    sprite = "organ_heart",
    organ = {
        conditions = {
            { id = preserved_organ.condition, heals = false },
            { id = preserved_organ.operated_on },
            { id = "arrested", heals = false, band = { lo = 0, hi = 0 } },
        },
        slot = "heart",
        max_health = 100,
        low = 10,
        high = 45,
        heal_per_s = 0.0005,
        decay_per_s = 0.0027750,
        tags = { "heart" },
        vital = true,
        arrest_grace_s = 60,
    },
}
