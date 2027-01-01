-- Aggregate readings and staff announcements for the routes in content/endpoints.luau.
local shift = require("@lib/shift")

local endpoints = {}

-- The engine's docs/luau-api/queries.md bounds the current Mind query at 256.
local MIND_QUERY_LIMIT = 256
-- The 2 KiB notification budget includes the argument and both catalog renderings.
local ANNOUNCEMENT_BYTES = 512

local function summary(ev: HttpRequestPayload): HttpReply
    local limit = sim.setting.get("lunatic/tfs:population_limit")
    if type(limit) ~= "number" then
        return { request = ev.request, status = 500 }
    end

    -- Count sessions with a current Mind. Parked and pending seats have none.
    local minds = sim.query.minds({ current = true })
    local connected = 0
    for _, mind in minds do
        local player = mind.player
        if player and player.mind == mind then
            connected += 1
        end
    end

    local fields: { [string]: JsonValue } = {
        connected_minds = connected,
        minds_may_be_truncated = #minds >= MIND_QUERY_LIMIT,
        population_limit = limit,
    }
    if ev.endpoint == "round" then
        local tick = sim.tick()
        fields.tick = tick
        fields.elapsed_seconds = sim.seconds(tick)
        fields.shift_remaining_seconds = shift.remaining_seconds() or sim.json.null()
    end
    return { request = ev.request, status = 200, json = fields }
end

-- Control, format and line separator characters follow the engine's
-- crates/lunatic-core/src/locale.rs is_forbidden_display_char.
local function forbidden(code: number): boolean
    if code < 0xA0 then
        return code < 0x20 or code >= 0x7F
    end
    return code == 0xAD
        or (code >= 0x0600 and code <= 0x0605)
        or code == 0x061C
        or code == 0x06DD
        or code == 0x070F
        or (code >= 0x0890 and code <= 0x0891)
        or code == 0x08E2
        or code == 0x180E
        or (code >= 0x200B and code <= 0x200F)
        or (code >= 0x2028 and code <= 0x202E)
        or (code >= 0x2060 and code <= 0x2064)
        or (code >= 0x2066 and code <= 0x206F)
        or code == 0xFEFF
        or (code >= 0xFFF9 and code <= 0xFFFB)
        or code == 0x110BD
        or code == 0x110CD
        or (code >= 0x13430 and code <= 0x1343F)
        or (code >= 0x1BCA0 and code <= 0x1BCA3)
        or (code >= 0x1D173 and code <= 0x1D17A)
        or code == 0xE0001
        or (code >= 0xE0020 and code <= 0xE007F)
end

-- Unicode space separators on their own leave a blank announcement.
local function space(code: number): boolean
    return code == 0x20
        or code == 0xA0
        or code == 0x1680
        or (code >= 0x2000 and code <= 0x200A)
        or code == 0x202F
        or code == 0x205F
        or code == 0x3000
end

-- The endpoint decoder guarantees UTF-8 before this bounded scan.
local function single_line(text: string): boolean
    local nonblank = false
    for _, code in utf8.codes(text) do
        if forbidden(code) then
            return false
        end
        nonblank = nonblank or not space(code)
    end
    return nonblank
end

local function announce(body: JsonValue?): number
    if type(body) ~= "string" then
        return 400
    end
    if #body > ANNOUNCEMENT_BYTES then
        return 413
    end
    if not single_line(body) then
        return 400
    end

    -- The manifest fixes this pair. Delivery and recipient counts reach the
    -- ledger at apply, so the HTTP response only acknowledges the queued line.
    local refusal = sim.message.notify({
        audience = "lunatic/tfs:round",
        sender = "Charter Command",
        channel = "Common",
        message = sim.msg("lunatic/tfs:lib.rounds.announcement", { text = body }),
    })
    return if refusal then 503 else 202
end

local function response(ev: HttpRequestPayload): HttpReply?
    if ev.endpoint == "status" or ev.endpoint == "round" then
        return summary(ev)
    elseif ev.endpoint == "announce" then
        return { request = ev.request, status = announce(ev.body) }
    end
    return nil
end

function endpoints.on_request(ev: HttpRequestPayload): ()
    local reply = response(ev)
    if not reply then
        return
    end

    -- Every response has a fixed shape and fits the script budget. A broken
    -- reply must also roll back any notification staged in this transaction.
    local refusal = sim.http.reply(reply)
    if refusal then
        error("pack endpoint reply refused (" .. refusal .. ")")
    end
end

return endpoints
