-- Remote-only leaves. tg code/game/machinery/doors/poddoor.dm:1-25,241-257,
-- shutters.dm:1-32 and door.dm:587-603,625-647.
local barrier_profile = {}

type Grade = "blast_door" | "shutters"
type Directions = { north: string, south: string, east: string, west: string }

local function shutters(state: string): Directions
    local stem = "shutters_" .. state
    return { north = stem .. "_n", south = stem .. "_s", east = stem .. "_e", west = stem .. "_w" }
end

function barrier_profile.create(id: Grade): { [string]: unknown }
    local blast = id == "blast_door"
    local duration = if blast then 1.1 else 1.388
    local passable = if blast then 0.5 else 0.76
    local blocking = if blast then 0.2 else 0.152
    local sound = if blast then "blastdoor" else "shutter"
    return {
        id = id,
        name = if blast then "blast door" else "shutters",
        name_label = if blast then "lunatic/tfs:entity.blast_door.name" else "lunatic/tfs:entity.shutters.name",
        entity_class = "passage",
        visual_layer = "fixture",
        sprite = if blast then "door_loading" else "shutters_closed_s",
        fixture = "Door",
        fixture_glyph = false,
        facings = if blast then nil else { "south", "west", "north", "east" },
        default_props = if blast then nil else { dir = "south" },
        occupancy = { "door" },
        states = { "idle" },
        state_occupancy = { idle = { "door" } },
        structural_response = if blast
            then {
                capacity = 150,
                impact = 1,
                absorb = 65,
                thresholds = {
                    {
                        id = "breached",
                        remaining = 0,
                        becomes = {
                            despawn = true,
                            drops = { { prototype = "plasteel", quantity = 2 } },
                        },
                    },
                },
            }
            else {
                capacity = 55,
                impact = 1,
                absorb = 30,
                thresholds = {
                    {
                        id = "breached",
                        remaining = 0,
                        becomes = {
                            despawn = true,
                            drops = { { prototype = "metal", quantity = 2 } },
                        },
                    },
                },
            },
        energy_network = "power",
        load_class = "environment",
        category = "power",
        link = { device_link_interface = true, role = "endpoint", class = "barrier" },
        script = id,
        door_profile = {
            opening = {
                seconds = duration,
                movement_at = passable,
                air_at = duration,
                projectile_at = passable,
                opacity_at = 0,
                sound = sound,
            },
            closing = {
                seconds = duration,
                movement_at = blocking,
                air_at = duration,
                projectile_at = blocking,
                opacity_at = duration,
                sound = sound,
            },
            autoclose = "hold",
            crossing = "shutter",
            open_visual_layer = "below_open_door",
            closed_visual_layer = "closed_firedoor",
        },
        paints = {
            {
                id = "standard",
                closed = if blast then "door_loading" else shutters("closed"),
                open = if blast then "door_loading_open" else shutters("open"),
                opening = if blast then "door_loading_opening" else shutters("opening"),
                closing = if blast then "door_loading_closing" else shutters("closing"),
            },
        },
    }
end

return table.freeze(barrier_profile)
