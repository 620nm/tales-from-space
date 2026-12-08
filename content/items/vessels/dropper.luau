local physical_profiles = require("@lib/physical_profiles")
local vessel = require("@lib/vessel")

-- The dropper: five units of anything, moved a unit at a time. The
-- precision end of the bench, where the beaker is the bulk end.
--
-- The shell is tg's `volume = 5`, and the shell is the whole of what it
-- holds; the picture is tg's `dropper0` (dropper.dm:5,10).
--
-- ONE UNIT A SQUEEZE, which is the bottom of tg's own
-- `possible_transfer_amounts = list(1, 2, 3, 4, 5)` (dropper.dm:9)
-- rather than its default of 5. A dropper that emptied itself in one
-- click would be a slower beaker; the reason the thing exists is that
-- it can move less than a beaker can. tg spells the choice as a dial
-- and this bench has no dial on a vessel yet, so the file takes the
-- useful end of tg's list and the dial is deferred.
--
-- The gestures are the vessel's rather than this file's
-- (`lib/vessel.luau`); only the doses and the sentences are a
-- dropper's. Liquid only: a pipette does not pick up a crystal.
local content = {
    id = "dropper",
    category = "chemistry/vessels",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.dropper.name",
    name = "dropper",
    sprite = "dropper",
    examine = {
        flavor = "A glass pipette under a rubber bulb. For the doses a "
            .. "beaker is too generous to measure.",
    },
    -- tg's dropper: `volume = 5` (reagent_containers/dropper.dm:10).
    volume_ml = 5,
    -- What a machine's dock takes (lib/dock.luau).
    hint_tags = { "vessel" },
    -- tg's dropper has no `fill_icon_thresholds` at all: it overrides
    -- `update_overlays` to add the one `dropper` state whenever there
    -- is anything in it (dropper.dm:87-93). Five units is too small a
    -- bulb to draw a level in, so the ladder here is one rung.
    fill_sprites = {
        { 1, "dropper_fill" },
    },
    acts_on_items = true,
}

local vessel_spec: vessel.Spec = {
    id = content.id,
    noun = "dropper",
    phases = { "liquid" },
    pour = { units = 1, message = "lunatic/tfs:items.dropper.you_squeeze_a_drop_out" },
    sip = { units = 1, message = "lunatic/tfs:items.dropper.you_squeeze_the_dropper_onto" },
    spill = { message = "lunatic/tfs:items.dropper.you_squeeze_the_dropper_out" },
}
content.actions = vessel.actions(vessel_spec)

if sim ~= nil then
    vessel.attach(vessel_spec)
end

return content
