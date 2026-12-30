-- A cadaver chamber (tg's morgue, code/game/objects/structures/morgue.dm):
-- the thing medbay keeps the dead in until somebody fetches them. Here it is a
-- closet in the shape of a slab cabinet with a four-directional variable
-- footprint: shut, it occupies its own tile; open, its steel drawer (`morguet`)
-- extends onto the tile it faces while the cabinet stays solid. Opening slides
-- what it held out onto that tray tile (`open()`, :134-147;
-- `lib/closets/tray.luau`), and closing takes back what lies there (`close()`,
-- :149-169). A pass a second reads what it holds, cools bodies toward -60 C
-- and preserves seated corpse organs (`lib/closets/chamber_watch.luau`).
--
-- A map boots with three of the dead in its plain shut chambers
-- (`lib/cadaver_stock.luau`); the `cadaver_chamber.cadaver` variant spawns
-- already holding one human cadaver for medical testing.
--
-- It runs on station power, which tg's does not: `morgue.dm` declares a plain
-- `/obj/structure` with no `use_power`, so a tg morgue cools and beeps whatever
-- Engineering is doing. A chamber here is on a cord like the vending machines,
-- so one somebody has cut the power to stops cooling, stops preserving, stops
-- beeping and goes dark: a thing nobody can switch off is a thing nobody can
-- sabotage.
--
-- Its lamp and its alert are a program's (reference/scripts/cadaver_chamber.luau),
-- a file on its own store that a laptop reaches while it is shut and powered.
--
-- NOT PORTED:
-- - The tray as a separate dense entity (`/obj/structure/tray/m_tray`, :536-628):
--   the extended drawer is a walkable footprint cell (`occupancy = {}`) so
--   contents and bodies can slide straight out onto it; clicking either the
--   cabinet or the drawer closes the chamber. A body goes in by the closet
--   stuff drag, not a two-second lay onto the tray (:589-600).
-- - The sealed air (:278-298): a closed holder supplies room air, so a living
--   occupant does not suffocate.
-- - Preservation of loose and nested organs: an organ condition holds seated
--   organs only, so a chamber preserves the corpses in it and nothing else.
-- - The `morgue4` lamp (:404-406) for an occupant who has not stopped: a lit state
--   would take their push, air and speech (`chamber_watch`), so the alarm says so.
-- - A lit chamber's occupants in staff's projected contents, and the view of a
--   dead occupant who remains seated: the engine serves both through the exact
--   `closed` state alone, so the lamps cost them.
-- - The lock and sixty-second breakout (:112-128, only the crematorium locks),
--   the alt-click that silences the beeper (:378-381), and the crematorium.
local closet_data = require("@lib/closets/data")
local closet_rows = require("@lib/closets/rows")

local lit_states = { closet_data.chamber_items_state, closet_data.chamber_bodies_state }

local function facing_pair(cabinet: string): { [string]: { string } }
    return {
        south = { cabinet .. "_s", "morguet_s" },
        north = { cabinet .. "_n", "morguet_n" },
        east = { cabinet .. "_e", "morguet_e" },
        west = { cabinet .. "_w", "morguet_w" },
    }
end

return {
    id = "cadaver_chamber",
    entity_class = "installed",
    script = "cadaver_chamber",
    -- Closets draw under items (low_object in content/compositions.luau).
    visual_layer = "low_object",
    energy_network = "power",
    name_label = "lunatic/tfs:entity.cadaver_chamber.name",
    name = "cadaver chamber",
    sprite = "morgue1_s",
    occupancy = { "structure" },
    -- Corded furniture: each placement must have a powered socket
    -- (`docs/POWER.md`, "Outlets and cords").
    corded = true,
    facings = { "south", "north", "east", "west" },
    footprint = {
        { at = { 0, 0 }, occupancy = { "structure" } },
        { at = { 0, 1 }, occupancy = {}, visual_layer = "low_object", sprite = "morguet_s" },
    },
    states = { "closed", lit_states[1], lit_states[2], "open" },
    -- Heavy insulated stainless-steel slab cabinet (~8 mm steel + polymer foam);
    -- closed/lit states keep full enclosure, open drawer drops front shielding.
    shielding = {
        { material = "steel", kg_per_m2 = 63 },
        { material = "plastic", kg_per_m2 = 8 },
    },
    state_shielding = {
        open = { { material = "steel", kg_per_m2 = 20 } },
    },
    scripted_states = { "closed", lit_states[1], lit_states[2] },
    state_cells = {
        closed = 1,
        [closet_data.chamber_items_state] = 1,
        [closet_data.chamber_bodies_state] = 1,
        open = 2,
    },
    palette_states = { "closed" },
    -- `morgue3` for things with no mob in them, `morgue2` for a dead one
    -- (:391-410). The sheet ships no dark state: a chamber with no feed wears
    -- its shut face, and no art is invented for it.
    state_sprites = {
        closed = facing_pair("morgue1"),
        open = facing_pair("morgue0"),
        [closet_data.chamber_items_state] = facing_pair("morgue3"),
        [closet_data.chamber_bodies_state] = facing_pair("morgue2"),
    },
    actions = closet_rows.door_actions(lit_states),
    seats = {
        contents = {
            layout = "list",
            cap = closet_data.item_capacity,
        },
    },
    container = {
        seat = "contents",
        body_capacity = closet_data.body_capacity,
        max_body_size = closet_data.max_body_size,
        closed = "closed",
        open = "open",
        open_sound = "morgue_clank",
        close_sound = "morgue_clank",
        stock = {},
    },
    ui = { modules = { "files", "editor" }, opens_on_click = false },
    files = {
        capacity = 65536,
        files = 16,
        seed = { { reference = "cadaver_chamber_program" } },
    },
    drive = { reads = { "disl" } },
    program_slots = { { id = "chamber", file = "cadaver_chamber.disl" } },
    examine = {
        flavor = "A refrigerated drawer with a slab that rolls out of it. "
            .. "Used to keep bodies in until someone fetches them.",
    },
    variants = {
        cadaver = {
            name_label = "lunatic/tfs:entity.cadaver_chamber.cadaver.name",
            name = "stocked cadaver chamber",
            examine = {
                flavor = "A refrigerated drawer with a slab that rolls out of "
                    .. "it. Used to keep bodies in until someone fetches them.",
            },
        },
    },
}
