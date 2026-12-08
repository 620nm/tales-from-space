-- Good Clean Fun: "Vends things that the Captain and Head of Personnel
-- are probably not going to appreciate you fiddling with instead of
-- your job..." — tg's `/obj/machinery/vending/games`
-- (code/modules/vending/games.dm:1-8).
--
-- Shares `script = "vendor"` (`content/fixtures/vendor.luau`); its shelf
-- catalog lives in `content/lib/vending_shelves.luau`.
return {
    id = "games_vendor",
    category = "vending",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.games_vendor.name",
    name = "Good Clean Fun",
    sprite = "games_vendor",
    sounds = { dispense = "vend" },
    occupancy = { "machine" },
    script = "vendor",
    actions = {
        {
            id = "browse",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.browse_shelf",
        },
    },
    corded = true,
}
