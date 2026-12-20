local illness_actions = require("@helpers/illness_actions")

local SEED = 1
local COLD = 0

-- Compatible donors per receiver, 0-based roster indices in tg order
-- (content/lib/blood_identity.luau COMPATIBLE; tg blood_types.dm:13).
local COMPATIBLE: { { number } } = {
    { 0 }, -- O-
    { 0, 1 }, -- O+
    { 2, 0 }, -- A-
    { 2, 3, 0, 1 }, -- A+
    { 4, 0 }, -- B-
    { 4, 5, 0, 1 }, -- B+
    { 2, 4, 6, 0 }, -- AB-
    { 2, 3, 4, 5, 0, 1, 6, 7 }, -- AB+
}

local function compatible(receiver: number, donor: number): boolean
    for _, candidate in ipairs(COMPATIBLE[receiver + 1]) do
        if candidate == donor then
            return true
        end
    end
    return false
end

-- One leg of the former rhinovirus ward spec, on its own fresh world
-- (P15.28): blood drawn from an infected donor keeps the donor's type
-- and the virus; a compatible recipient is infected without toxin, an
-- incompatible one is infected with toxin and keeps its own type.
-- Blood types are keyed to each body's Mind name, so the donor and
-- recipients are chosen from the types this world actually dealt
-- instead of pinning one seed's deal. Keep the jobs' default breath
-- masks: the masked donor cannot also spread this by air.
t.world(
    [==[(
    name: "rhinovirus transfusion",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "#......#",
                "########",
            ],
            structures: [
                (3, 1, "player_spawn", { "jobs": "medic" }),
                (2, 1, "player_spawn", { "jobs": "engineer" }),
                (4, 1, "player_spawn", { "jobs": "assistant" }),
                (2, 2, "player_spawn", { "jobs": "captain" }),
                (4, 2, "player_spawn", { "jobs": "security" }),
            ],
            items: [
                (3, 1, "syringe"),
                (3, 2, "bottle.rhinovirus_culture"),
            ],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
    ],
)]==],
    SEED
)

local medic = t.join("medic")
local candidates = { t.join("engineer"), t.join("assistant"), t.join("captain"), t.join("security") }
t.run_ticks(3)
t.run_seconds(3)

local function body_illness(player: number): boolean
    return illness_actions.has_illness(t.body_target(player, player), COLD)
end

local types: { [number]: number } = {}
for _, player in ipairs(candidates) do
    types[player] = assert(illness_actions.blood_type(player), "every candidate is blood-typed at spawn")
end
assert(illness_actions.blood_type(medic) ~= nil, "the medic is blood-typed at spawn")

local donor: number? = nil
local compatible_recipient: number? = nil
local incompatible_recipient: number? = nil
for _, candidate_donor in ipairs(candidates) do
    local compat: number? = nil
    local incompat: number? = nil
    for _, recipient in ipairs(candidates) do
        if recipient ~= candidate_donor then
            if compatible(types[recipient], types[candidate_donor]) then
                compat = compat or recipient
            else
                incompat = incompat or recipient
            end
        end
    end
    if compat ~= nil and incompat ~= nil then
        donor = candidate_donor
        compatible_recipient = compat
        incompatible_recipient = incompat
        break
    end
end
local donor_player = assert(donor, "the dealt types offer a donor with both recipient kinds")
local compat_player = assert(compatible_recipient, "a compatible recipient was chosen")
local incompat_player = assert(incompatible_recipient, "an incompatible recipient was chosen")
local donor_type = types[donor_player]

for _, player in ipairs(candidates) do
    assert(not body_illness(player), "every candidate starts without rhinovirus")
end

-- Infect the donor through the real culture draw and injection.
local culture = assert(t.target_at(medic, 3, 2, "bottle.rhinovirus_culture"), "the culture bottle is visible")
local syringe = illness_actions.take(medic, 3, 1, "syringe")
illness_actions.draw_from_vessel(medic, 3, 2, culture)
illness_actions.set_syringe(medic, "inject")
illness_actions.inject_into_body(medic, donor_player)
assert(body_illness(donor_player), "the culture injection infects the donor")

-- Draw the donor's infected typed blood and transfuse both recipients.
illness_actions.set_syringe(medic, "draw")
illness_actions.draw_from_body(medic, donor_player)
assert(illness_actions.has_illness(syringe, COLD), "blood drawn from the infected donor retains rhinovirus")
assert(
    illness_actions.rider_number(syringe, "blood_identity", "type") == donor_type,
    "the infected donor's drawn blood keeps the donor's type"
)
illness_actions.set_syringe(medic, "inject")
assert(not body_illness(compat_player), "the compatible recipient is healthy before transfusion")
local compat_toxin = t.circulation(compat_player).toxin or 0
illness_actions.inject_into_body(medic, compat_player)
assert(body_illness(compat_player), "compatible infected blood infects the compatible recipient")
assert((t.circulation(compat_player).toxin or 0) <= compat_toxin + 1e-9, "compatible infected blood causes no toxin")

illness_actions.set_syringe(medic, "draw")
illness_actions.draw_from_body(medic, donor_player)
illness_actions.set_syringe(medic, "inject")
assert(not body_illness(incompat_player), "the incompatible recipient is healthy before transfusion")
local incompat_toxin = t.circulation(incompat_player).toxin or 0
local incompat_type = types[incompat_player]
illness_actions.inject_into_body(medic, incompat_player)
assert(body_illness(incompat_player), "incompatible infected blood still infects the recipient")
assert(illness_actions.blood_type(incompat_player) == incompat_type, "the incompatible host keeps its own type")
assert(
    (t.circulation(incompat_player).toxin or 0) > incompat_toxin + 0.001,
    "the incompatible transfusion also causes toxin"
)
