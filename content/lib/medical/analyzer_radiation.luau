-- Read-only radiological extension for the handheld health analyzer
-- (`content/items/surgery/health_analyzer.luau`): reports body radiation
-- burden and live dose rate, external surface film contamination, and internal
-- or vessel radioisotopes, staying silent on clean subjects to preserve the
-- frozen base report and pathogen suffix contract.

local analyzer_radiation = {}

type MessageArgs = { [string]: string | number | boolean | Quantity }

type FilmSummary = {
    moles: number,
    substances: { string },
}

type IsotopeSummary = {
    moles: number,
    substances: { string },
}

local SECONDS_PER_HOUR = 3600.0
local DOSE_EPSILON_SV = 1e-9
local RATE_EPSILON_SV_S = 1e-12
local MOLES_EPSILON = 1e-12

-- Declared pack radioisotopes (`docs/RADIATION.md`).
local RADIOACTIVE_SUBSTANCES: { [string]: boolean } = {
    polonium = true,
    radium = true,
    radon = true,
    tritiated_water = true,
    tritium = true,
    uf6 = true,
    uranium = true,
}
table.freeze(RADIOACTIVE_SUBSTANCES)

local MSG_PREFIX = "lunatic/tfs:lib.analyzer_radiation."
local MSG_BODY_BURDEN = MSG_PREFIX .. "body_burden"
local MSG_SURFACE_FILM = MSG_PREFIX .. "surface_film"
local MSG_INTERNAL_ISOTOPES = MSG_PREFIX .. "internal_isotopes"
local MSG_VESSEL_ISOTOPES = MSG_PREFIX .. "vessel_isotopes"

local registered = false

local function send_line(user: Handle, key: string, args: MessageArgs): ()
    sim.message.send({
        recipient = user,
        message = sim.msg(key, args),
    })
end

local function format_sv(total_sv: number): Quantity
    local safe = if total_sv > 0 then total_sv else 0.0
    return sim.qty(safe, "custom", {
        symbol = "Sv",
        scale = "micro_to_kilo",
        trim_decimals = 2,
    })
end

local function format_dose_rate(rate_sv_s: number): Quantity
    local sv_per_hour = if rate_sv_s > 0 then rate_sv_s * SECONDS_PER_HOUR else 0.0
    return sim.qty(sv_per_hour, "custom", {
        symbol = "Sv/h",
        scale = "micro_to_kilo",
        trim_decimals = 2,
    })
end

local function format_moles(moles: number): Quantity
    local safe = if moles > 0 then moles else 0.0
    return sim.qty(safe, "custom", {
        symbol = "mol",
        scale = "micro_to_kilo",
        trim_decimals = 2,
    })
end

local function append_film_substances(
    film: FilmRead?,
    seen: { [string]: boolean },
    names: { string }
): number
    if film == nil or film.moles <= MOLES_EPSILON then
        return 0.0
    end
    for _, sub in film.substances do
        if sub.moles > MOLES_EPSILON and not seen[sub.id] then
            seen[sub.id] = true
            names[#names + 1] = sub.id
        end
    end
    return film.moles
end

local function read_target_film(target: Handle, include_worn: boolean): FilmSummary
    local seen: { [string]: boolean } = {}
    local names: { string } = {}
    local total_moles = append_film_substances(sim.film.read(target), seen, names)
    if include_worn and target.kind == "body" then
        local carried = sim.inventory(target, { nested = false })
        for i = 1, #carried do
            local row = carried[i]
            if row.location.kind == "worn" or row.location.equipment_slot ~= nil then
                total_moles += append_film_substances(sim.film.read(row.item), seen, names)
            end
        end
    end
    table.sort(names)
    return { moles = total_moles, substances = names }
end

local function read_radioactive_contents(read: MatterRead?): IsotopeSummary
    local names: { string } = {}
    local total_moles = 0.0
    if read == nil then
        return { moles = 0.0, substances = names }
    end
    for id, phases in read.contents do
        if RADIOACTIVE_SUBSTANCES[id] then
            local moles = (phases.solid or 0)
                + (phases.liquid or 0)
                + (phases.gas or 0)
                + (phases.suspended or 0)
            if moles > MOLES_EPSILON then
                total_moles += moles
                names[#names + 1] = id
            end
        end
    end
    table.sort(names)
    return { moles = total_moles, substances = names }
end

local function report_body(user: Handle, target: Handle, body_state: BodyRead?): ()
    local dose = sim.radiation.get_dose(target)
    local burden_sv = 0.0
    local rate_sv_s = 0.0
    if dose ~= nil then
        burden_sv = dose.burden_sv
        rate_sv_s = dose.rate_sv_s
    elseif body_state ~= nil then
        local prop_burden = body_state.properties.dose_burden_sv
        local prop_rate = body_state.properties.dose_rate_sv_s
        if type(prop_burden) == "number" then
            burden_sv = prop_burden
        end
        if type(prop_rate) == "number" then
            rate_sv_s = prop_rate
        end
    end

    if burden_sv > DOSE_EPSILON_SV or rate_sv_s > RATE_EPSILON_SV_S then
        send_line(user, MSG_BODY_BURDEN, {
            burden = format_sv(burden_sv),
            rate = format_dose_rate(rate_sv_s),
        })
    end

    local film = read_target_film(target, true)
    if film.moles > MOLES_EPSILON and #film.substances > 0 then
        send_line(user, MSG_SURFACE_FILM, {
            moles = format_moles(film.moles),
            substances = table.concat(film.substances, ", "),
        })
    end

    local internal = read_radioactive_contents(sim.matter_read(target))
    if internal.moles > MOLES_EPSILON and #internal.substances > 0 then
        send_line(user, MSG_INTERNAL_ISOTOPES, {
            moles = format_moles(internal.moles),
            substances = table.concat(internal.substances, ", "),
        })
    end
end

local function report_vessel(user: Handle, target: Handle, vessel_read: MatterRead?): ()
    local read = if vessel_read ~= nil then vessel_read else sim.matter_read(target)
    local isotopes = read_radioactive_contents(read)
    if isotopes.moles > MOLES_EPSILON and #isotopes.substances > 0 then
        send_line(user, MSG_VESSEL_ISOTOPES, {
            moles = format_moles(isotopes.moles),
            substances = table.concat(isotopes.substances, ", "),
        })
    end

    local film = read_target_film(target, false)
    if film.moles > MOLES_EPSILON and #film.substances > 0 then
        send_line(user, MSG_SURFACE_FILM, {
            moles = format_moles(film.moles),
            substances = table.concat(film.substances, ", "),
        })
    end
end

function analyzer_radiation.register(): ()
    if registered then
        return
    end
    registered = true

    sim.define("message", MSG_BODY_BURDEN, { placeholders = { "burden", "rate" } })
    sim.define("message", MSG_SURFACE_FILM, { placeholders = { "moles", "substances" } })
    sim.define("message", MSG_INTERNAL_ISOTOPES, { placeholders = { "moles", "substances" } })
    sim.define("message", MSG_VESSEL_ISOTOPES, { placeholders = { "moles", "substances" } })
end

function analyzer_radiation.report(
    user: Handle,
    target: Handle,
    kind: "body" | "vessel",
    body_state: BodyRead?,
    vessel_read: MatterRead?
): ()
    if kind == "body" then
        report_body(user, target, body_state)
    else
        report_vessel(user, target, vessel_read)
    end
end

return analyzer_radiation
