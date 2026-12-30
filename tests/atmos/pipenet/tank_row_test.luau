local composition = require("@helpers/composition")
local vessel = require("@helpers/vessel")

-- A small tank row fixture: seven stationary reservoirs, one per
-- substance the atmosphere bench runs on. The row is deliberately
-- unplumbed so each placement owns exactly one substance.
--
-- The point of the room is that each tank holds ITS OWN substance, and
-- the point of the map format change is that it says so per placement --
-- no `oxygen_tank` prototype beside a `nitrogen_tank` beside a
-- `plasma_tank`, which is the ladder tg's twenty /tank/<gas> subtypes
-- climb and the one this pack refuses. So the assertion that matters
-- is the boring one: seven vessels, seven contents, no cross-talk.
--
-- Five of them gauge at the charge the map wrote. Two do not, and both
-- for the same reason: they hold something with a phase diagram on it,
-- and 23 000 kPa is a pressure no real gas stands at without giving
-- some of itself up.
--
-- WATER is the plainest case. At room temperature most of that fill
-- belongs in the bottom of the tank, and the gauge falls to the dew
-- point the first time the vessel takes a phase step. `vessel.tank_moles`
-- sums a substance over every phase it is in, so the moles it reports
-- are the same before and after -- which is why the water tank is
-- specced in moles and never in kPa.
--
-- CARBON DIOXIDE is the interesting one, and it is new: co2 carries a
-- real triple point and a real critical temperature now (216.55 K at
-- 517 kPa; 304.1 K), so a bottle charged to 23 MPa at room temperature
-- is a bottle well over its own saturation line -- CO2 liquefies at
-- 6.3 MPa at 300 K. Part of the charge condenses, the latent heat it
-- gives up has nowhere to go (a stationary tank is not deck-coupled,
-- so the sweep is adiabatic), and the mixture warms until it reaches
-- the CRITICAL temperature, where there is no longer any distinction
-- to condense across and the sweep stops. That is where this tank
-- sits: 304.1 K, a few hundred liters of liquid under 23.5 MPa of
-- supercritical gas. It is what a real 2 500 L bottle of CO2 does, and
-- it is the one reading in this room that is not the number the mapper
-- typed.
--
-- They are deliberately unplumbed. A tank shares with every net its
-- four mouths reach, so a main run through the row would settle all
-- seven into one mixture inside a pass -- which is exactly what this
-- spec proves does NOT happen.

t.world_file("tank_row.ron", 7)
t.join()
t.run_seconds(5)

-- The store, as the map authored it: (x, y) -> the one substance in it,
-- and its total charge over every phase in the 2 500 L reservoir (the
-- map's per-tile blend times the tank's 2.5 tiles of volume).
local gas_charge = 9436.868804259688 * 2.5
local store: {
    {
        x: number,
        y: number,
        gas: string,
        moles: number,
        condenses: boolean?,
        daughter: string?,
        daughter_ratio: number?,
    }
} = {
    { x = 1, y = 3, gas = "o2", moles = gas_charge },
    { x = 3, y = 3, gas = "n2", moles = gas_charge },
    { x = 5, y = 3, gas = "co2", moles = gas_charge, condenses = true },
    { x = 7, y = 3, gas = "plasma", moles = gas_charge },
    { x = 9, y = 3, gas = "water", moles = 27599.96916195394 * 2.5, condenses = true },
    -- Real tritium decay (`T2 -> 2 He`, half-life 12.32 yr) produces trace helium.
    {
        x = 11,
        y = 3,
        gas = "tritium",
        moles = gas_charge,
        daughter = "helium",
        daughter_ratio = 2.0,
    },
    { x = 13, y = 3, gas = "n2o", moles = gas_charge },
}

-- CO2's own critical temperature, out of substances/co2.luau.
local CO2_CRITICAL_K = 304.1

