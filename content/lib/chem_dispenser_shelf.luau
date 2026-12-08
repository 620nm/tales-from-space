-- The chem dispenser's stocked shelf (`machines/chem_dispenser.luau`):
-- tg's base + upgrade reagents trimmed to the pack's substances (D1, D19).
export type ShelfEntry = {
    key: string,
    name: string,
    rest_phase: string,
}

local shelf: { ShelfEntry } = {
    { key = "carbon", name = "carbon", rest_phase = "solid" },
    { key = "chlorine", name = "chlorine", rest_phase = "gas" },
    { key = "sodium", name = "sodium", rest_phase = "solid" },
    { key = "potassium", name = "potassium", rest_phase = "solid" },
    { key = "silicon", name = "silicon", rest_phase = "solid" },
    { key = "aluminium", name = "aluminium", rest_phase = "solid" },
    { key = "iron", name = "iron", rest_phase = "solid" },
    { key = "water", name = "water", rest_phase = "liquid" },
    { key = "ethanol", name = "ethanol", rest_phase = "liquid" },
    { key = "sugar", name = "sugar", rest_phase = "solid" },
    { key = "naphtha", name = "naphtha", rest_phase = "liquid" },
    { key = "polymer_catalyst", name = "polymer catalyst", rest_phase = "liquid" },
    { key = "synthesis_catalyst", name = "synthesis catalyst", rest_phase = "liquid" },
    { key = "bromine", name = "bromine", rest_phase = "liquid" },
    { key = "copper", name = "copper", rest_phase = "solid" },
    { key = "lithium", name = "lithium", rest_phase = "solid" },
    { key = "mercury", name = "mercury", rest_phase = "liquid" },
    { key = "phosphorus", name = "phosphorus", rest_phase = "solid" },
    { key = "sulfur", name = "sulfur", rest_phase = "solid" },
    { key = "sulfuric_acid", name = "sulfuric acid", rest_phase = "liquid" },
    { key = "ammonia", name = "ammonia", rest_phase = "gas" },
    { key = "ash", name = "ash", rest_phase = "solid" },
    { key = "saltpeter", name = "saltpeter", rest_phase = "solid" },
    { key = "salt", name = "salt", rest_phase = "solid" },
    { key = "iron_oxide", name = "iron oxide", rest_phase = "solid" },
}

return shelf
