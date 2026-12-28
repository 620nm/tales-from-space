-- A radio carrier with no tile: alive, tuned in, and standing nowhere.
--
-- A living body shut in a cadaver chamber keeps everything it holds --
-- its Lifeline key included -- and loses its coordinates entirely
-- (cadaver_chamber_test.luau: a stowed thing has no tile at all). The
-- engine still offers that carrier as a `speech.radio` listener row,
-- and the policy's answer is the signal model's one honest sentence
-- about somebody standing nowhere: not heard (lib/radio.luau, the
-- guarded tile read). What this spec is really pinning is the failure
-- mode that MUST NOT happen: one odd carrier erroring the handler,
-- which would quarantine the registration and quietly turn every
-- radio on the station back into a station-wide megaphone. So the
-- proof is double -- the stowed carrier hears nothing, AND the policy
-- demonstrably still ran for everybody else (the far listener's
-- silence: fall-open would have delivered to them).

local function said(p, line)
    for _, m in ipairs(t.messages(p)) do
        if m == line then
            return true
        end
    end
    return false
end

-- The bay: a chamber in the aisle, its patient's spawn beside it, and two
-- more listeners staked out on the corridor.
-- Distances from the speaker at (1,1): near (8,1) = 7, f = 0.7,
-- whole; far (12,1) = 11, outside LOCAL_RADIUS -- no tower here.
t.world(
    [==[(
    name: "stowed listener",
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "##############",
                "#............#",
                "#............#",
                "#Gao.........#",
                "##############",
            ],
            items: [
                (1, 1, "encryption_key.medical"),
                (3, 1, "encryption_key.medical"),
                (8, 1, "encryption_key.medical"),
                (12, 1, "encryption_key.medical"),
            ],
            structures: [
                (1, 1, "player_spawn", { "jobs": "assistant" }),
                (3, 1, "player_spawn", { "jobs": "engineer" }),
                (8, 1, "player_spawn", { "jobs": "medic" }),
                (12, 1, "player_spawn", { "jobs": "captain" }),
                (2, 1, "cadaver_chamber"),
                (2, 3, "apn"),
            ],
            conduits: [
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "..............",
        "..............",
        "..............",
        "..............",
        "..............",
    ],
)]==],
    0
)

local speaker = t.join("assistant")
local patient = t.join("engineer")
local l_near = t.join("medic")
local l_far = t.join("captain")
t.run_seconds(1.0)

local function pocket(p)
    local x, y = t.pos(p)
    t.click(p, x, y, assert(t.target_at(p, x, y, "encryption_key.medical")))
    t.run_ticks(2)
    assert(t.hands(p).held == "encryption_key.medical", "the key is in hand")
end
pocket(speaker)
pocket(patient)
pocket(l_near)
pocket(l_far)

-- Open it, walk the patient onto it, lie them down, shut it: the cadaver
-- chamber's own contract (cadaver_chamber_test.luau). The chamber answers an
-- EMPTY hand, so the key goes down for the doorman's work and comes back after.
t.drop(speaker)
t.run_ticks(2)
local chamber = t.target_at(speaker, 2, 1, "cadaver_chamber")
assert(chamber ~= nil, "one targetable chamber")
t.click(speaker, 2, 1, chamber)
t.tick()
assert(assert(t.structure_at(2, 1)).state == "open", "the chamber opens")
t.move(patient, "south")
t.run_ticks(4)
t.move(patient, "west")
t.run_ticks(4)
t.rest(patient)
t.run_ticks(2)
t.click(speaker, 2, 1, chamber)
t.tick()
assert(assert(t.structure_at(2, 1)).state == "closed", "and shuts, patient aboard")
assert(t.body_id(patient) ~= nil, "the body still exists; it simply has no tile")
pocket(speaker)

-- ---------------------------------------------------------------
-- THE LINE. The near listener reads it whole, so the policy ran; the
-- far one is past the local circle, so the policy WORKED (fall-open
-- would have delivered the original station-wide); and the stowed
-- carrier, alive and tuned, heard nothing from nowhere.
-- ---------------------------------------------------------------
local _ = t.messages(speaker)
local _ = t.messages(patient)
local _ = t.messages(l_near)
local _ = t.messages(l_far)
t.say(speaker, ";sound off if you can hear me")
t.run_ticks(2)
assert(said(speaker, "sound off if you can hear me"), "the speaker hears themself")
assert(said(l_near, "sound off if you can hear me"), "the aisle listener reads the line whole")
assert(#t.messages(l_far) == 0, "the far listener is past the circle -- the policy still ran")
assert(
    #t.messages(patient) == 0,
    "a carrier with no tile is not heard, and costs nobody else anything"
)
