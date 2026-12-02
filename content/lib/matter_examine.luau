local matter_examine = {}

local COLD = "lunatic/tfs:main.examine.cold"
local WARM = "lunatic/tfs:main.examine.warm"
local HOT = "lunatic/tfs:main.examine.hot"
local SCALDING = "lunatic/tfs:main.examine.scalding"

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

function matter_examine.append(
    existing: { ExamineLineRow },
    temperatures_k: { number }
): { ExamineLineRow }
    if #temperatures_k == 0 then
        return existing
    end
    local lines = table.clone(existing)
    for section, temperature in ipairs(temperatures_k) do
        local key = temperature_message(temperature)
        if key ~= nil then
            table.insert(lines, {
                key = "matter-warmth-" .. tostring(section),
                message = sim.msg(key, {}),
                matter_section = section,
            })
        end
    end
    return lines
end

return matter_examine
