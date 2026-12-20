-- Dragging a canister down the hall, plus pack pull policy and locker drag slowdown.
--
-- Ctrl+click takes hold of a loose thing and it follows you (tg's
-- `start_pulling`). The station's own example is the gas bottle: it is
-- fastened to a socket at roundstart and bolted things do not drag, so
-- moving one is two decisions -- unfasten it, then take hold -- which
-- is exactly what plumbing a spare supply into a breached room costs.
local clock = require("@helpers/clock")

t.world(
    [==[(
    name: "haulage",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'c': (composition: (components: [(component: "station_base")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#...c#",
                "######",
            ],
            items: [(3, 1, "wrench")],
            conduits: [
                (x: 3, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
            ],
            structures: [
                (3, 1, "player_spawn"),
                (4, 1, "connector_port"),
                (4, 1, "canister", { "blend": "canister_air", "open": true }),
            ],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
    // Without the socket the bottle is furniture; with it, the bottle
    // starts fastened, which is the state that refuses a grab.
    blends: {
        "canister_air": (rows: [("o2", 392.86967015394526), ("n2", 1477.93828296008)], temperature_k: 293.15, amount: per_m3),
    },
)]==],
    7
)

local p = t.join()
t.tick()

local canister = t.target_at(p, 4, 1, "canister")
assert(canister ~= nil, "the streamed canister is targetable")
assert(assert(t.structure_at(4, 1)).state == "anchored", "it starts on the socket")

-- Fastened is bolted, and bolted refuses. tg drops a pull the moment
-- `pulling.anchored` is true and never starts one on an anchored atom
-- (atoms_movable.dm:1739).
t.pull(p, 4, 1, assert(t.target_at(p, 4, 1, canister)))
t.tick()
assert(#t.ledger_rows("PullStarted") == 0, "a fastened bottle refuses the grab")

-- Unfasten it: one ratchet, no do_after, exactly as tg's portable
-- atmos `wrench_act`.
t.click(p, 3, 1, assert(t.target_at(p, 3, 1, "wrench")))
t.run_ticks(2)
assert(t.hands(p).held == "wrench", "the wrench is in hand")
t.click(p, 4, 1, assert(t.target_at(p, 4, 1, canister)))
t.run_ticks(2)
assert(assert(t.structure_at(4, 1)).state == "displaced", "it came off the socket")

-- Now it drags. The follow step puts it on the tile the player just
-- left, which is what makes a drag a drag rather than a teleport.
t.pull(p, 4, 1, assert(t.target_at(p, 4, 1, canister)))
t.tick()
assert(#t.ledger_rows("PullStarted") == 1, "the grab is on the record")

t.move(p, "west")
t.run_ticks(6)
local x, y = t.pos(p)
assert(x == 2 and y == 1, "the player walked west")
assert(
    t.same_target(assert(t.target_at(p, 3, 1, "canister")), canister),
    "the bottle followed into the vacated tile"
)
assert(t.target_at(p, 4, 1, "canister") == nil, "and is off the socket tile")

-- Letting go has its own key. Ctrl+clicking the bottle again does the
-- same thing: the grab click is a toggle here, where tg's is a no-op
-- (living.dm:408-410).
t.stop_pull(p)
t.tick()
assert(#t.ledger_rows("PullEnded") == 1, "and putting it down is on the record too")

t.move(p, "west")
t.run_ticks(6)
x, y = t.pos(p)
assert(x == 1 and y == 1, "the player walks on")
assert(
    t.same_target(assert(t.target_at(p, 3, 1, "canister")), canister),
    "the bottle stays where it was let go"
)

-- ---- shove drops pull -----------------------------------------------
-- Walking back into a pulled loose structure shoves it ahead and drops
-- the tow before follow_pull could drag it back.
t.move(p, "east")
t.run_ticks(6)
assert(t.pos(p) == 2, "back beside the canister")
t.pull(p, 3, 1, assert(t.target_at(p, 3, 1, "canister")))
t.tick()
assert(#t.ledger_rows("PullStarted") == 2, "re-grabbed the canister")
t.move(p, "east")
t.run_ticks(6)
x, y = t.pos(p)
assert(x == 3 and y == 1, "walked into the canister's tile")
assert(t.target_at(p, 4, 1, "canister") ~= nil, "shoved the canister east to (4, 1)")
assert(#t.ledger_rows("PullEnded") == 2, "shoving the pulled object dropped the tow")

-- =====================================================================
-- Policy pull breaks (crit/unconscious in human.luau) and locker
-- drag_slowdown = 0.15 seconds.
-- =====================================================================
local WIDTH = 20
local ROOF_ROW = string.rep(".", WIDTH + 2)
local CORRIDOR = string.format(
    [==[(
    name: "locker haul",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "%s",
                "#%s#",
                "%s",
            ],
            structures: [
                (1, 1, "locker"),
                (2, 1, "player_spawn"),
            ],
        ),
    ],
    roof: [
        "%s",
        "%s",
        "%s",
    ],
)]==],
    string.rep("#", WIDTH + 2),
    string.rep(".", WIDTH),
    string.rep("#", WIDTH + 2),
    ROOF_ROW,
    ROOF_ROW,
    ROOF_ROW
)

t.world(CORRIDOR, 0)
local hauler = t.join()
t.tick()

local locker = assert(t.target_at(hauler, 1, 1, "locker"))

-- ---- crit threshold releases active pull and vetoes starting one ----
t.pull(hauler, 1, 1, locker)
t.tick()
assert(#t.ledger_rows("PullStarted") == 1, "hauler grabbed the locker")
t.set_health(hauler, { brute = 100 })
t.run_ticks(2)
assert(#t.ledger_rows("PullEnded") == 1, "crossing crit released the active tow")

t.pull(hauler, 1, 1, assert(t.target_at(hauler, 1, 1, "locker")))
t.tick()
assert(#t.ledger_rows("PullStarted") == 1, "crit body is vetoed from starting a tow")

-- ---- unconscious without crit: immediate veto & life-pass release ---
t.set_health(hauler, { brute = 0 })
t.run_ticks(2)
t.pull(hauler, 1, 1, assert(t.target_at(hauler, 1, 1, "locker")))
t.tick()
assert(#t.ledger_rows("PullStarted") == 2, "healed body can pull again")

-- oxy = 75 puts consciousness at 0 while health stays 25 > 0 (not crit).
t.set_health(hauler, { oxy = 75 })
t.run_seconds(3)
assert(assert(t.body(hauler)).controllable == false, "high oxy loss keeps the hauler unconscious")
assert(#t.ledger_rows("PullEnded") == 2, "unconscious body released the tow on its life pass")

assert(
    t.target_at(hauler, 1, 1, "locker") == nil,
    "unconscious body has no live sight to target or re-grab the locker"
)

-- Heal back to full and let any old crawl cooldown expire before timing.
t.set_health(hauler, { oxy = 0, brute = 0 })
t.run_seconds(1)
assert(assert(t.body(hauler)).posture == "standing", "healed hauler is back on their feet")

-- ---- locker drag_slowdown = 0.15 s adds on top of the 0.20 s step ---
t.pull(hauler, 1, 1, assert(t.target_at(hauler, 1, 1, "locker")))
t.tick()
assert(#t.ledger_rows("PullStarted") == 3, "hauler re-grabbed the locker")

local expected_gap = clock.deadline_ticks(0.20) + clock.deadline_ticks(0.15)
local landed: { number } = {}
local last_x = t.pos(hauler)
for tick = 1, expected_gap * 6 + 2 do
    t.move(hauler, "east")
    t.tick()
    local now_x = t.pos(hauler)
    if now_x ~= last_x then
        table.insert(landed, tick)
        last_x = now_x
    end
end
assert(#landed >= 5, "hauler walked east dragging the locker, got " .. #landed .. " steps")
for index = 2, #landed do
    local gap = landed[index] - landed[index - 1]
    assert(
        gap == expected_gap,
        ("locker drag_slowdown = 0.15 s expects %d-tick cadence, got %d"):format(expected_gap, gap)
    )
end
assert(#t.script_errors() == 0, "all pull policy and drag_slowdown checks ran cleanly")
