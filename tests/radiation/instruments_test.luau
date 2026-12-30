-- Radiation instruments spec (P136.17):
--   1. Handheld Geiger counter: OFF is silent and blind (no AudioTickerDocument,
--      refuses scans); ON emits an AudioTickerDocument whose click rate doubles
--      strictly when source power doubles; scanning a contaminated person
--      reports both dose rate and surface film (`radium`); holder self-contamination
--      registers on the carried counter.
--   2. Wearable shift dose badge: equips onto `id` slot, accumulates `total_sv`
--      and `total_gy`, darkens `idle -> warn -> exposed` on threshold crossings,
--      reports shift total on examine/self-use, and resets via `alt_primary`.
--   3. Wall radiation alarm: fires once per hazard threshold crossing (sound +
--      threshold ledger row), updates sprite state (`normal -> warning -> hazard`),
--      stays silent across steady passes, and closes a linked `lead_shutter`.

type TickerPayload = {
    rate_hz: number,
    cadence: string,
    continuous_above_hz: number?,
}

type TickerSetBody = {
    key: number,
    value: TickerPayload,
}

type TickerFrame = {
    kind: string,
    op: string,
    value: unknown,
}

local function last_ticker_set(frames: { SpecJsonValue }): TickerPayload?
    local found: TickerPayload? = nil
    for _, raw in frames do
        local frame = raw :: TickerFrame
        if frame.op == "set" and type(frame.value) == "table" then
            local body = frame.value :: TickerSetBody
            if type(body.value) == "table" then
                found = body.value
            end
        end
    end
    return found
end

local function has_ticker_op(frames: { SpecJsonValue }, op: string): boolean
    for _, raw in frames do
        local frame = raw :: TickerFrame
        if frame.op == op then
            return true
        end
    end
    return false
end

