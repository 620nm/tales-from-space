-- Match addressed service traffic to the controller send that owns it.
local turbine_service = require("@lib/power/turbine_service")

local controller_service = {}

export type Command = {
    op: "service",
    id: string,
    to: string,
    service: string,
    payload: unknown,
    request: boolean,
    sent: boolean?,
    abandoned: boolean?,
    send_token: string?,
    token: LinkReplyToken?,
}

function controller_service.address(s: unknown): boolean
    return type(s) == "string"
        and #s == 17
        and s == s:lower()
        and s:match("^%x%x%-%x%x%-%x%x%-%x%x%-%x%x%-%x%x$") ~= nil
end

local next_send_id = 0

function controller_service.send_token(): string
    next_send_id += 1
    return "controller.service/" .. tostring(next_send_id)
end

local function same_payload(left: unknown, right: unknown): boolean
    if type(left) ~= "table" or type(right) ~= "table" then
        return false
    end
    local expected = left :: { [string]: unknown }
    local actual = right :: { [string]: unknown }
    local expected_count = 0
    for key, value in expected do
        if actual[key] ~= value then
            return false
        end
        expected_count += 1
    end
    local actual_count = 0
    for _ in actual do
        actual_count += 1
    end
    return expected_count == actual_count
end

function controller_service.matches(
    sender: Handle,
    ev: LinkServiceDeliveryPayload,
    active: Command?
): boolean
    if
        active == nil
        or not sender.alive
        or not ev.self.alive
        or sim.disl.slot_program(sender, "controller") == nil
        or ev.service ~= turbine_service.SERVICE
        or ev.result ~= "done"
        or not turbine_service.valid_request(ev.payload)
        or active.sent ~= true
        or active.abandoned == true
        or active.service ~= ev.service
        or active.request ~= (ev.reply ~= nil)
        or not same_payload(active.payload, ev.payload)
    then
        return false
    end
    local sender_state = sim.link_state(sender)
    local recipient_state = sim.link_state(ev.self)
    if
        sender_state == nil
        or sender_state.suspended
        or sender_state.mac ~= ev.from
        or recipient_state == nil
        or recipient_state.suspended
        or recipient_state.mac ~= active.to
    then
        return false
    end
    if active.request then
        return active.token ~= nil and active.token == ev.reply
    end
    return active.token == nil and ev.reply == nil
end

return table.freeze(controller_service)
