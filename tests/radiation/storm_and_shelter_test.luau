-- Radiation storm, multi-level roof attenuation, shelter tag protection, and
-- radioactive nebula region spec (P136.22 / AC 5):
--   1. Multi-level sky attenuation + shelter tag: under `"radiation_storm"`,
--      open sky > 1 roof (`roof_membrane`) > 1 deck down > 2 decks down > 0,
--      roof stops beta completely, and an unroofed `"radiation_shelter"` reads
--      exact 0 Sv/s regardless of overhead roof mass.
--   2. Full storm cycle (`lunatic/tfs:radiation_storm_cycle`): warning updates
--      `status_display` signs (`RADIATION STORM` / `SEEK SHELTER`) and notifies
--      crew; onset updates signs (`STORM IN PROGRESS`); all-clear blanks signs
--      and clears sky radiation; a crewmember who walks into `"radiation_shelter"`
--      during warning finishes with 0 Sv while an exposed crewmember accrues
--      severe ARS (`burden_sv >= 1.0`).
--   3. `"radioactive_nebula"` space environment delivers persistent external
--      gamma + fast-neutron sky radiation attenuated across roofs and decks
--      (`open_sky > one_roof > one_deck_down > two_decks_down > 0`) while
--      honoring `"radiation_shelter"` at 0 Sv/s.
--   4. A long hall finishes interrupted notices, survives a restart during
--      all-clear and keeps a crew member's newer message until the next storm.
--   5. A restart on a map with a shared stem ignores the old deadline and
--      restores the original baseline.

local ui_controls = require("@helpers/ui_controls")

