local matter_examine = {}

local COLD = "lunatic/tfs:main.examine.cold"
local WARM = "lunatic/tfs:main.examine.warm"
local HOT = "lunatic/tfs:main.examine.hot"
local SCALDING = "lunatic/tfs:main.examine.scalding"

export type MatterWarmthRow = {
    key: string,
    message_key: string,
    matter_section: number,
}

local function temperature_message(temp_k: number): string?
    if temp_k < 280.0 then
        return COLD
    elseif temp_k <= 315.0 then
        return nil
    elseif temp_k <= 370.0 then
        return WARM
    elseif temp_k <= 500.0 then
        return HOT
    else
        return SCALDING
    end
end

function matter_examine.rows(temperatures_k: { number }): { MatterWarmthRow }
    local rows: { MatterWarmthRow } = {}
    for section, temp_k in ipairs(temperatures_k) do
        local message_key = temperature_message(temp_k)
        if message_key ~= nil then
            table.insert(rows, {
                key = "matter-warmth-" .. tostring(section),
                message_key = message_key,
                matter_section = section,
            })
        end
    end
    return rows
end

function matter_examine.append(
    existing: { ExamineLineRow },
    temperatures_k: { number }
): { ExamineLineRow }
    if #temperatures_k == 0 then
        return existing
    end
    local lines = table.clone(existing)
    for _, row in ipairs(matter_examine.rows(temperatures_k)) do
        table.insert(lines, {
            key = row.key,
            message = sim.msg(row.message_key, {}),
            matter_section = row.matter_section,
        })
    end
    return lines
end

return matter_examine
