-- Organ conditions shared by organic organs: `preserved` freezes heal/decay
-- in cold storage, and `operated_on` marks a one-shot surgical repair.
local preserved_organ = {}

preserved_organ.condition = "preserved"
preserved_organ.operated_on = "operated_on"
preserved_organ.conditions = table.freeze({
    { id = preserved_organ.condition, heals = false },
    { id = preserved_organ.operated_on },
})

return preserved_organ