local THREE_LEVEL_SKY_MAP = [==[(
    name: "radiation storm multi-level shelter bench",
    legend: {
        ' ': (composition: ()),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'R': (composition: (components: [(component: "roof_membrane")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            rows: [
                "#######",
                "#.....#",
                "#######",
            ],
        ),
        (
            rows: [
                "#######",
                "#.....#",
                "#######",
            ],
        ),
        (
            tagged_areas: [
                (key: "storm_shelter", name: (key: "lunatic/tfs:area.radiation_shelter.name"), spans: [(y: 1, x0: 4, x1: 4)], tags: ["radiation_shelter"]),
            ],
            rows: [
                "#######",
                "#.....#",
                "#######",
            ],
            structures: [
                (1, 1, "player_spawn"),
            ],
        ),
    ],
    roof: [
        "       ",
        "  R    ",
        "       ",
    ],
)]==]

local function cycle_map(last_x: number, second_spawn_x: number): string
    local signs: { string } = {}
    for x = 6, last_x do
        signs[#signs + 1] = '(' .. x .. ', 1, "status_display", { "mount": "north" }),'
    end
    local wall = string.rep("#", last_x + 2)
    local aisle = "#" .. string.rep(".", last_x) .. "#"
    return string.format([==[(
    name: "radiation storm shelter cycle bench",
    needs: ["gravity"],
    environment: (kind: Exact(terrestrial), surface_temperature_k: Exact(293.15)),
    legend: {
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
    },
    levels: [
        (
            tagged_areas: [
                (key: "storm_shelter", name: (key: "lunatic/tfs:area.radiation_shelter.name"), spans: [(y: 1, x0: 4, x1: 5)], tags: ["radiation_shelter"]),
            ],
            rows: [
                "%s",
                "%s",
                "%s",
                "%s",
            ],
            structures: [
                (2, 1, "player_spawn"),
                (%d, 2, "player_spawn"),
                (3, 1, "status_display", { "mount": "north" }),
                %s
            ],
        ),
    ],
)]==], wall, aisle, aisle, wall, second_spawn_x, table.concat(signs, "\n"))
end

local function assert_hall_signs(last_x: number, line2: string?): ()
    local line1 = if line2 then "RADIATION STORM" else nil
    for x = 6, last_x do
        local display = assert(t.structure_at(x, 1), "hall sign missing at " .. x)
        assert(display.fields["lunatic/tfs:display_line1"] == line1, "stale storm title at " .. x)
        assert(display.fields["lunatic/tfs:display_line2"] == line2, "stale storm notice at " .. x)
    end
end

local function require_read(target: SpecRadiationTarget, label: string): SpecRadiationRead
    local reading = t.radiation_read(target)
    if reading == nil then
        error(label .. ": expected radiation reading, got nil")
    end
    return reading
end

local function kind_sv_s(reading: SpecRadiationRead, kind: string): number
    local entry = reading.by_kind[kind]
    if entry == nil then
        return 0.0
    end
    return entry.rate_sv_s
end

local function require_dose(player: number, label: string): SpecRadiationBodyDose
    local dose = t.radiation_body_dose(player)
    if dose == nil then
        error(label .. ": expected body dose reading, got nil")
    end
    return dose
end

local function require_body(player: number, label: string): SpecBody
    local body = t.body(player)
    if body == nil then
        error(label .. ": expected body reading, got nil")
    end
    return body
end

local function has_threshold(body: SpecBody, wanted: string): boolean
    for _, id in body.thresholds do
        if id == wanted then
            return true
        end
    end
    return false
end

local function has_message_matching(messages: { string }, needle: string): boolean
    local lowered = string.lower(needle)
    for _, line in messages do
        if string.find(string.lower(line), lowered, 1, true) ~= nil then
            return true
        end
    end
    return false
end

local function assert_no_raw_dose_units(messages: { string }): ()
    for _, line in messages do
        assert(
            string.find(line, "%f[%a][mMuU]?[Ss]v%f[%A]") == nil,
            "storm notice must never expose raw Sv units: " .. line
        )
        assert(
            string.find(line, "%f[%a][mMuU]?[Gg]y%f[%A]") == nil,
            "storm notice must never expose raw Gy units: " .. line
        )
    end
end

local function assert_rel(actual: number, expected: number, rel_tol: number, label: string): ()
    local scale = if math.abs(expected) > 1e-18 then math.abs(expected) else 1e-18
    if math.abs(actual - expected) > scale * rel_tol then
        error(
            label
                .. ": got "
                .. tostring(actual)
                .. ", expected "
                .. tostring(expected)
                .. " (rel tol "
                .. tostring(rel_tol)
                .. ")"
        )
    end
end

-- ---------------------------------------------------------------------------
-- 1. AC 5: MULTI-LEVEL ROOF/DECK ATTENUATION + UNROOFED SHELTER TAG.
-- ---------------------------------------------------------------------------
t.world(THREE_LEVEL_SKY_MAP, 0, "free_build", { environment = "orbit" })
local staff_operator = t.join()
t.run_ticks(2)

local apply_storm = t.staff_action(staff_operator, "lunatic/tfs:weather_radiation_storm", {})
assert(
    apply_storm.ok,
    "staff weather_radiation_storm must succeed on space maps: refused="
        .. tostring(apply_storm.refused)
)
t.radiation_step_pass(1.0)

local open_sky = require_read({ x = 1, y = 1, z = 2 }, "storm open sky")
local one_roof = require_read({ x = 2, y = 1, z = 2 }, "storm under 1 roof")
local one_deck_down = require_read({ x = 2, y = 1, z = 1 }, "storm 1 deck down")
local two_decks_down = require_read({ x = 2, y = 1, z = 0 }, "storm 2 decks down")
local shelter_unroofed = require_read({ x = 4, y = 1, z = 2 }, "storm unroofed shelter")

-- Calibrated peak storm: open sky sits in 0.05..0.15 Sv/s (~0.118 Sv/s vacuum).
assert(
    open_sky.rate_sv_s >= 0.05 and open_sky.rate_sv_s <= 0.15,
    "open-sky peak storm rate must sit in 0.05..0.15 Sv/s, got " .. tostring(open_sky.rate_sv_s)
)
assert(
    kind_sv_s(open_sky, "beta") > 0.0 and kind_sv_s(one_roof, "beta") == 0.0,
    "station roof stops storm beta completely while open vacuum sky carries beta"
)
assert(
    open_sky.rate_sv_s > one_roof.rate_sv_s
        and one_roof.rate_sv_s > one_deck_down.rate_sv_s
        and one_deck_down.rate_sv_s > two_decks_down.rate_sv_s
        and two_decks_down.rate_sv_s > 0.0,
    "AC 5 strict deck attenuation: open="
        .. tostring(open_sky.rate_sv_s)
        .. " roof="
        .. tostring(one_roof.rate_sv_s)
        .. " deck1="
        .. tostring(one_deck_down.rate_sv_s)
        .. " deck2="
        .. tostring(two_decks_down.rate_sv_s)
)
assert(
    shelter_unroofed.rate_sv_s == 0.0,
    "unroofed radiation_shelter must block all external storm radiation, got "
        .. tostring(shelter_unroofed.rate_sv_s)
)

-- Exact Beer-Lambert verification against `roof_membrane` (118 kg/m2 steel) and
-- tiled decks (`station_base` 118 + `floor_tiles` 39 = 157 kg/m2 steel each).
local open_gamma = kind_sv_s(open_sky, "gamma")
assert_rel(
    kind_sv_s(one_roof, "gamma") / open_gamma,
    math.exp(-0.005995 * 118.0),
    1e-4,
    "1 roof_membrane gamma transmission"
)
assert_rel(
    kind_sv_s(one_deck_down, "gamma") / open_gamma,
    math.exp(-0.005995 * 275.0),
    1e-4,
    "roof_membrane + 1 tiled deck gamma transmission"
)
assert_rel(
    kind_sv_s(two_decks_down, "gamma") / open_gamma,
    math.exp(-0.005995 * 432.0),
    1e-4,
    "roof_membrane + 2 tiled decks gamma transmission"
)
assert(#t.script_errors() == 0, "Bench 1 finishes with zero script errors")

-- ---------------------------------------------------------------------------
-- 2. FULL STORM CYCLE: STATUS DISPLAYS, NOTICES, SHELTER SURVIVAL VS ARS.
-- ---------------------------------------------------------------------------
-- A sign on the shelter path and 64 more along the wall span two pages.
local LAST_SIGN_X = 69
t.world(cycle_map(LAST_SIGN_X, 1), 0, "free_build")
local p1 = t.join()
local p2 = t.join()
t.run_ticks(3)

local p1x, p1y = t.pos(p1)
local p2x, p2y = t.pos(p2)
local runner: number
local exposed: number
if p1x == 2 and p1y == 1 and p2x == 1 and p2y == 2 then
    runner = p1
    exposed = p2
elseif p2x == 2 and p2y == 1 and p1x == 1 and p1y == 2 then
    runner = p2
    exposed = p1
else
    error(
        "expected players on (2,1) and (1,2), got ("
            .. tostring(p1x)
            .. ","
            .. tostring(p1y)
            .. ") and ("
            .. tostring(p2x)
            .. ","
            .. tostring(p2y)
            .. ")"
    )
end

local initial_display = assert(t.structure_at(3, 1), "status_display present at (3, 1)")
assert(initial_display.id == "status_display", "expected status_display at (3, 1)")
assert(
    initial_display.fields["lunatic/tfs:display_line1"] == nil
        and initial_display.fields["lunatic/tfs:display_line2"] == nil,
    "status_display starts blank before storm"
)

-- Drain join messages before starting the storm cycle.
t.messages(runner)
t.messages(exposed)

-- Reject invalid negative phase timing cleanly.
local bad_timing = t.staff_action(runner, "lunatic/tfs:radiation_storm_cycle", {
    args = { warning_s = -5 },
})
assert(not bad_timing.ok, "negative storm warning_s must be refused")

-- Launch a short complete cycle: 3 s warning -> 1 s ramp -> 16 s peak -> 1 s clear.
local cycle_start = t.staff_action(runner, "lunatic/tfs:radiation_storm_cycle", {
    args = {
        warning_s = 3,
        ramp_s = 1,
        peak_s = 16,
        clear_s = 1,
    },
})
assert(
    cycle_start.ok,
    "radiation_storm_cycle must start cleanly: refused=" .. tostring(cycle_start.refused)
)
t.tick()

-- Warning phase: displays alert crew, warning notice arrives, sky still clear.
local warn_display = assert(t.structure_at(3, 1), "status_display during warning")
assert_hall_signs(LAST_SIGN_X, "SEEK SHELTER")
assert(
    warn_display.fields["lunatic/tfs:display_line1"] == "RADIATION STORM",
    "warning display line1 must read RADIATION STORM, got "
        .. tostring(warn_display.fields["lunatic/tfs:display_line1"])
)
assert(
    warn_display.fields["lunatic/tfs:display_line2"] == "SEEK SHELTER",
    "warning display line2 must read SEEK SHELTER, got "
        .. tostring(warn_display.fields["lunatic/tfs:display_line2"])
)

local warn_msgs_runner = t.messages(runner)
local warn_msgs_exposed = t.messages(exposed)
assert(
    has_message_matching(warn_msgs_runner, "seek shelter"),
    "runner receives storm warning announcement"
)
assert(
    has_message_matching(warn_msgs_exposed, "seek shelter"),
    "exposed crewmember receives storm warning announcement"
)
assert_no_raw_dose_units(warn_msgs_runner)
assert_no_raw_dose_units(warn_msgs_exposed)

assert(
    require_read({ x = 1, y = 2 }, "pre-ramp open sky").rate_sv_s == 0.0,
    "sky radiation remains zero during warning telegraph"
)

-- Runner walks east from (2, 1) into unroofed `radiation_shelter` at (4, 1).
t.move(runner, "east")
t.run_seconds(0.6)
t.move(runner, "east")
t.run_seconds(0.6)
local rx, ry = t.pos(runner)
assert(
    rx == 4 and ry == 1,
    "runner must reach radiation_shelter at (4, 1), got (" .. tostring(rx) .. "," .. tostring(ry) .. ")"
)

-- Advance past the 3 s warning and 1 s ramp into peak storm (t ~= 5.25 s).
t.run_seconds(4.0)

local peak_display = assert(t.structure_at(3, 1), "status_display during storm peak")
assert_hall_signs(LAST_SIGN_X, "STORM IN PROGRESS")
assert(
    peak_display.fields["lunatic/tfs:display_line1"] == "RADIATION STORM"
        and peak_display.fields["lunatic/tfs:display_line2"] == "STORM IN PROGRESS",
    "active storm display must read RADIATION STORM / STORM IN PROGRESS, got "
        .. tostring(peak_display.fields["lunatic/tfs:display_line1"])
        .. " / "
        .. tostring(peak_display.fields["lunatic/tfs:display_line2"])
)

local onset_msgs = t.messages(runner)
assert(
    has_message_matching(onset_msgs, "storm in progress"),
    "crew receives storm onset announcement"
)
assert_no_raw_dose_units(onset_msgs)

local peak_exposed_rate = require_read({ x = 1, y = 2 }, "peak exposed tile").rate_sv_s
local peak_shelter_rate = require_read({ x = 4, y = 1 }, "peak shelter tile").rate_sv_s
assert(
    peak_exposed_rate >= 0.05 and peak_exposed_rate <= 0.15,
    "peak storm rate on open terrestrial tile must sit in 0.05..0.15 Sv/s, got "
        .. tostring(peak_exposed_rate)
)
assert(
    peak_shelter_rate == 0.0,
    "peak storm rate inside radiation_shelter must stay 0, got " .. tostring(peak_shelter_rate)
)
assert(
    require_read({ x = 5, y = 1 }, "shelter edge").rate_sv_s == 0.0
        and require_read({ x = 5, y = 2 }, "beside shelter").rate_sv_s > 0.0,
    "the shelter shields its last tile and leaves the next row exposed"
)

-- Advance through the rest of peak (16 s) + ramp-down (1 s) + clear margin.
t.run_seconds(18.0)

local clear_display = assert(t.structure_at(3, 1), "status_display after all-clear")
assert_hall_signs(LAST_SIGN_X, nil)
assert(
    clear_display.fields["lunatic/tfs:display_line1"] == nil
        and clear_display.fields["lunatic/tfs:display_line2"] == nil,
    "all-clear must blank status_display fields, got "
        .. tostring(clear_display.fields["lunatic/tfs:display_line1"])
        .. " / "
        .. tostring(clear_display.fields["lunatic/tfs:display_line2"])
)

local clear_msgs = t.messages(runner)
assert(
    has_message_matching(clear_msgs, "passed"),
    "crew receives storm all-clear announcement"
)
assert_no_raw_dose_units(clear_msgs)

assert(
    require_read({ x = 1, y = 2 }, "post-storm open sky").rate_sv_s == 0.0,
    "sky radiation returns to zero after storm all-clear"
)

local runner_dose = require_dose(runner, "sheltered runner dose")
local exposed_dose = require_dose(exposed, "exposed crewmember dose")
local runner_body = require_body(runner, "sheltered runner body")
local exposed_body = require_body(exposed, "exposed crewmember body")

assert(
    runner_dose.burden_sv == 0.0 and runner_dose.lifetime_sv == 0.0,
    "crewmember sheltered during warning finishes unharmed (0 Sv), got burden="
        .. tostring(runner_dose.burden_sv)
        .. " lifetime="
        .. tostring(runner_dose.lifetime_sv)
)
assert(
    not has_threshold(runner_body, "rad_nausea"),
    "sheltered crewmember stays free of ARS thresholds"
)
assert(
    exposed_dose.burden_sv >= 1.0,
    "crewmember left under open sky accrues ARS (burden_sv >= 1.0), got "
        .. tostring(exposed_dose.burden_sv)
)
assert(
    has_threshold(exposed_body, "rad_nausea"),
    "exposed crewmember crosses ARS threshold during open-sky storm"
)
assert(#t.script_errors() == 0, "Bench 2 finishes with zero script errors")

-- ---------------------------------------------------------------------------
-- 3. RADIOACTIVE NEBULA SPACE ENVIRONMENT: PERSISTENT ATTENUATED SKY HAZARD.
-- ---------------------------------------------------------------------------
t.world(THREE_LEVEL_SKY_MAP, 0, "free_build", { environment = "radioactive_nebula" })
assert(
    t.environment().id == "radioactive_nebula",
    "expected radioactive_nebula environment, got " .. t.environment().id
)
t.join()
t.radiation_step_pass(1.0)

local neb_open = require_read({ x = 1, y = 1, z = 2 }, "nebula open sky")
local neb_roof = require_read({ x = 2, y = 1, z = 2 }, "nebula 1 roof")
local neb_deck1 = require_read({ x = 2, y = 1, z = 1 }, "nebula 1 deck down")
local neb_deck2 = require_read({ x = 2, y = 1, z = 0 }, "nebula 2 decks down")
local neb_shelter = require_read({ x = 4, y = 1, z = 2 }, "nebula unroofed shelter")

assert(
    neb_open.rate_sv_s > neb_roof.rate_sv_s
        and neb_roof.rate_sv_s > neb_deck1.rate_sv_s
        and neb_deck1.rate_sv_s > neb_deck2.rate_sv_s
        and neb_deck2.rate_sv_s > 0.0,
    "radioactive_nebula roof/deck attenuation: open="
        .. tostring(neb_open.rate_sv_s)
        .. " roof="
        .. tostring(neb_roof.rate_sv_s)
        .. " deck1="
        .. tostring(neb_deck1.rate_sv_s)
        .. " deck2="
        .. tostring(neb_deck2.rate_sv_s)
)
assert(
    neb_shelter.rate_sv_s == 0.0,
    "radiation_shelter blocks persistent radioactive_nebula sky radiation"
)

-- Verify both gamma and fast-neutron sky channels independently attenuate and
-- that steel attenuates 1 MeV gamma faster than 1-2 MeV fast neutrons.
local neb_open_gamma = kind_sv_s(neb_open, "gamma")
local neb_deck2_gamma = kind_sv_s(neb_deck2, "gamma")
local neb_open_neutron = kind_sv_s(neb_open, "neutron")
local neb_deck2_neutron = kind_sv_s(neb_deck2, "neutron")

assert(
    neb_open_gamma > kind_sv_s(neb_roof, "gamma")
        and kind_sv_s(neb_roof, "gamma") > neb_deck2_gamma
        and neb_deck2_gamma > 0.0,
    "nebula gamma strictly decreases across roof and decks"
)
assert(
    neb_open_neutron > kind_sv_s(neb_roof, "neutron")
        and kind_sv_s(neb_roof, "neutron") > neb_deck2_neutron
        and neb_deck2_neutron > 0.0,
    "nebula fast neutrons strictly decrease across roof and decks"
)
assert(
    (neb_deck2_neutron / neb_open_neutron) > (neb_deck2_gamma / neb_open_gamma),
    "steel decks attenuate gamma harder than fast neutrons"
)
assert(#t.script_errors() == 0, "Bench 3 finishes with zero script errors")

-- 130 signs leave two on the third page. Finish a warning and onset, then
-- catch the clear between the phase timer and the next whole second.
local END_X = 134
t.world(cycle_map(END_X, END_X), 0, "free_build")
local first = t.join()
local second = t.join()
t.run_ticks(3)
local operator = if t.pos(first) == END_X then first else second

local function sign_says(x: number, text: string?): boolean
    local display = assert(t.structure_at(x, 1))
    return display.fields["lunatic/tfs:display_line2"] == text
end

local function await_sign(x: number, text: string?): ()
    for _ = 1, 4 * t.tick_hz() do
        if sign_says(x, text) then
            return
        end
        t.tick()
    end
    error("storm notice did not reach sign " .. x .. ": " .. tostring(text))
end

local function until_partial_clear(edit_during_warning: boolean?): ()
    local start = t.staff_action(operator, "lunatic/tfs:radiation_storm_cycle", {
        args = { warning_s = 2, ramp_s = 0, peak_s = 1.25, clear_s = 0 },
    })
    assert(start.ok, "the long hall starts a storm")
    t.tick()
    assert(sign_says(3, "SEEK SHELTER"), "near signs warn immediately")
    assert(not sign_says(END_X, "SEEK SHELTER"), "the last signs wait for a follow-up")
    await_sign(END_X, "SEEK SHELTER")
    assert_hall_signs(END_X, "SEEK SHELTER")
    if edit_during_warning then
        ui_controls.script_input(operator, "line2", "dock closed")
        t.tick()
        assert(sign_says(END_X, "DOCK CLOSED"), "the crew can edit a sign before onset")
    end
    await_sign(END_X, "STORM IN PROGRESS")
    assert_hall_signs(END_X, "STORM IN PROGRESS")
    await_sign(3, nil)
    assert(sign_says(END_X, "STORM IN PROGRESS"), "all-clear still owes the last signs")
end

until_partial_clear()
until_partial_clear() -- a new warning supersedes the unfinished clear
t.click(operator, END_X, 1, assert(t.target_at(operator, END_X, 1, "status_display")))
t.tick()
ui_controls.script_input(operator, "line2", "dock open")
t.tick()
t.run_seconds(1.25)
assert_hall_signs(END_X - 1, nil)
local edited = assert(t.structure_at(END_X, 1))
assert(edited.fields["lunatic/tfs:display_line1"] == nil, "all-clear removes the storm title")
assert(sign_says(END_X, "DOCK OPEN"), "the delayed clear keeps the crew's newer line")
until_partial_clear(true) -- the next warning and onset replace preexisting text on page three
t.run_seconds(1.25)
assert_hall_signs(END_X, nil)
assert(#t.script_errors() == 0, "long hall finishes with zero script errors")

-- Both transient installs have the same source stem. Two operators at
-- different addresses on the join map restart its storm during the peak.
t.world(cycle_map(6, 5), 0, "free_build", { key = "storm_hall", twin_plane = true })
local starter = t.connect(string.rep("a", 64))
local replacement = t.connect(string.rep("b", 64))
t.run_ticks(3)
assert(t.pos(starter) ~= t.pos(replacement), "each operator targets a different tile")
assert(t.staff_action(starter, "lunatic/tfs:radiation_storm_cycle", {
    args = { warning_s = 1, ramp_s = 0, peak_s = 1.25, clear_s = 0 },
}).ok, "a shared map name does not obscure the operator's exact location")
await_sign(3, "STORM IN PROGRESS")
assert(require_read({ x = 1, y = 2 }, "first peak").rate_sv_s > 0, "the join map receives the storm")
assert(t.staff_action(replacement, "lunatic/tfs:radiation_storm_cycle", {
    args = { warning_s = 3, ramp_s = 0, peak_s = 1, clear_s = 0 },
}).ok, "another operator on the same map can restart the storm")
t.run_seconds(1.5)
assert(sign_says(3, "SEEK SHELTER"), "the old peak timer cannot clear the new warning")
await_sign(3, "STORM IN PROGRESS")
await_sign(3, nil)
assert(require_read({ x = 1, y = 2 }, "restart baseline").rate_sv_s == 0, "a restart preserves clear skies")
assert(#t.script_errors() == 0, "the shared-stem restart finishes with zero script errors")

-- An instant all-clear finishes both signs in the staff action. Its old
-- peak timer must still be retired when another storm starts before the clock.
t.world(cycle_map(6, 5), 0, "free_build")
local forecaster = t.join()
t.run_ticks(3)
local storm_action = "lunatic/tfs:radiation_storm_cycle"
local phase_timer = "lunatic/tfs:radiation_storm_phase"
assert(t.staff_action(forecaster, storm_action, {
    args = { warning_s = 1, ramp_s = 0, peak_s = 60, clear_s = 0 },
}).ok, "start a long storm")
await_sign(3, "STORM IN PROGRESS")
assert(t.ledger_has("TimerScheduled", phase_timer), "the peak has an outstanding deadline")
assert(t.staff_action(forecaster, storm_action, {
    args = { warning_s = 0, ramp_s = 0, peak_s = 0, clear_s = 0 },
}).ok, "staff can end the storm immediately")
assert(sign_says(3, nil), "the short hall has no unfinished notice")
assert(t.staff_action(forecaster, storm_action, {
    args = { warning_s = 1, ramp_s = 0, peak_s = 2, clear_s = 0 },
}).ok, "staff can start another storm before the next clock")
await_sign(3, "STORM IN PROGRESS")
assert(t.ledger_has("TimerCanceled", phase_timer), "the clock refunds the old peak timer")
await_sign(3, nil)
assert(#t.script_errors() == 0, "the replacement peak clears on its own timer")
