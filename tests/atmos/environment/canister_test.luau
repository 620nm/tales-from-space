local conduit_matter = require("@helpers/conduit_matter")
local atmos_cell = require("@helpers/atmos_cell")
local vessel = require("@helpers/vessel")
-- Where the station's air comes from.
--
-- The chain is canister -> distribution run -> vent -> room, and it is
-- the ONLY chain: nothing on a station makes air. A canister is 2000 L
-- of premixed 21/79 at 45 atm (tg's canister.dm: `maximum_pressure`
-- 90 atm x `filled` 0.5), it charges the run it stands on up to one
-- atmosphere, and the vents on that run release into their rooms until
-- the rooms read one atmosphere too. Every mole a room gains came out
-- of the canister, so a canister that has been spent is spent, and a
-- long breach is expensive in a way you can read off a gauge.
--
-- Layer masks in the maps below are tg's five piping layers; 4 is
-- layer 3, the distribution run.

-- Moles in a volume at a pressure, at room temperature -- the ideal gas
-- law, so the spec can check the books rather than trust a direction.
local function moles(kpa: number, volume_m3: number)
    return kpa * 1000.0 * volume_m3 / (8.314 * 293.15)
end

local function heard(p, want)
    for _, s in ipairs(t.sounds(p)) do
        if s == want then
            return true
        end
    end
    return false
end

-- ---------------------------------------------------------------
-- One sealed room, one vent, one canister, and the run between
-- them. Breach it, weld it shut, and watch the room come back --
-- out of the canister and nowhere else.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "air supply",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base")])),
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
        'c': (composition: (substrate: Named("space"), components: [(component: "station_base")])),
        'a': (composition: (substrate: Named("space"), components: [(component: "station_base")])),
        'g': (composition: (substrate: Named("space"), components: [(component: "station_base")]), fixture: Some(Generator)),
    },
    levels: [
        (
            rows: [
                "#####",
                "#####",
                "#g.c#",
                "#####",
            ],
            items: [(2, 2, "welder")],
            conduits: [
                (x: 2, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (2, 2, "player_spawn"),
                (1, 2, "vent.layer3"), (3, 2, "connector_port"),
                (3, 2, "canister", { "blend": "canister_air", "open": true }),
                (2, 2, "apn"),
            ],
        ),
    ],
    roof: [
        ".....",
        ".....",
        ".....",
        ".....",
    ],
    // The vent, and the socket under the canister. Without the socket
    // the bottle is furniture.
    blends: {
        "canister_air": (rows: [("o2", 392.86967015394526), ("n2", 1477.93828296008)], temperature_k: 293.15, amount: per_m3),
    },

)]==],
    7
)

local p = t.join()
t.tick()

-- The room is three tiles of CELL_VOLUME_M3 each (content/capabilities.luau);
-- one raw length joins the vent's 200 L mouth to the connector's
-- zero-volume socket.
local ROOM_M3 = 3 * atmos_cell.CELL_VOLUME_M3
local CAN_M3 = 2.0

-- A full canister reads about 45 atm. That is the whole supply.
local full = assert(vessel.canister_pressure(3, 2))
assert(full ~= nil, "the canister is where the map put it")
assert(full > 4000.0, "a fresh canister is at 45 atm: " .. full)
assert(assert(conduit_matter.pressure(2, 2)) > 90.0, "and it has charged the run to one atmosphere")
assert(assert(t.room_pressure(2, 2)) > 90.0, "so the room is breathable from the start")

-- The bottle IS the conduit while it is fastened (tg's connector
-- reconciliation, portables_connector.dm:48-52): it equalizes with the
-- run once and then a settled station stops moving gas. The regulator
-- is the VENT and its one-atmosphere setpoint -- the line behind it is
-- simply the reserve, standing at whatever the bottle brought.
t.run_seconds(10)
local settled = assert(vessel.canister_pressure(3, 2))
assert(
    math.abs(assert(settled) - assert(conduit_matter.pressure(2, 2))) < 5.0,
    "bottle and run are one body of gas: "
        .. assert(settled)
        .. " / "
        .. assert(conduit_matter.pressure(2, 2))
)
assert(assert(settled) > 3500.0, "and the reserve still reads as a reserve: " .. settled)
t.run_seconds(5)
assert(
    math.abs(assert(vessel.canister_pressure(3, 2)) - settled) < 1.0,
    "a settled station does not keep draining its canister: " .. assert(vessel.canister_pressure(3, 2))
)
assert(
    math.abs(assert(t.room_pressure(2, 2)) - 101.325) < 3.0,
    "the vent holds the room at its own line, not the bottle's: " .. assert(t.room_pressure(2, 2))
)