for _, row in ipairs(store) do
    local x, y = row.x, row.y
    local where = "(" .. x .. ", " .. y .. ")"
    local standing = t.structure_at(x, y)
    assert(
        standing and standing.id == "stationary_tank",
        "a tank stands at " .. where .. ": " .. tostring(standing and standing.id)
    )

    -- tg's `starting_pressure_percent = 0.5` of the 46 000 kPa rating,
    -- and it has not drifted: nothing is plumbed into these, so five
    -- seconds of atmos has had nowhere to move a mole to. Skipped for
    -- the water tank, whose gauge is a phase reading rather than a
    -- charge (see the header).
    if not row.condenses then
        local kpa = assert(vessel.tank_pressure(x, y))
        assert(math.abs(kpa - 23000.0) < 50.0, where .. " opens at half its rating: " .. kpa)
    end
end

-- The carbon dioxide tank, by the reading a phase diagram leaves. The
-- charge is the mapper's; where it SETTLED is physics, and the two
-- halves of the answer are one statement: there is liquid in the
-- bottom, and the mixture is exactly at the temperature above which
-- there could not be.
do
    local co2 = t.vessel_at(5, 3, "stationary_tank")
    assert(co2 ~= nil, "the carbon dioxide tank reads")
    local entry = co2.contents.co2
    assert(entry ~= nil, "and it is carbon dioxide")
    assert(
        (entry.liquid or 0) > 0.0,
        "part of a 23 MPa charge condensed: " .. tostring(entry.liquid)
    )
    assert((entry.gas or 0) > (entry.liquid or 0), "most of it is still gas over the top")
    assert(
        math.abs(co2.temp_k - CO2_CRITICAL_K) < 0.5,
        "and the latent heat drove it to the critical temperature, where "
            .. "condensing stops: "
            .. co2.temp_k
    )
    assert(
        co2.pressure_kpa > 23000.0,
        "the gauge reads over the charge, not under it: " .. co2.pressure_kpa
    )
    assert(
        co2.headspace_l < co2.volume_l,
        "because the liquid took room out of the shell: "
            .. co2.headspace_l
            .. " of "
            .. co2.volume_l
            .. " L"
    )
end

-- ...and each holds a DIFFERENT substance, which is the assertion the
-- whole room exists for. A pressure cannot say which gas it is, and
-- "seven tanks of oxygen" would pass every reading above.
for _, row in store do
    local x, y, held_key, want_moles = row.x, row.y, row.gas, row.moles
    local where = "(" .. x .. ", " .. y .. ")"
    local held = assert(vessel.tank_moles(x, y))
    assert(held, where .. " is a vessel with contents")
    local daughter = row.daughter
    local kinds = 0
    for key, moles in held do
        kinds = kinds + 1
        assert(
            key == held_key or (daughter ~= nil and key == daughter),
            where .. " holds " .. held_key .. ", not " .. key .. " (" .. moles .. " mol)"
        )
    end
    local want_kinds = if daughter ~= nil and held[daughter] ~= nil then 2 else 1
    assert(kinds == want_kinds, where .. " holds " .. want_kinds .. " substance(s), not " .. kinds)

    -- Every vessel keeps its whole charge, summed over every phase it is
    -- in: the water tank's 69 000 mol is 1 243 L of liquid in a 2 500 L
    -- shell, and nothing crossed from one tank to another.
    local n = assert(held[held_key], where .. " holds " .. held_key)
    local daughter_moles = if daughter ~= nil then (held[daughter] or 0) else 0
    if daughter ~= nil then
        assert(
            daughter_moles > 0 and daughter_moles < 0.01,
            where .. " holds trace " .. daughter .. " daughter, got " .. daughter_moles .. " mol"
        )
    end
    local conserved = n + (if daughter ~= nil then daughter_moles / (row.daughter_ratio or 1.0) else 0)
    assert(
        math.abs(conserved - want_moles) < want_moles * 0.000001,
        where .. " preserves its total charge across phases: " .. conserved .. " of " .. want_moles .. " mol"
    )
end

-- The room itself: sealed, breathable, and named. A store with no air
-- around it is a wall with tanks behind it.
assert(
    assert(t.room_pressure(7, 4)) > 90.0,
    "the tank row holds its air: " .. assert(t.room_pressure(7, 4)) .. " kPa"
)
assert(composition.matches(7, 4, { "station_base" }), "the row has a bare deck")
