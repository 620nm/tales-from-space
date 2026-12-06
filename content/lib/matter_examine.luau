-- What a look says about matter: a vessel's contents (or that it is empty),
-- its warmth and its condition, the vessel docked in a machine, and what is
-- lying on a tile. Read from `sim.matter_read` in the `examine.lines`
-- handler for a target the viewer is already examining (engine
-- docs/wiki/examine.md §3.4); the lines follow the engine's own facts.
local matter_examine = {}

-- The smallest amount, in mol, one (substance, state) row is named at.
local MIN_MOL = 0.005
-- The gauge pressure (kPa) past which a sealed vessel with no failure rule
-- of its own -- a stoppered beaker, a capped bottle -- says it strains
-- against its lid. A sentence, not a promise: nothing breaks at it.
local STRAIN_KPA = 150

local M = "lunatic/tfs:main.examine."
-- A condensed row says the room it takes up; a gas or suspended one cannot.
local CONDENSED_ROW = { "volume", "amount", "substance" }
local AMOUNT_ROW = { "amount", "substance" }

type Phase = "solid" | "liquid" | "gas" | "suspended"

type Row = {
    name: string,
    color: string?,
    phase: Phase,
    moles: number,
    ml: number,
}

local PHASES: { Phase } = { "solid", "liquid", "gas", "suspended" }

function matter_examine.define()
    for _, key in { "cold", "warm", "hot", "scalding", "empty", "docked_vessel", "straining", "leaking", "broken" } do
        sim.define("message", M .. key, { placeholders = {} })
    end
    for _, key in { "holds.gas", "holds.suspended" } do
        sim.define("message", M .. key, { placeholders = AMOUNT_ROW })
    end
    for _, key in {
        "holds.liquid",
        "holds.solid",
        "puddle",
        "deck",
        "on_ground",
        "bed.liquid",
        "bed.solid",
    } do
        sim.define("message", M .. key, { placeholders = CONDENSED_ROW })
    end
end

local function warmth(temp_k: number): string?
    if temp_k < 280.0 then
        return "cold"
    elseif temp_k <= 315.0 then
        return nil
    elseif temp_k <= 370.0 then
        return "warm"
    elseif temp_k <= 500.0 then
        return "hot"
    end
    return "scalding"
end