-- Take the welder off the deck FIRST: loose things do not survive a
-- decompression, and a welder dragged into space is a welder lost.
t.click(p, 2, 2, assert(t.target_at(p, 2, 2, "welder")))
t.run_ticks(2)
t.use_self(p)
t.tick()

-- Open the hull. The room empties, and the vent fights the hole and
-- loses -- which is correct, and which is what makes breaches cost
-- something other than time.
--
-- What the breach costs is per second, and a tall cell pays more of it:
-- the hole is a CELL_VOLUME_M3 m2 face and the vent tops its
-- CELL_VOLUME_M3 m3 tile back to its line every pass (lunatic
-- matter/atmos_machines/room_devices/vent.rs, `metered`), so the canister drains that
-- many times as fast as over 1 m3 cells (331 against 110 kPa/s,
-- measured) into the same 25 kPa standoff. The hole stays open for a
-- CELL_VOLUME_M3-th of the time, which is the same gas.
assert(t.set_composition(2, 1, "bare", nil, "space"), "the deck opens to space")
t.run_seconds(10 / atmos_cell.CELL_VOLUME_M3)
assert(t.is_breached(2, 1), "the breach opened the room")
local emptied = assert(t.room_pressure(2, 2))
-- It does not reach hard vacuum: the vent is feeding it the whole
-- time, off a line the bottle equalized to forty atmospheres, and what
-- the line sends into the room goes straight out the hole. The
-- standoff sits well below breathable and well above vacuum -- about
-- 25 kPa on this tile, beside the vent, from the first second on
-- (measured on 3 m3 cells) -- and it is exactly the cost of leaving a
-- breach open.
assert(assert(emptied) < 80.0, "the room emptied: " .. emptied)
assert(assert(emptied) > 10.0, "into a standoff, not a vacuum: " .. emptied)

-- Weld it shut. Now it is a sealed vacuum with a live vent over a
-- charged run.
t.click_tile(p, 2, 1)
t.run_seconds(4.5)
assert(not t.is_breached(2, 1), "welded shut")

local room_before = assert(t.room_pressure(2, 2))
local can_before = assert(vessel.canister_pressure(3, 2))
t.run_seconds(60)
local room_after = assert(t.room_pressure(2, 2))
local can_after = assert(vessel.canister_pressure(3, 2))

assert(assert(room_after) > 90.0, "the vent brought the room back up: " .. room_after)
assert(assert(can_after) < assert(can_before), "and the canister is what paid: " .. can_after)

-- The books balance: what the room gained, the canister lost. (Not to
-- the mole -- the run itself holds some of it, and the room is sampled
-- at one tile -- but to the same order, which is the difference between
-- plumbing and a magic trick.)
local gained = moles(assert(room_after) - room_before, ROOM_M3)
local spent = moles(assert(can_before) - can_after, CAN_M3)
assert(gained > 100.0, "the room gained a real amount: " .. gained)
assert(
    spent > gained * 0.7 and spent < gained * 1.5,
    "the room's gain came out of the canister: gained "
        .. gained
        .. " mol, canister spent "
        .. spent
        .. " mol"
)

-- And you can hear it. A canister that starts feeding hisses once.
assert(heard(p, "hiss"), "the room heard the valve open")

-- The gauge has moved off full, which is the point of a gauge.
assert(assert(can_after) < full, "the reading dropped: " .. assert(full) .. " -> " .. can_after)

