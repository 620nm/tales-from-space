-- A deck fitting carries all five pipe layers and three power lines as one
-- Spine or Hatch. Only a lower Spine meeting an upper Hatch carries either
-- network; ordinary stacked runs and endpoints pointed the wrong way do not.
local BASEMENT = -1
local GROUND = 0

local deck = require("@helpers/deck_adapter")

local function is_deck_fitting(kind: string): boolean
    return kind == "spine" or kind == "hatch"
end

local LEGEND = [==[
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'h': (composition: (components: [(component: "station_base")])),
        'a': (composition: (components: [(component: "station_base"), (component: "floor_tiles")])),
        'l': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Light), light: Some("#FFFFFF")),
        'o': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Outlet)),
        'g': (composition: (components: [(component: "station_base"), (component: "floor_tiles")]), fixture: Some(Generator)),
]==]

local function power_world(lower_kind: string, upper_kind: string): ()
    local upstairs = ""
    for _, tile in { { 1, 1 }, { 2, 1 }, { 3, 1 }, { 1, 2 }, { 2, 2 }, { 3, 2 } } do
        local at_endpoint = tile[1] == 3 and tile[2] == 2
        if at_endpoint and is_deck_fitting(upper_kind) then
            upstairs ..= deck.runs(tile[1], tile[2], upper_kind, 8)
        else
            upstairs ..= deck.run("power", tile[1], tile[2], "l1", "cable", 15)
            upstairs ..= deck.run("power", tile[1], tile[2], "l2", "cable", 15)
        end
    end
    local basement = deck.run("power", 2, 2, "l2", "cable", 15)
    if is_deck_fitting(lower_kind) then
        basement ..= deck.runs(3, 2, lower_kind, 8)
    else
        basement ..= deck.run("power", 3, 2, "l1", "cable", 15)
            .. deck.run("power", 3, 2, "l2", "cable", 15)
    end

    t.world(
        '(name: "stacked power", needs: ["gravity"], levels_below_ground: 1,'
            .. " environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(259.15)),"
            .. " legend: {\n"
            .. LEGEND
            .. "\n    }, levels: ["
            .. '(rows: ["#####", "#...#", "#.gh#", "#####"], structures: [], conduits: ['
            .. basement
            .. "]),"
            .. '(rows: ["#####", "#alo#", "#..h#", "#####"],'
            .. ' structures: [(2, 2, "player_spawn"), (1, 1, "apn")],'
            .. ' items: [(2, 2, "wrench")], conduits: ['
            .. upstairs
            .. "])])",
        7
    )
end

local function backbone_live(): boolean
    return t.network_segment(2, 2, "power", "l2").carrying
end

local function assert_fitting(level: number, installed: boolean): ()
    for _, member in deck.members do
        local id = t.conduit_instance(3, 2, member.conduit, member.channel, level)
        assert((id ~= nil) == installed, member.conduit .. " " .. member.channel .. " at level " .. level)
    end
end

-- A lower Spine and upper Hatch carry real station power into the upstairs
-- backbone and lamp.
power_world("spine", "hatch")
local builder = t.join()
t.run_seconds(3)
assert(backbone_live(), "the Spine/Hatch pair carries the generator's power upstairs")
assert(t.lit(2, 1), "the lamp on the upstairs backbone burns")
local red = assert(t.network_segment(3, 2, "power", "l1").segment)
local yellow = assert(t.network_segment(3, 2, "power", "l2").segment)
local blue = assert(t.network_segment(3, 2, "power", "l3").segment)
assert(red ~= yellow and yellow ~= blue and red ~= blue, "the three lines keep independent circuits")
assert(yellow == t.network_segment(2, 2, "power", "l2").segment, "the Hatch joins the facing cable")
assert_fitting(BASEMENT, true)
assert_fitting(GROUND, true)

-- The wrench takes one fitting as one piece: all eight members on that deck
-- go, the other fitting stays, and the returned Hatch restores the circuit.
t.click(builder, 2, 2, assert(t.target_at(builder, 2, 2, "wrench")))
t.run_ticks(2)
assert(t.hands(builder).held == "wrench", "the wrench is in hand")
local upper_pipe = assert(t.conduit_instance(3, 2, "pipe", "l1", GROUND))
t.click_conduit(builder, 3, 2, upper_pipe)
t.run_seconds(1.2)
assert_fitting(GROUND, false)
assert_fitting(BASEMENT, true)
assert(t.count_items("deck_hatch") == 1, "one wrench action returns one Hatch fitting")
assert(table.find(t.messages(builder), "The deck hatch comes free."), "the wrench names the recovered fitting")
t.run_seconds(3)
assert(not backbone_live(), "removing the Hatch parts the upstairs backbone")

