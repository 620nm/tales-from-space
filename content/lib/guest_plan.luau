-- Whether a value that came from a guest program or over the network has the
-- shape it must have. Nothing here trusts its argument, reads the world or
-- raises; what a well-formed answer may do is its caller's.
local guest_plan = {}

local MAX_TOKEN_BYTES = 64

-- A number in `low..=high`. NaN and the infinities fail.
function guest_plan.finite(value: unknown, low: number, high: number): boolean
    return type(value) == "number" and value == value and value >= low and value <= high
end

-- A whole number in `low..=high`.
function guest_plan.whole(value: unknown, low: number, high: number): boolean
    return type(value) == "number" and value >= low and value <= high and value % 1 == 0
end

-- A short nonempty word with no control characters: an id or a service name.
function guest_plan.token(value: unknown): boolean
    return type(value) == "string"
        and #value > 0
        and #value <= MAX_TOKEN_BYTES
        and not value:find("%c")
end

-- A table naming no field outside `allowed`. A missing field passes.
function guest_plan.fields(value: unknown, allowed: { [string]: boolean }): boolean
    if type(value) ~= "table" then
        return false
    end
    for key in value do
        if type(key) ~= "string" or not allowed[key] then
            return false
        end
    end
    return true
end

-- A list of at most `limit` items, with no gap and no other key. What the
-- items are is not looked at.
function guest_plan.list(value: unknown, limit: number): boolean
    if type(value) ~= "table" then
        return false
    end
    local length = #value
    if length > limit then
        return false
    end
    local count = 0
    for index in value do
        if not guest_plan.whole(index, 1, length) then
            return false
        end
        count += 1
    end
    return count == length
end

return guest_plan
