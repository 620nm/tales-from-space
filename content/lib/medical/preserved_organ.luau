-- Organ conditions shared by organic organs: `preserved` freezes heal/decay
-- in cold storage, and `operated_on` marks a one-shot surgical repair.
local preserved_organ = {}

preserved_organ.condition = "preserved"
preserved_organ.operated_on = "operated_on"
local preserved = { id = preserved_organ.condition, heals = false }
table.freeze(preserved)
local operated = { id = preserved_organ.operated_on }
table.freeze(operated)
local conditions = { preserved, operated }
table.freeze(conditions)
preserved_organ.conditions = conditions

return preserved_organ
