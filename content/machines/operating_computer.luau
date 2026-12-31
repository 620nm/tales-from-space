-- The operating computer: what the bodies laid out around it are doing.
--
-- tg: `/obj/machinery/computer/operating`
-- (code/game/machinery/computer/operating_computer.dm:4-9). Its picture
-- is the generic console frame with the crew screen and the medical
-- keyboard over it -- `icon_state = "computer"`, `icon_screen = "crew"`,
-- `icon_keyboard = "med_key"` -- which the atlas composites into one
-- cell (assets/sprites/46-surgery-tools.ron).
--
-- tg's console finds ONE operating table over `alldirs` at range 1 and
-- watches that table's patient (:96-101). `fixtures/operating_computer.luau`
-- opens a script document over the engine's generic nearby-entities live
-- feed (`live.nearby`) covering the four orthogonal tiles beside the
-- machine, so a triage line on the deck reads as well as a theater does.
--
-- Corded because tg's is powered and a console with no mains is a dark
-- screen (tg closes the window outright on `!is_operational`, :112-114).
return {
    id = "operating_computer",
    category = "computers",
    entity_class = "installed",
    visual_layer = "fixture",
    energy_network = "power",
    script = "operating_computer",
    name_label = "lunatic/tfs:entity.operating_computer.name",
    name = "operating computer",
    sprite = "operating_computer",
    facings = { "south", "north", "east", "west" },
    facing_sprites = {
        south = "operating_computer",
        north = "operating_computer_n",
        east = "operating_computer_e",
        west = "operating_computer_w",
    },
    occupancy = { "machine" },
    corded = true,
    actions = {
        {
            id = "view_interface",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.view_interface",
        },
    },
}
