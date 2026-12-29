-- Hydrogen cyanide snowfall on the cryo-hydrocarbon world (`cryo_hydrocarbon`)
-- deposits solid HCN frost at 200 K. Switching to `cryo_warm_front` (240 K,
-- below HCN's 259.86 K triple point) stops snowfall and sublimes the frost
-- straight to vapor without ever forming liquid HCN.
local MAP = [==[(
    name: "cryo hcn sublimation",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(200.0)),
    legend: {
        'o': (composition: ()),
    },
    levels: [
        (
            rows: [
                "ooooo",
                "ooooo",
                "ooooo",
            ],
            structures: [(1, 1, "player_spawn")],
        ),
    ],
)]==]

local function solid_hcn(x: number, y: number): number
    local solid = t.room_solid(x, y)
    if solid == nil then
        error(`expected solid reading at ({x}, {y})`)
    end
    return solid.hcn or 0
end

local function liquid_hcn(x: number, y: number): number
    local liquid = t.room_liquid(x, y)
    if liquid == nil then
        error(`expected liquid reading at ({x}, {y})`)
    end
    return liquid.hcn or 0
end

local function room_temp(x: number, y: number): number
    local kelvin = t.room_temperature(x, y)
    if kelvin == nil then
        error(`expected air temperature at ({x}, {y})`)
    end
    return kelvin
end

t.world(MAP, 0, "free_build")
assert(
    t.environment().id == "cryo_hydrocarbon",
    "200 K map rolls cryo_hydrocarbon, got " .. t.environment().id
)

t.run_seconds(35)
local frost_before = solid_hcn(2, 1)
assert(frost_before > 0, `HCN snowfall deposited solid frost, got {frost_before}`)
assert(liquid_hcn(2, 1) == 0, "no liquid HCN forms at 200 K")

assert(t.set_weather(nil, "cryo_warm_front") == nil, "apply cryo_warm_front")

for step = 1, 120 do
    t.run_seconds(10)
    local liq = liquid_hcn(2, 1)
    assert(liq == 0, `HCN must sublime without liquid phase at step {step}, got {liq}`)
    if solid_hcn(2, 1) < 1e-6 then
        break
    end
end

local frost_after = solid_hcn(2, 1)
local liquid_after = liquid_hcn(2, 1)
local final_temp_k = room_temp(2, 1)
assert(frost_after < 1e-6, `HCN frost sublimed away, got {frost_after}`)
assert(liquid_after == 0, `no liquid HCN remains after sublimation, got {liquid_after}`)
-- Latent heat of sublimation cools the tile slightly below 240 K while frost
-- leaves, while staying well beneath HCN's 259.86 K triple point.
assert(
    final_temp_k >= 235.0 and final_temp_k <= 259.0,
    `warm front air stayed between 235 K and 259 K, got {final_temp_k}`
)