-- A volume in the unit its own size asks for (the engine's fmt_liters).
local function liters(ml: number): string
    local l = ml / 1000
    if math.abs(l) < 1 then
        return string.format("%.1f mL", ml)
    elseif math.abs(l) < 100 then
        return string.format("%.2f L", l)
    end
    return string.format("%.0f L", l)
end

local function amount(entry: MatterPhases, phase: Phase): (number?, number)
    if phase == "solid" then
        return entry.solid, entry.solid_ml or 0
    elseif phase == "liquid" then
        return entry.liquid, entry.liquid_ml or 0
    elseif phase == "gas" then
        return entry.gas, 0
    end
    return entry.suspended, 0
end

-- Rows grouped by display name and state, at or over MIN_MOL, most first.
-- `keep(entry, phase)` picks which (substance, state) amounts count.
local function rows(read: MatterRead, keep: (MatterPhases, Phase) -> boolean): { Row }
    local out: { Row } = {}
    for _, entry in read.contents do
        for _, phase in PHASES do
            local moles, ml = amount(entry, phase)
            if moles ~= nil and moles > 0 and keep(entry, phase) then
                local found: Row? = nil
                for _, row in out do
                    if row.name == entry.name and row.phase == phase then
                        found = row
                    end
                end
                if found ~= nil then
                    found.moles += moles
                    found.ml += ml
                else
                    table.insert(out, {
                        name = entry.name,
                        color = entry.color,
                        phase = phase,
                        moles = moles,
                        ml = ml,
                    })
                end
            end
        end
    end
    local kept: { Row } = {}
    for _, row in out do
        if row.moles >= MIN_MOL then
            table.insert(kept, row)
        end
    end
    table.sort(kept, function(a: Row, b: Row): boolean
        if a.moles ~= b.moles then
            return a.moles > b.moles
        end
        return a.name < b.name
    end)
    return kept
end

local function said(key: string, line: string, row: Row): ExamineLineRow
    local values: { [string]: string | number | boolean } = { amount = string.format("%.2f", row.moles), substance = row.name }
    if row.phase == "solid" or row.phase == "liquid" then
        values.volume = liters(row.ml)
    end
    return {
        key = key,
        message = sim.msg(M .. line, values),
        tints = if row.color ~= nil then { { arg = "substance", color = row.color } } else nil,
    }
end

local function plain(key: string, line: string): ExamineLineRow
    return { key = key, message = sim.msg(M .. line, {}) }
end

-- A vessel's lines under `prefix`: contents or empty, warmth, then its
-- condition. A shell sealed by construction is never seen into.
local function vessel(lines: { ExamineLineRow }, prefix: string, read: MatterRead)
    if not read.closed_shell then
        local held = rows(read, function()
            return true
        end)
        if #held == 0 then
            table.insert(lines, plain(prefix .. ".1.00", "empty"))
        else
            for i, row in held do
                table.insert(lines, said(string.format("%s.1.%02d", prefix, i), "holds." .. row.phase, row))
            end
            local feel = warmth(read.temp_k)
            if feel ~= nil then
                table.insert(lines, plain(prefix .. ".2", feel))
            end
        end
    end
    if not read.sealed then
        return
    end
    local integrity = read.integrity
    local straining = if integrity ~= nil
        then read.pressure_kpa >= (integrity.strain_kpa or STRAIN_KPA)
        else read.pressure_kpa > STRAIN_KPA
    if straining and not (integrity ~= nil and integrity.broken) then
        table.insert(lines, plain(prefix .. ".3", "straining"))
    end
    if integrity ~= nil and integrity.leaking then
        table.insert(lines, plain(prefix .. ".4", "leaking"))
    elseif integrity ~= nil and integrity.broken then
        table.insert(lines, plain(prefix .. ".5", "broken"))
    end
end

-- What is lying on a tile, condensed phases only and only what its
-- matter overlay draws; never the air over it.
local function lying(lines: { ExamineLineRow }, ev: ExamineLinesPayload, read: MatterRead)
    local liquid = rows(read, function(entry, phase)
        return phase == "liquid" and entry.liquid_drawn == true
    end)
    for i, row in liquid do
        table.insert(lines, said(string.format("matter.t.1.%02d", i), if ev.bed then "bed.liquid" else "puddle", row))
    end
    local solid = rows(read, function(entry, phase)
        return phase == "solid" and entry.solid_drawn == true
    end)
    local place = if ev.bed then "bed.solid" elseif ev.ground_shown then "on_ground" else "deck"
    for i, row in solid do
        table.insert(lines, said(string.format("matter.t.2.%02d", i), place, row))
    end
end

function matter_examine.append(ev: ExamineLinesPayload): { ExamineLineRow }
    local lines = table.clone(ev.lines)
    local subject = ev.subject
    if subject ~= nil then
        -- A body reads as its circulation, which a look never names.
        if subject.kind == "body" then
            return lines
        end
        local read = sim.matter_read(subject)
        if read ~= nil then
            vessel(lines, "matter.a", read)
        end
        -- Glass is glass: a vessel in a machine is as visible as one on the deck.
        local docked = subject:docked()
        if docked ~= nil then
            table.insert(lines, plain("matter.b.0", "docked_vessel"))
            local held = sim.matter_read(docked)
            if held ~= nil then
                vessel(lines, "matter.b", held)
            end
        end
    elseif ev.at ~= nil then
        local read = sim.matter_read(ev.at.matter)
        if read ~= nil then
            lying(lines, ev, read)
        end
    end
    return lines
end

return matter_examine
