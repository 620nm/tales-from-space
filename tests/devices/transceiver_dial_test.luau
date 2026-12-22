local power = require("@helpers/power")

-- What a transceiver shows for the lines it takes in and sends on
-- (fixtures/transceiver.luau): the dial level runs once per line, one more
-- line waits behind it, and any further one is dropped. One play is 3.2 s.
--
-- Two towers on one power run, both inside the speaker's reach: one keyed
-- to the speaker's channel and one with no key in it.
t.world(
    [==[(
    name: "transceiver dial",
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
                "########",
                "#......#",
                "#Gao...#",
                "########",
            ],
            structures: [(1, 1, "player_spawn"), (2, 2, "apn")],
            items: [(1, 1, "encryption_key.medical")],
            machines: [
                (3, 1, "transceiver.medical"),
                (4, 1, "transceiver"),
            ],
            conduits: [
                (x: 1, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
                (x: 2, y: 2, conduit: "power", channel: "l2", kind: "cable", facing: 15),
                (x: 3, y: 2, conduit: "power", channel: "l1", kind: "cable", facing: 15),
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
    0
)

local WAVE = "transceiver_wave"
local IDLE = "transceiver_off,transceiver_reel_l,transceiver_reel_r,transceiver_needle"
local PLAYING = "transceiver_off,transceiver_reel_l,transceiver_reel_r,"
    .. "transceiver_wave,transceiver_needle,transceiver_led_rx,transceiver_led_tx"

local p = t.join()
t.run_seconds(3.0)
t.click(p, 1, 1, assert(t.target_at(p, 1, 1, "encryption_key.medical")))
t.run_ticks(2)

local keyed = assert(t.target_at(p, 3, 1, "transceiver.medical"), "the keyed tower")
local blank = assert(t.target_at(p, 4, 1, "transceiver"), "the blank tower")

local function shown(tower: SpecObservedTarget): string
    return table.concat(t.layers(p, tower), ",")
end

-- Seconds until the level leaves the dial, watched a tick at a time.
local function seconds_of_wave(): number
    local ticks = 0
    while table.find(t.layers(p, keyed), WAVE) ~= nil do
        t.tick()
        ticks += 1
        assert(ticks < 20 * t.tick_hz(), "the dial never went flat")
    end
    return ticks / t.tick_hz()
end

local function say(lines: number): ()
    for index = 1, lines do
        t.say(p, `;line {index}`)
        t.run_ticks(2)
    end
end

local function expect_plays(lines: number, plays: number): ()
    say(lines)
    assert(shown(keyed) == PLAYING, `{lines} lines light the dial: {shown(keyed)}`)
    assert(shown(blank) == "transceiver_off", `no key plays nothing: {shown(blank)}`)
    local lasted = seconds_of_wave()
    local want = plays * 3.2
    assert(
        lasted > want - 0.6 and lasted < want + 0.4,
        `{lines} lines play {plays} times, {want} s: lasted {lasted} s`
    )
    assert(shown(keyed) == IDLE, `the dial rests: {shown(keyed)}`)
end

assert(shown(keyed) == IDLE, `a keyed tower idles lit: {shown(keyed)}`)
expect_plays(1, 1)
expect_plays(2, 2)
expect_plays(3, 2)

-- A tower that dies mid-play goes dark, and the line waiting behind the
-- play is forgotten.
say(2)
power.cut({ { 1, 2 } }, { { 2, 2 } })
t.run_ticks(2)
assert(shown(keyed) == "transceiver_off", `a dead cord is dark: {shown(keyed)}`)
t.run_seconds(3.4)
local worn = t.overlays(keyed)
assert(table.find(worn, WAVE) == nil, "the waiting line died with the power")
assert(#t.script_errors() == 0, "no script errors")