-- ---------------------------------------------------------------
-- Air is finite, and this is what that means.
--
-- A sealed room with a vent, and a scrap of deck hanging in open
-- space at the other end of the same distribution run, carrying the
-- station's only canister and a second vent. That vent releases into
-- vacuum forever, so the canister empties into space -- nobody
-- notices until somebody needs air.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "spent",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (substrate: Named("space"), components: [(component: "station_base")])),
        '#': (composition: (substrate: Named("space"), components: [(component: "station_base"), (component: "wall")])),
        'c': (composition: (substrate: Named("space"), components: [(component: "station_base")])),
        'a': (composition: (substrate: Named("space"), components: [(component: "station_base")])),
        'g': (composition: (substrate: Named("space"), components: [(component: "station_base")]), fixture: Some(Generator)),
        '_': (composition: ()),
    },
    levels: [
        (
            rows: [
                "#####                   ",
                "#...#                   ",
                "#.a.#..............a..c ",
                "#..g#                   ",
                "#####                   ",
            ],
            items: [(2, 2, "welder")],
            conduits: [
                (x: 2, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 7, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 8, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 9, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 10, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 11, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 12, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 13, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 14, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 15, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 16, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 17, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 18, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 21, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 11, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 12, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 12, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 13, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 13, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 14, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 14, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 15, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 15, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 16, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 16, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 17, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 17, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 18, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 18, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 19, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 19, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 20, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 20, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 21, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 21, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 22, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 22, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 3, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (2, 2, "player_spawn"),
                (1, 2, "vent.layer3"),
                (20, 2, "passive_vent"),
                (22, 2, "connector_port"),
                (22, 2, "canister", { "blend": "canister_air", "open": true }),
                (2, 2, "apn"),
                (19, 2, "apn"),
            ],
        ),
    ],
    roof: [
        ".....___________________",
        ".....___________________",
        "......................._",
        ".....___________________",
        ".....___________________",
    ],
    blends: {
        "canister_air": (rows: [("o2", 392.86967015394526), ("n2", 1477.93828296008)], temperature_k: 293.15, amount: per_m3),
    },

)]==],
    7
)

local q = t.join()
t.tick()
assert(assert(vessel.canister_pressure(22, 2)) > 4000.0, "the second canister starts full too")
assert(assert(t.room_pressure(2, 2)) > 90.0, "and the crew room starts breathable")

-- Tear the deck open under the strip. (The station is handed over
-- SETTLED, so a hole has to actually happen for anything to move --
-- a mapper cannot author a room mid-decompression.) From here the
-- second vent is releasing into a vacuum that never fills, so the
-- canister empties itself into space one lungful per pass.
assert(t.set_composition(10, 2, "bare", nil, "space"), "the deck opens to space")
t.run_seconds(300)
local left = assert(vessel.canister_pressure(22, 2))
assert(assert(left) < 100.0, "the canister blew itself empty: " .. left)
assert(assert(conduit_matter.pressure(21, 2)) < 10.0, "and the bottle's outlet run is dead with it")

-- The crew room never noticed: it was already at one atmosphere, so
-- its vent had no reason to run.
assert(assert(t.room_pressure(2, 2)) > 80.0, "the sealed room is still fine")

-- Until it isn't. Breach it, weld it shut, and give the vent every
-- chance: it is a fan over a dead line, and a fan moves no air it was
-- not handed.
t.click(q, 2, 2, assert(t.target_at(q, 2, 2, "welder")))
t.run_ticks(2)
t.use_self(q)
t.tick()
assert(t.set_composition(2, 1, "bare", nil, "space"), "the deck opens to space")
t.run_seconds(8)
assert(t.is_breached(2, 1), "the crew room opened")
t.click_tile(q, 2, 1)
t.run_seconds(4.5)
assert(not t.is_breached(2, 1), "and was welded shut again")

local sealed = assert(t.room_pressure(2, 3))
assert(assert(sealed) < 45.0, "sealed at a fraction of an atmosphere: " .. sealed)
t.run_seconds(60)
local later = assert(t.room_pressure(2, 3))
assert(
    assert(later) < assert(sealed) + 5.0,
    "an empty canister repressurizes nothing: " .. assert(sealed) .. " -> " .. later
)