local function has_message(messages: { string }, needle: string): boolean
    for _, line in messages do
        if string.find(line, needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function has_examine_line(sheet: SpecExamine?, needle: string): boolean
    if sheet == nil then
        return false
    end
    for _, line in sheet.lines do
        if string.find(tostring(line), needle, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function count_sound(sounds: { string }, wanted: string): number
    local total = 0
    for _, name in sounds do
        if name == wanted then
            total += 1
        end
    end
    return total
end

-- ---------------------------------------------------------------------------
-- 1. HANDHELD GEIGER COUNTER: OFF = SILENT & BLIND, 2X SOURCE = 2X CLICKS/S,
--    CONTAMINATED TARGET FILM SCAN, AND SELF-CONTAMINATION DETECTION.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "geiger bench",
    needs: ["gravity"],
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    blends: {
        "radium_spill": (
            rows: [
                ("o2", 26.1914),
                ("n2", 98.5295),
                ("radium:solid", 0.004),
            ],
            temperature_k: 293.15,
            amount: total,
        ),
    },
    levels: [
        (
            rows: [
                "########",
                "#......#",
                "#......#",
                "#......#",
                "########",
            ],
            structures: [
                (3, 2, "player_spawn"),
                (4, 2, "player_spawn"),
            ],
            painted: [
                (5, 2, "radium_spill"),
            ],
        ),
    ],
    roof: [
        "........",
        "........",
        "........",
        "........",
        "........",
    ],
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local scanner = t.join()
local victim = t.join()
t.run_ticks(2)

local geiger_id = t.give(scanner, "geiger_counter")
t.run_ticks(2)

-- Start wire capture after spawn.
t.received(scanner)
t.messages(scanner)

-- While OFF: counter stays silent and blind even beside a strong gamma source.
local source_refusal = t.radiation_set_source({ x = 1, y = 2 }, { gamma = 10.0 })
assert(source_refusal == nil, "setting 10 W gamma source failed: " .. tostring(source_refusal))
t.run_seconds(1.5)

local off_frames = t.received(scanner, "AudioTickerDocument")
assert(#off_frames == 0, "OFF Geiger counter must emit zero AudioTickerDocument frames")

local victim_x, victim_y = t.pos(victim)
local victim_target = t.body_target(scanner, victim)
t.click(scanner, victim_x, victim_y, victim_target)
t.run_ticks(2)
local off_msgs = t.messages(scanner)
assert(
    has_message(off_msgs, "Switch the Geiger counter on first."),
    "OFF Geiger counter refuses target scan"
)
assert(
    not has_message(off_msgs, "Geiger scan"),
    "OFF Geiger counter must never disclose a scan reading"
)

-- Toggle ON: AudioTickerDocument starts immediately at a rate matching 10 W gamma.
t.use_self(scanner)
t.run_seconds(0.2)
local on_frames = t.received(scanner, "AudioTickerDocument")
local first_ticker = assert(
    last_ticker_set(on_frames),
    "ON Geiger counter must publish an AudioTickerDocument set frame"
)
assert(first_ticker.cadence == "Random", "Geiger counter ticker must use Poisson random cadence")
assert(first_ticker.rate_hz > 0.0, "Geiger counter must click above zero near 10 W gamma")
local rate_1x = first_ticker.rate_hz

-- Double the source power (10 W -> 20 W) and verify click rate doubles strictly.
-- Wait past the 0.5 s poll cadence and radiation pass cadence.
local clear_spill_ok = t.radiation_set_source({ x = 1, y = 2 }, { gamma = 20.0 })
assert(clear_spill_ok == nil, "setting 20 W gamma source failed: " .. tostring(clear_spill_ok))
t.run_seconds(1.5)
local doubled_frames = t.received(scanner, "AudioTickerDocument")
local second_ticker = assert(
    last_ticker_set(doubled_frames),
    "doubling source power must update AudioTickerDocument rate_hz"
)
local ratio = second_ticker.rate_hz / rate_1x
-- Small radium spill on tile (5, 2) contributes < 0.1% of the 10-20 W gamma field.
assert(
    math.abs(ratio - 2.0) < 0.05,
    "Geiger clicks/s must double when source doubles: 1x="
        .. tostring(rate_1x)
        .. ", 2x="
        .. tostring(second_ticker.rate_hz)
        .. ", ratio="
        .. tostring(ratio)
)

-- Toggle OFF again: ticker clears and stays silent under a 100 W source.
t.use_self(scanner)
t.run_ticks(2)
local stop_frames = t.received(scanner, "AudioTickerDocument")
assert(has_ticker_op(stop_frames, "clear"), "turning Geiger counter OFF must clear its ticker")
assert(t.radiation_set_source({ x = 1, y = 2 }, { gamma = 100.0 }) == nil)
t.run_seconds(1.5)
assert(
    #t.received(scanner, "AudioTickerDocument") == 0,
    "switched-OFF Geiger counter stays silent under 100 W gamma"
)

-- Clear the external gamma source; contaminate victim by stepping onto the radium spill.
assert(t.radiation_set_source({ x = 1, y = 2 }, { gamma = 0.0 }) == nil)
t.move(victim, "east")
t.run_seconds(0.6)
t.move(victim, "west")
t.run_seconds(0.6)

-- Turn Geiger counter ON and scan the contaminated victim.
t.use_self(scanner)
t.run_ticks(2)
t.messages(scanner)
local vx2, vy2 = t.pos(victim)
local contaminated_target = t.body_target(scanner, victim)
t.click(scanner, vx2, vy2, contaminated_target)
t.run_ticks(2)
local scan_msgs = t.messages(scanner)
assert(
    has_message(scan_msgs, "Geiger scan of"),
    "Geiger scan reports subject dose rate"
)
assert(
    has_message(scan_msgs, "Surface contamination on") and has_message(scan_msgs, "radium"),
    "Geiger scan reports radium surface film contamination"
)

-- Self-contamination: stepping onto the radium spill with no external source
-- makes the carried Geiger counter hear its own holder's contamination.
t.move(victim, "south")
t.run_seconds(0.6)
t.move(scanner, "east")
t.run_seconds(0.4)
t.move(scanner, "east")
t.run_seconds(1.2)
local self_state = t.field(geiger_id, "lunatic/tfs:geiger_state") :: { on: boolean, rate_hz: number }
assert(
    type(self_state) == "table" and self_state.on and self_state.rate_hz > 0.0,
    "Geiger counter hears its own contaminated holder (physically right)"
)
assert(#t.script_errors() == 0, "Geiger bench finishes with zero script errors")

-- ---------------------------------------------------------------------------
-- 2. WEARABLE SHIFT DOSE BADGE: ACCUMULATES TOTAL, DARKENS ON THRESHOLDS,
--    REPORTS ON EXAMINE/SELF-USE, AND RESETS VIA ALT-CLICK.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "dose badge bench",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "######",
                "#....#",
                "######",
            ],
            structures: [(3, 1, "player_spawn")],
        ),
    ],
    roof: [
        "......",
        "......",
        "......",
    ],
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local wearer = t.join()
t.run_ticks(2)

local badge_id = t.give(wearer, "dose_badge")
t.run_ticks(1)
t.equip(wearer)
t.run_ticks(2)
assert(t.worn(wearer).id == "dose_badge", "dose badge equips onto the id slot")
-- Drop the swapped id_engineering so the active hand is empty before unequipping.
t.drop(wearer)
t.run_ticks(1)

local badge_read_0 = assert(t.radiation_read(badge_id), "dose badge radiation reading exists")
assert((badge_read_0.total_sv or 0.0) == 0.0, "fresh dose badge starts at 0 Sv")

-- 100 W gamma at 2 m gives ~6.115e-3 Sv/s:
--   1.0 s pass -> ~6.1 mSv (>= 5 mSv warn, < 50 mSv exposed)
--   9.0 s more -> ~61.2 mSv (>= 50 mSv exposed)
assert(t.radiation_set_source({ x = 1, y = 1 }, { gamma = 100.0 }) == nil)
t.radiation_step_pass(1.0)
t.run_ticks(2)

local badge_read_1 = assert(t.radiation_read(badge_id), "dose badge reading after 1 s")
assert(
    (badge_read_1.total_sv or 0.0) >= 0.005 and (badge_read_1.total_sv or 0.0) < 0.05,
    "1 s near 100 W gamma puts badge in warn band, got " .. tostring(badge_read_1.total_sv)
)
assert(
    (badge_read_1.total_gy or 0.0) > 0.0,
    "dose badge tracks cumulative total_gy alongside total_sv"
)
assert(
    has_examine_line(t.examine_worn(wearer, "id"), "elevated shift exposure"),
    "examining worn badge after 5 mSv reports amber warn state"
)

t.radiation_step_pass(9.0)
t.run_ticks(2)

local badge_read_2 = assert(t.radiation_read(badge_id), "dose badge reading after 10 s")
assert(
    (badge_read_2.total_sv or 0.0) >= 0.05,
    "10 s near 100 W gamma pushes badge past 50 mSv exposed threshold"
)
assert(
    has_examine_line(t.examine_worn(wearer, "id"), "shift limit exceeded"),
    "examining worn badge after 50 mSv reports red exposed state"
)

-- Self-use on held badge reports shift total; alt_primary on worn badge resets it.
t.unequip(wearer, "id")
t.run_ticks(1)
t.messages(wearer)
t.use_self(wearer)
t.run_ticks(2)
assert(
    has_message(t.messages(wearer), "Dose badge shift total:"),
    "self-use reports dose badge cumulative shift total"
)
t.equip(wearer)
t.run_ticks(1)

local ID_SLOT: SpecItemSite =
    { Seat = { owner = { root = "Body", path = {} }, seat = "id", at = { Index = 0 } } }
t.use_item_site(wearer, ID_SLOT, "alt_primary")
t.run_ticks(2)
local badge_after_reset = assert(t.radiation_read(badge_id), "dose badge reading after reset")
assert(
    (badge_after_reset.total_sv or 0.0) == 0.0 and (badge_after_reset.total_gy or 0.0) == 0.0,
    "alt_primary resets dose badge cumulative totals to zero"
)
assert(
    has_message(t.messages(wearer), "reset the dose badge"),
    "reset confirms zeroing to wearer"
)
assert(#t.script_errors() == 0, "dose badge bench finishes with zero script errors")

-- ---------------------------------------------------------------------------
-- 3. WALL RADIATION ALARM: FIRES ONCE PER CROSSING, PLAYS `radiation_alarm`,
--    UPDATES SPRITE STATE, AND CLOSES A LINKED `lead_shutter`.
-- ---------------------------------------------------------------------------
t.world(
    [==[(
    name: "radiation alarm interlock",
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        'G': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
    },
    levels: [
        (
            rows: [
                "##########",
                "#........#",
                "#G.o.....#",
                "##########",
            ],
            structures: [
                (6, 1, "player_spawn"),
                (2, 2, "apn"),
                (4, 2, "access_point", { "device_link_1": "network_card", "mount": "south" }),
                (5, 1, "radiation_alarm", { "mount": "north" }),
                (7, 1, "lead_shutter", { "open": true }),
            ],
            links: [
                (4, 2, 5, 1),
                (4, 2, 7, 1),
            ],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 4, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 5, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 6, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 7, y: 1, conduit: "power", channel: "l1", kind: "cable", facing: 15),
            ],
        ),
    ],
    roof: [
        "..........",
        "..........",
        "..........",
        "..........",
    ],
)]==],
    0,
    "free_build"
)
t.set_round_flag("lunatic/tfs:breathing", false)

