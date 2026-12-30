-- Heavy roll-down lead-lined radiation shutter; shares `shutters` behavior.
local def = require("@lib/access/barrier_profile").create("shutters")

local function lead_shutter_dirs(state: string): { north: string, south: string, east: string, west: string }
    local stem = "lead_shutter_" .. state
    return { north = stem .. "_n", south = stem .. "_s", east = stem .. "_e", west = stem .. "_w" }
end

def.id = "lead_shutter"
def.name = "lead shutter"
def.name_label = "lunatic/tfs:entity.lead_shutter.name"
def.category = "doors"
def.sprite = "lead_shutter_closed_s"
def.paints = {
    {
        id = "standard",
        closed = lead_shutter_dirs("closed"),
        open = lead_shutter_dirs("open"),
        opening = lead_shutter_dirs("opening"),
        closing = lead_shutter_dirs("closing"),
    },
}
def.examine = {
    flavor = "A heavy roll-down shutter lined with 5 cm of solid lead "
        .. "(567 kg/m2 Pb, 30 kg/m2 steel). When shut, it cuts hard gamma "
        .. "radiation to under two percent.",
}
-- 5.0 cm solid lead core (11340 kg/m3, CRC Handbook) + ~4 mm steel armor jacket (7870 kg/m3).
def.shielding = {
    { material = "lead", kg_per_m2 = 567 },
    { material = "steel", kg_per_m2 = 30 },
}
def.structural_response = {
    capacity = 95,
    impact = 1,
    absorb = 40,
    thresholds = {
        {
            id = "breached",
            remaining = 0,
            becomes = {
                despawn = true,
                drops = {
                    { prototype = "lead_sheet", quantity = 2 },
                    { prototype = "metal", quantity = 1 },
                },
            },
        },
    },
}

return def