-- ---------------------------------------------------------------
-- A canister is PORTABLE, and the PORT is the plumbing.
--
-- tg's portable atmos devices (portable/portable_atmospherics.dm)
-- start unanchored and fasten to a `portables_connector` -- a pipe
-- fitting that must itself be wrenched onto a run before it will host
-- anything. So there are two things here, not one: laying the socket
-- is slow work with a progress bar, and putting a bottle on the socket
-- takes no time at all (tg's `wrench_act` has no do_after in it).
--
-- A canister on a bare distribution main is standing on plumbing with
-- no way into it. That is the whole correction: pipe is not a port.
--
-- The room below is sealed and already at one atmosphere, which makes
-- the reading unambiguous: a canister that is feeding anything is
-- feeding the RUN, because the room has no demand. The run's far end
-- is a vent over open space, so as long as the canister is on a port
-- it is pouring its air into the void and the gauge falls.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "portable",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '_': (composition: (components: [(component: "station_base")])),
        'c': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        '~': (composition: ()),
    },
    levels: [
        (
            rows: [
                "######### ",
                "#.c.....#_",
                "#a.....g# ",
                "######### ",
            ],
            items: [(1, 2, "wrench")],
            // The run reaches the vent by going AROUND (3, 1): that tile is
            // bare deck with nothing under it, so the canister can be stood
            // somewhere unplumbed without the net being cut in two.
            conduits: [
                (x: 1, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 2, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 7, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 8, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 1, "player_spawn"),
                (1, 1, "connector_port"),
                (2, 1, "connector_port"),
                (5, 1, "connector_port"),
                (9, 1, "vent.layer3"),
                (2, 1, "canister", { "blend": "canister_air", "open": true }),
                (1, 2, "apn"),
            ],
        ),
    ],
    roof: [
        ".........~",
        "..........",
        ".........~",
        ".........~",
    ],
    // Three sockets beside the run, plus the vent on the scrap of deck
    // outside. (4, 1) is deliberately NOT a socket: it is charged main
    // with nowhere to plug in.
    blends: {
        "canister_air": (rows: [("o2", 392.86967015394526), ("n2", 1477.93828296008)], temperature_k: 293.15, amount: per_m3),
    },

)]==],
    7
)

local w = t.join()
t.tick()
t.click(w, 1, 2, assert(t.target_at(w, 1, 2, "wrench"))) -- the wrench
t.run_ticks(2)

-- Fastened to the port it was mapped on: it is feeding the leak, and
-- you can watch it happen on the gauge.
local before = assert(vessel.canister_pressure(2, 1))
assert(before ~= nil, "the canister is where the map put it")
t.run_seconds(10)
local fastened = assert(vessel.canister_pressure(2, 1))
assert(
    assert(fastened) < before - 100.0,
    "a fastened canister feeds the run: " .. assert(before) .. " -> " .. fastened
)