local listener = t.join()
t.run_seconds(1.0)

local ALARM_X, ALARM_Y = 5, 1
local SHUTTER_X, SHUTTER_Y = 7, 1

local shutter_before = assert(t.door_at(SHUTTER_X, SHUTTER_Y), "lead shutter occupies its tile")
assert(shutter_before.powered, "lead shutter has power")
assert(shutter_before.open, "lead shutter starts open")

local alarm_before = assert(t.structure_at(ALARM_X, ALARM_Y), "radiation alarm occupies its tile")
assert(alarm_before.state == "normal", "radiation alarm starts armed in normal state")

-- Drain opening sounds.
t.sounds(listener)

-- Step 1: moderate source (~3.06e-5 Sv/s at 2 m) enters warning state without tripping hazard.
assert(t.radiation_set_source({ x = 3, y = 1 }, { gamma = 0.5 }) == nil)
t.radiation_step_pass(1.0)
t.run_ticks(2)

local alarm_warn = assert(t.structure_at(ALARM_X, ALARM_Y))
assert(alarm_warn.state == "warning", "moderate radiation switches alarm to warning state")
assert(count_sound(t.sounds(listener), "radiation_alarm") == 0, "warning alone does not trip hazard siren")
assert(assert(t.door_at(SHUTTER_X, SHUTTER_Y)).open, "warning alone leaves linked shutter open")

