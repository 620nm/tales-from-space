-- Heavy lead-lined radiation shelter locker stocked with protective gear and a
-- portable lead containment box. Reuses the locker closet behavior (`script =
-- "locker"`, `content/fixtures/closets.luau`) for opening, closing, welding,
-- occupant gathering, and breakout.
--
-- Physical shielding: two 2.5 cm solid lead cabinet walls (567 kg/m2 across the
-- full tile, 283.5 kg/m2 per wall) inside an 8 mm steel housing (63 kg/m2 full
-- tile, 31.5 kg/m2 per wall). Crossing the closed locker cuts 1 MeV gamma to
-- ~1.2%; an occupant or radioactive sample shut inside traverses one wall
-- (0.5 tile -> ~11.1% gamma, 0% alpha/beta), versus ~70.5% with the door wide
-- open (`state_shielding.open`).
--
-- Stock carries `rad_suit`, `rad_hood`, and `lead_box`; handheld detection
-- instruments (`geiger_counter`, `dose_badge`) arrive in P136.17 and can be
-- added alongside or placed in maps (P136.27).
local closet_data = require("@lib/closets/data")
local closet_rows = require("@lib/closets/rows")

return {
    id = "rad_locker",
    entity_class = "installed",
    script = "locker",
    visual_layer = "low_object",
    name_label = "lunatic/tfs:entity.rad_locker.name",
    name = "radiation locker",
    sprite = "locker",
    color = "#D9C76A",
    occupancy = { "structure" },
    state_occupancy = { open = {} },
    motion_response = {
        mass = 180.0,
        restitution = 0.1,
        friction = 0.8,
        half_extent = 0.45,
        public_contacts = true,
    },
    states = { "closed", "open" },
    -- Closed: two 2.5 cm Pb walls (567 kg/m2) + 8 mm steel frame (63 kg/m2).
    shielding = {
        { material = "lead", kg_per_m2 = 567 },
        { material = "steel", kg_per_m2 = 63 },
    },
    -- Open door exposes the front face, leaving residual side/rear wall mass.
    state_shielding = {
        open = {
            { material = "lead", kg_per_m2 = 85 },
            { material = "steel", kg_per_m2 = 16 },
        },
    },
    state_sprites = { open = "locker_open" },
    actions = closet_rows.actions(),
    loose = true,
    -- Heavy lead-lined cabinet drags slower than a plain sheet-steel locker.
    drag_slowdown = 0.30,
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
        occupant_speech = true,
        occupant_hearing = true,
        occupant_sight = true,
        closed = "closed",
        open = "open",
        open_sound = "locker_open",
        close_sound = "locker_close",
        stock = {
            { item = "rad_suit" },
            { item = "rad_hood" },
            { item = "lead_box" },
        },
    },
    latches = { { id = "welded", holds = true } },
    examine = {
        flavor = "A heavy yellow lead-lined emergency cabinet stocked with radiation "
            .. "protection gear. Shutting the door turns it into a makeshift shelter.",
    },
}
