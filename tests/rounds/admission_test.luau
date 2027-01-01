-- A token-only connection bypasses the profile policy. Force one failure
-- to prove each mode asks before it gives a verified profile a seat.
local profile = string.rep("a", 64)
for _, mode in { "free_build", "space_station" } do
    t.world_file("cold_outpost.ron", 0, mode)
    t.fail_next_handler("participant.admit")
    t.connect(profile)
    local errors = t.script_errors()
    assert(#errors == 1 and string.find(errors[1].why, "failed by the spec", 1, true), mode .. " runs admission")
    assert(t.round_status().connected == 0, mode .. " refuses when its policy cannot answer")

    local player = t.connect(profile)
    assert(t.round_status().connected == 1, mode .. " admits the next attempt by default")
    if mode == "free_build" then
        t.tick()
        assert(assert(t.body(player)).controllable, "the builder can play")
    else
        local draft = t.prepare(player, { name = "Ada Bell", choices = { ranked = { "assistant" } } })
        assert(draft and draft.draft.name == "Ada Bell", "the crew member can prepare")
    end
    for _, row in t.ledger_rows("script_notification_delivered") do
        assert(row.audience ~= "private", "an empty welcome sends no private line")
    end
    assert(#t.script_errors() == 0)
end

-- The spec server uses the pack's defaults. Supply other settings and
-- reserved seats directly to the same decision function.
type Attempt = { key: string, connected: number, reserved: number }
type Refusal = (Attempt, "open" | "allowlist" | "closed", { string }, number) -> string?
local refusal = t.content_module("rounds/admission").refusal :: Refusal
local key = "pk_" .. profile
local other = "pk_" .. string.rep("b", 64)
local attempt = { key = key, connected = 1, reserved = 0 }
local listed = { other, key }
local missing_lists: { { string } } = { {}, { other }, { profile }, { key .. "0" }, { "pk_" .. string.upper(profile) } }

assert(refusal(attempt, "open", { other }, 0) == nil, "open ignores a stored allowlist")
assert(refusal(attempt, "closed", listed, 0) == "lunatic/tfs:lib.admission.closed", "closed overrides membership")
for _, missing in missing_lists do
    assert(
        refusal(attempt, "allowlist", missing, 1) == "lunatic/tfs:lib.admission.allowlist",
        "only an exact match can reach the capacity check"
    )
end
assert(refusal(attempt, "allowlist", listed, 2) == nil, "a listed profile can take the last seat")
assert(refusal(attempt, "open", {}, 1) == "lunatic/tfs:lib.admission.full", "open still checks capacity")
attempt.reserved = 1
assert(refusal(attempt, "allowlist", listed, 2) == "lunatic/tfs:lib.admission.full", "the last seat is reserved")
assert(refusal(attempt, "allowlist", listed, 0) == nil, "zero lifts the cap")