t.drop(builder)
t.run_ticks(2)
local returned_hatch = assert(t.target_at(builder, 3, 2, "deck_hatch"))
t.click(builder, 3, 2, returned_hatch)
t.run_ticks(2)
assert(t.hands(builder).held == "deck_hatch", "the returned Hatch is back in hand")
t.click_tile(builder, 3, 2)
t.run_seconds(1.2)
assert(t.hands(builder).held == nil, "fitting the Hatch consumes the returned item")
assert_fitting(GROUND, true)
t.run_seconds(3)
assert(backbone_live(), "the refitted Hatch restores the upstairs backbone")
assert(t.count_items("deck_hatch") == 0, "the refitted fitting is no longer loose")

-- Reversed and same-side fittings are not a vertical connection.
local WRONG_PAIRS = {
    { lower = "hatch", upper = "spine" },
    { lower = "spine", upper = "spine" },
    { lower = "hatch", upper = "hatch" },
}
for _, pair in WRONG_PAIRS do
    power_world(pair.lower, pair.upper)
    t.join()
    t.run_seconds(3)
    assert(not backbone_live(), pair.lower .. " below " .. pair.upper .. " does not join power")
end

power_world("cable", "cable")
t.join()
t.run_seconds(3)
assert(not backbone_live(), "plain cable stacked over plain cable still does not join")

-- Real gas pressure crosses the matching pair and stays on its own side
-- when both endpoints face the wrong way.
t.set_round_flag("lunatic/tfs:breathing", false)

local function pipe_world(lower_kind: string, upper_kind: string, floor: string): ()
    local function runs(kind: string): string
        if kind == "standard" then
            return deck.run("pipe", 3, 1, "l3", "standard", 15)
                .. deck.run("pipe", 4, 1, "l3", "standard", 15)
                .. deck.run("pipe", 5, 1, "l3", "standard", 15)
        end
        return deck.run("pipe", 3, 1, "l3", "standard", 15)
            .. deck.run("pipe", 4, 1, "l3", "standard", 15)
            .. deck.runs(5, 1, kind, 8)
    end

    t.world(
        '(name: "stacked pipes", needs: ["gravity"], levels_below_ground: 1,'
            .. " environment: (kind: Exact(terrestrial), gravity_m_s2: Exact(9.80665), surface_temperature_k: Exact(259.15)),"
            .. " legend: {\n"
            .. [==[
        '#': (composition: (components: [(component: "station_base"), (component: "wall")])),
        '.': (composition: (components: [(component: "station_base")])),
        'g': (composition: (substrate: Open, components: [(component: "glass_floor")])),
]==]
            .. "\n    }, levels: ["
            .. '(rows: ["#######", "#.....#", "#######"], structures: [], conduits: ['
            .. runs(lower_kind)
            .. "]),"
            .. '(rows: ["#######", "#....'
            .. floor
            .. '#", "#######"],'
            .. ' structures: [(1, 1, "player_spawn"), (2, 1, "stationary_tank", "anchored", ("o2", 9000.0))],'
            .. " conduits: ["
            .. runs(upper_kind)
            .. "])])",
        7
    )
    t.join()
    t.run_seconds(5)
end

local function pressure(x: number, level: number): number
    local id = assert(t.conduit_instance(x, 1, "pipe", "l3", level))
    return assert(t.conduit_pressure(x, 1, id, level))
end

local function assert_pipe_pair(lower_kind: string, upper_kind: string, joined: boolean): ()
    pipe_world(lower_kind, upper_kind, ".")
    local upstairs_kpa = pressure(3, GROUND)
    local downstairs_kpa = pressure(3, BASEMENT)
    assert(upstairs_kpa > 1000, "the tank charges its own run, got " .. upstairs_kpa)
    if joined then
        assert(
            math.abs(upstairs_kpa - downstairs_kpa) < upstairs_kpa * 0.05,
            "the Spine/Hatch pair shares gas with the level below: "
                .. upstairs_kpa
                .. " vs "
                .. downstairs_kpa
        )
        for _, level in { GROUND, BASEMENT } do
            for _, channel in { "l1", "l2", "l4", "l5" } do
                local instance = assert(t.conduit_instance(5, 1, "pipe", channel, level))
                local other_kpa = assert(t.conduit_pressure(5, 1, instance, level))
                assert(other_kpa < upstairs_kpa * 0.05, "l3 stays isolated from " .. channel .. " at level " .. level)
            end
        end
    else
        assert(
            downstairs_kpa < upstairs_kpa * 0.5,
            lower_kind .. " below " .. upper_kind .. " does not share gas: "
                .. upstairs_kpa
                .. " vs "
                .. downstairs_kpa
        )
    end
end

assert_pipe_pair("spine", "hatch", true)
for _, pair in WRONG_PAIRS do
    assert_pipe_pair(pair.lower, pair.upper, false)
end

-- Plain pipe stacked under glass is still not a cross-level connection.
pipe_world("standard", "standard", "g")
local upstairs_kpa = pressure(3, GROUND)
local downstairs_kpa = pressure(3, BASEMENT)
assert(upstairs_kpa > 1000, "the tank charges the run under the glass, got " .. upstairs_kpa)
assert(
    downstairs_kpa < upstairs_kpa * 0.5,
    "plain pipe under glass shares no gas with the pipe below: "
        .. upstairs_kpa
        .. " vs "
        .. downstairs_kpa
)