-- Laying plumbing is slow. The player is standing on a port of their
-- own at (1, 1); a wrench takes two seconds to break it out of the run
-- and hand it back as a fitting, which is the contrast the next step is
-- about. (The round trip itself is fittings_test.luau's business.)
t.click(w, 1, 1, assert(t.target_at(w, 1, 1, "connector_port")))
t.run_ticks(1)
assert(
    not t.ledger_has("StructureStep", "connector_port", "gone"),
    "one tick in, the port is still bolted down"
)
t.run_seconds(2.5)
assert(t.ledger_has("StructureStep", "connector_port", "gone"), "and two seconds in, it is up")
assert(#t.items_at(1, 1) == 1, "and it is lying on the deck as a fitting")

-- The lamps under the gauge are a READING -- the band the bottle is at
-- (tg's `get_pressure_state`), painted by the sim rather than named by
-- this file. Fastening is a different fact about the same bottle, and
-- the two must not collide: the wrench used to blank the LED until the
-- next atmos pass, which is half a second of a canister with no reading
-- on it, every time an engineer touched one.
local bottle = assert(t.target_at(w, 2, 1))
local function lit(who: SpecObservedTarget?, when: string): ()
    local drawn = t.layers(w, who)
    local lights, band = false, false
    for _, layer in ipairs(drawn) do
        if layer == "canister_lights" then
            lights = true
        end
        if string.sub(layer, 1, 10) == "canister_g" then
            band = true
        end
    end
    assert(lights and band, when .. ": " .. table.concat(drawn, ", "))
end

lit(bottle, "bolted to the port, it reads")

-- Unfastening a canister takes NO time. One tick, one ratchet, off.
t.click(w, 2, 1, bottle)
t.run_ticks(1)
assert(
    t.ledger_has("StructureStep", "canister", "displaced"),
    "the canister comes off the port instantly"
)
lit(bottle, "and in the very tick it comes off, it still reads")

-- Read the gauge the moment it is off. The run it left holds a full
-- forty-atmosphere charge now (the bottle equalized with it while
-- fastened), so give the hole longer to swallow it.
local off = assert(vessel.canister_pressure(2, 1))
t.run_seconds(30)
local loose = assert(vessel.canister_pressure(2, 1))
assert(
    math.abs(assert(loose) - off) < 1.0,
    "off the port, it feeds nothing: " .. assert(off) .. " -> " .. loose
)
assert(
    assert(conduit_matter.pressure(2, 2)) < 20.0,
    "and the adjacent run it left is emptying into space: " .. assert(conduit_matter.pressure(2, 2))
)

-- Loose means loose. Walk into it and it gives way (see
-- movement.rs::shove -- tg would have you PULL it), and the tile it
-- lands on has nothing under the floor.
t.move(w, "east")
t.run_ticks(3)
assert(vessel.canister_pressure(2, 1) == nil, "it is not where it was")
assert(vessel.canister_pressure(3, 1) ~= nil, "it is one tile east")
assert(t.ledger_has("StructureStep", "canister", "pushed"), "and the shove is on the record")

-- No pipe, no port, nothing to fasten to. tg says "Nothing happens.";
-- we say which rule stopped it, because a dropped click is worse than
-- a refusal.
local function refused_with(line)
    for _, m in ipairs(t.messages(w)) do
        if m == line then
            return true
        end
    end
    return false
end

local _ = t.messages(w)
t.click(w, 3, 1, assert(t.target_at(w, 3, 1)))
t.run_ticks(2)
assert(
    refused_with("There is nothing here to fasten it to."),
    "the refusal named the rule on bare deck"
)
assert(
    not t.ledger_has("StructureStep", "canister", "anchored"),
    "nothing was fastened to bare deck"
)

-- And the correction itself: one tile further east is charged
-- distribution main, and it is still not a port. The pipe is right
-- there under the canister and the wrench does nothing.
t.move(w, "east")
t.run_ticks(3)
assert(vessel.canister_pressure(4, 1) ~= nil, "it is over the run now")
assert(conduit_matter.pressure(4, 1) ~= nil, "on live pipe, at that")
local _ = t.messages(w)
t.click(w, 4, 1, assert(t.target_at(w, 4, 1)))
t.run_ticks(2)
assert(refused_with("There is nothing here to fasten it to."), "a bare run is not a socket")
assert(not t.ledger_has("StructureStep", "canister", "anchored"), "and nothing was fastened to it")

-- Shove it one further, onto a real port, and the wrench takes --
-- instantly, again.
t.move(w, "east")
t.run_ticks(3)
assert(vessel.canister_pressure(5, 1) ~= nil, "it is on the second port")
local moved = assert(vessel.canister_pressure(5, 1))
t.click(w, 5, 1, assert(t.target_at(w, 5, 1)))
t.run_ticks(1)
assert(
    t.ledger_has("StructureStep", "canister", "anchored"),
    "fastened to the port it was shoved onto"
)
lit(t.target_at(w, 5, 1), "and the tick it goes back on a port it reads too")

t.run_seconds(10)
local rejoined = assert(vessel.canister_pressure(5, 1))
assert(
    assert(rejoined) < assert(moved) - 100.0,
    "and it is feeding the loop from its new tile: " .. assert(moved) .. " -> " .. rejoined
)

-- ---------------------------------------------------------------
-- A bottle is pushed ACROSS the atmospherics kit, not around it.
--
-- Josh's ruling (2026-08-16). An injector, a scrubber, a vent, a meter
-- and a connector all lie flat in the deck plates: nothing about them
-- is dense, and a crewman walks over one without breaking stride. So
-- one cannot be what stops the bottle that crewman is pushing. The
-- shove's landing rule is density plus "never onto a mob"
-- (movement.rs::shove_blocked), which is the same test the walker
-- himself passed one tile earlier.
--
-- The situation below is the one that was reported: two sockets with an
-- injector standing between them, and a canister that has to get from
-- the first to the second.
-- ---------------------------------------------------------------
t.world(
    [==[(
    name: "across the kit",
    environment: (gravity_m_s2: Exact(9.80665)),
    legend: {
        ' ': (composition: (substrate: Named("space"))),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'v': (composition: (components: [(component: "station_base")])),
        'c': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        '_': (composition: ()),
    },
    levels: [
        (
            rows: [
                "######### ",
                "#ac.....#v",
                "#......g# ",
                "######### ",
            ],
            items: [(1, 1, "wrench")],
            // One run along the second row, out under the east wall to the
            // vent hanging over open space -- so anything in the line goes
            // straight off the station and the gauge is a proof.
            conduits: [
                (x: 2, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 3, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 4, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 5, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 2, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 6, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 7, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 8, y: 1, conduit: "pipe", channel: "l3", kind: "standard", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 8, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 9, y: 1, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
            ],
            structures: [
                (1, 1, "player_spawn"),
                (2, 1, "connector_port"),
                (4, 1, "connector_port"),
                (3, 1, "air_injector"),
                (9, 1, "vent.layer3"),
                (2, 1, "canister", { "blend": "canister_air", "open": true }),
                (1, 1, "apn"),
            ],
        ),
    ],
    roof: [
        "........._",
        "..........",
        "........._",
        "........._",
    ],
    // Two sockets, the injector standing between them, and the vent
    // (a structure since the constructible-vents cutover) hanging
    // over open space at the end of the line.
    blends: {
        "canister_air": (rows: [("o2", 392.86967015394526), ("n2", 1477.93828296008)], temperature_k: 293.15, amount: per_m3),
    },

)]==],
    7
)

local v = t.join()
t.tick()
t.click(v, 1, 1, assert(t.target_at(v, 1, 1, "wrench")))
t.run_ticks(2)
assert(t.hands(v).held == "wrench", "wrench in hand")

assert(t.target_at(v, 3, 1, "air_injector") ~= nil, "the injector stands between the two sockets")
local supply = assert(vessel.canister_pressure(2, 1))
t.run_seconds(10)
assert(
    assert(vessel.canister_pressure(2, 1)) < assert(supply) - 100.0,
    "the bottle opens the shift plumbed into the first socket: "
        .. assert(vessel.canister_pressure(2, 1))
)

-- Off the socket, instantly, and now nothing holds it down.
t.click(v, 2, 1, assert(t.target_at(v, 2, 1, "canister")))
t.run_ticks(1)
assert(t.ledger_has("StructureStep", "canister", "displaced"), "unfastened")

-- THE SHOVE THAT WAS REFUSED. The injector's tile is a legal landing:
-- it is not dense, and nobody is standing on it.
t.move(v, "east")
t.run_ticks(5)
assert(vessel.canister_pressure(3, 1) ~= nil, "the bottle went onto the injector's own tile")
assert(vessel.canister_pressure(2, 1) == nil, "and left the one it was on")
assert(
    t.target_at(v, 3, 1, "air_injector") ~= nil,
    "with the injector still there underneath it, untouched"
)

-- And straight on across, onto the second socket.
t.move(v, "east")
t.run_ticks(5)
assert(vessel.canister_pressure(4, 1) ~= nil, "one more shove puts it on the far socket")
assert(#t.ledger_rows("structure_step") > 0, "and both shoves are on the record")

t.click(v, 4, 1, assert(t.target_at(v, 4, 1, "canister")))
t.run_ticks(1)
assert(
    t.ledger_has("StructureStep", "canister", "anchored"),
    "fastened to the socket on the far side"
)

local landed = assert(vessel.canister_pressure(4, 1))
t.run_seconds(10)
assert(
    assert(vessel.canister_pressure(4, 1)) < assert(landed) - 100.0,
    "and feeding the run again from there: "
        .. assert(landed)
        .. " -> "
        .. assert(vessel.canister_pressure(4, 1))
)