-- Step 2: hazardous source (~6.11e-3 Sv/s at 2 m >= 1e-3 Sv/s) trips alarm once and closes shutter.
assert(t.radiation_set_source({ x = 3, y = 1 }, { gamma = 100.0 }) == nil)
t.radiation_step_pass(1.0)
t.run_seconds(2.0)

local alarm_hazard = assert(t.structure_at(ALARM_X, ALARM_Y))
assert(alarm_hazard.state == "hazard", "hazardous radiation switches alarm to hazard state")
assert(
    count_sound(t.sounds(listener), "radiation_alarm") == 1,
    "radiation alarm sounds exactly once on hazard crossing"
)

local shutter_after = assert(t.door_at(SHUTTER_X, SHUTTER_Y))
assert(
    not shutter_after.open and not shutter_after.moving,
    "linked lead shutter closes automatically when radiation alarm crosses hazard"
)

-- Step 3: steady hazardous passes must NOT re-trigger sound or trip count.
for _ = 1, 3 do
    t.radiation_step_pass(1.0)
end
t.run_seconds(1.0)
assert(
    count_sound(t.sounds(listener), "radiation_alarm") == 0,
    "steady hazardous radiation does not re-fire alarm siren"
)

local alarm_state = t.field(alarm_before.entity, "lunatic/tfs:radiation_alarm_state") :: { trips: number }
assert(alarm_state.trips == 1, "radiation alarm records exactly one hazard trip per crossing")

local hazard_above = 0
for _, row in t.ledger_rows("radiation_threshold_crossed") do
    if row.threshold == "hazard" and row.crossed == "above" then
        hazard_above += 1
    end
end
assert(hazard_above == 1, "ledger records exactly one hazard-above threshold crossing")

-- Step 4: clearing the source drops the alarm cleanly back to normal.
assert(t.radiation_set_source({ x = 3, y = 1 }, { gamma = 0.0 }) == nil)
t.radiation_step_pass(1.0)
t.run_ticks(2)
assert(
    assert(t.structure_at(ALARM_X, ALARM_Y)).state == "normal",
    "clearing the source returns radiation alarm to normal state"
)
assert(#t.script_errors() == 0, "radiation alarm interlock finishes with zero script errors")
