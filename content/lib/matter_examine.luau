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
-- How many contents rows one list names before the rest fold into one
-- "and N more" line, so a whole look stays inside the engine's 16 script
-- lines with room for other handlers: one vessel, two (a vessel that
-- holds matter with another docked in it), or a tile's two layers.
local NAMED_ALONE = 8
local NAMED_PAIRED = 3
local NAMED_LAYER = 5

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
    sim.define("message", M .. "more", { placeholders = { "count" } })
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
-- Substances are visited in id order, so a shared name's color is stable.
local function rows(read: MatterRead, keep: (MatterPhases, Phase) -> boolean): { Row }
    local ids: { string } = {}
    for id in read.contents do
        table.insert(ids, id)
    end
    table.sort(ids)
    local out: { Row } = {}
    for _, id in ids do
        local entry = read.contents[id]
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

-- `found` as lines `<prefix>.NN`, naming `named` and folding the rest.
local function listed(
    lines: { ExamineLineRow },
    prefix: string,
    found: { Row },
    named: number,
    line: (Row) -> string
)
    for i, row in found do
        if i > named then
            table.insert(lines, {
                key = string.format("%s.%02d", prefix, i),
                message = sim.msg(M .. "more", { count = #found - named }),
            })
            return
        end
        table.insert(lines, said(string.format("%s.%02d", prefix, i), line(row), row))
    end
end

-- A vessel's lines under `prefix`: its condition and warmth first (keys
-- `.0.*`, so no line cap reaches them), then its contents or that it is
-- empty. A shell sealed by construction is never seen into.
local function vessel(lines: { ExamineLineRow }, prefix: string, read: MatterRead, named: number)
    local integrity = read.integrity
    if read.sealed then
        local straining = if integrity ~= nil
            then read.pressure_kpa >= (integrity.strain_kpa or STRAIN_KPA)
            else read.pressure_kpa > STRAIN_KPA
        if straining and not (integrity ~= nil and integrity.broken) then
            table.insert(lines, plain(prefix .. ".0.1", "straining"))
        end
        if integrity ~= nil and integrity.leaking then
            table.insert(lines, plain(prefix .. ".0.2", "leaking"))
        elseif integrity ~= nil and integrity.broken then
            table.insert(lines, plain(prefix .. ".0.2", "broken"))
        end
    end
    if read.closed_shell then
        return
    end
    local held = rows(read, function()
        return true
    end)
    if #held == 0 then
        table.insert(lines, plain(prefix .. ".1.00", "empty"))
        return
    end
    local feel = warmth(read.temp_k)
    if feel ~= nil then
        table.insert(lines, plain(prefix .. ".0.3", feel))
    end
    listed(lines, prefix .. ".1", held, named, function(row: Row): string
        return "holds." .. row.phase
    end)
end

-- What is lying on a tile, condensed phases only and only what its
-- matter overlay draws; never the air over it.
local function lying(lines: { ExamineLineRow }, ev: ExamineLinesPayload, read: MatterRead)
    local liquid = rows(read, function(entry, phase)
        return phase == "liquid" and entry.liquid_drawn == true
    end)
    listed(lines, "matter.t.1", liquid, NAMED_LAYER, function(): string
        return if ev.bed then "bed.liquid" else "puddle"
    end)
    local solid = rows(read, function(entry, phase)
        return phase == "solid" and entry.solid_drawn == true
    end)
    local place = if ev.bed then "bed.solid" elseif ev.ground_shown then "on_ground" else "deck"
    listed(lines, "matter.t.2", solid, NAMED_LAYER, function(): string
        return place
    end)
end

function matter_examine.append(ev: ExamineLinesPayload): { ExamineLineRow }
    local lines = table.clone(ev.lines)
    local subject = ev.subject
    if subject ~= nil then
        -- `matter_read` of a body is its circulation, which a look never
        -- names (engine docs/luau-api/matter.md).
        if subject.kind == "body" then
            return lines
        end
        local read = sim.matter_read(subject)
        -- Glass is glass: a vessel in a machine is as visible as one on the deck.
        local docked = subject:docked()
        if docked ~= nil and docked.kind == "body" then
            docked = nil
        end
        local held = if docked ~= nil then sim.matter_read(docked) else nil
        local named = if read ~= nil and held ~= nil then NAMED_PAIRED else NAMED_ALONE
        if read ~= nil then
            vessel(lines, "matter.a", read, named)
        end
        if docked ~= nil then
            table.insert(lines, plain("matter.b.0", "docked_vessel"))
            if held ~= nil then
                vessel(lines, "matter.b", held, named)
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
