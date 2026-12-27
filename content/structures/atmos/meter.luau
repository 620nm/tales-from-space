-- The flow meter: a dial bolted onto a run.
--
-- tg's `/obj/machinery/meter` (code/modules/atmospherics/machinery/
-- other/meter.dm). It is the one machine in atmospherics that does
-- nothing at all to the gas: it holds none, moves none, and does not
-- even take its tile out of the conduit the way a valve does. It reads,
-- and it tells you two ways -- a needle you can see from across the
-- room, and a sentence when you click it.
--
-- THE DIAL. tg draws twenty needle positions and sweeps them across
-- four decades of pressure (meter.dm:82-94), with half the stops spent
-- on the range a station actually runs at. `faces` below is that list,
-- lowest reading first; the engine works out how far along the sweep a
-- reading sits and picks the face that far along, so the count is a
-- drawing decision rather than a number this file and the engine have
-- to agree on. The needle is tinted by TEMPERATURE (meter.dm:96-115) --
-- a red gauge across the room is the whole reason to bolt one on.
--
-- THE SENTENCE comes from `server_locale/en.json` (`structure.meter.reads`
-- and `structure.meter.blind`), mirroring tg's `status()` (meter.dm:123-131).
-- The engine formats `{pressure}` and `{temperature}` (plus legacy unitless
-- `{kpa}`, `{k}`, `{c}`) in the viewer's locale (docs/LOCALIZATION.md §5).
--
-- It does NOT hide under the deck. tg puts a meter at
-- `HIGH_PIPE_LAYER`, above the run it reads, because an instrument you
-- have to pry the floor up to look at is not an instrument. So no
-- `fitting = true`, and it stands on the tile like any other machine --
-- walk-through, since like the rest of the atmospherics kit it inherits
-- /obj's density of false.

-- tg's twenty stops: one at the peg, six in each of the three scales,
-- one off the top. Built rather than typed out, because twenty
-- near-identical lines is a list nobody proofreads.
--
-- The lamps are built alongside them, one per face. tg draws a button
-- panel per SCALE rather than per stop, so all six stops of a scale
-- wear the same one -- said face by face all the same, because a list
-- the engine can index beside `faces` is what keeps the needle and the
-- lamp from drifting apart.
local vessel_panel = require("@lib/vessel_panel")

local ATM = 101.325

-- tg's twenty stops (meter.dm:82-94): peg <= 0.15 atm, six per scale
-- (<= 1.8, <= 30, <= 59 atm), and one off the top; lamps drawn above and untinted.
local stops = {
    { at = 0.0, face = "meter_p0", lamp = "meter_l0" },
    { at = 0.15 * ATM, face = "meter_p1_1", lamp = "meter_l1" },
    { at = 0.45 * ATM, face = "meter_p1_2", lamp = "meter_l1" },
    { at = 0.75 * ATM, face = "meter_p1_3", lamp = "meter_l1" },
    { at = 1.05 * ATM, face = "meter_p1_4", lamp = "meter_l1" },
    { at = 1.35 * ATM, face = "meter_p1_5", lamp = "meter_l1" },
    { at = 1.65 * ATM, face = "meter_p1_6", lamp = "meter_l1" },
    { at = 1.8 * ATM, face = "meter_p2_1", lamp = "meter_l2" },
    { at = 6.75 * ATM, face = "meter_p2_2", lamp = "meter_l2" },
    { at = 11.75 * ATM, face = "meter_p2_3", lamp = "meter_l2" },
    { at = 16.75 * ATM, face = "meter_p2_4", lamp = "meter_l2" },
    { at = 21.75 * ATM, face = "meter_p2_5", lamp = "meter_l2" },
    { at = 26.75 * ATM, face = "meter_p2_6", lamp = "meter_l2" },
    { at = 30.0 * ATM, face = "meter_p3_1", lamp = "meter_l3" },
    { at = 35.0 * ATM, face = "meter_p3_2", lamp = "meter_l3" },
    { at = 40.0 * ATM, face = "meter_p3_3", lamp = "meter_l3" },
    { at = 45.0 * ATM, face = "meter_p3_4", lamp = "meter_l3" },
    { at = 50.0 * ATM, face = "meter_p3_5", lamp = "meter_l3" },
    { at = 55.0 * ATM, face = "meter_p3_6", lamp = "meter_l3" },
    { at = 59.0 * ATM, face = "meter_p4", lamp = "meter_l4" },
}

-- tg's temperature colors (meter.dm:96-115) on BODYTEMP_*_WARNING_* offsets
-- from BODYTEMP_NORMAL = 310.15 K (atmos_mob_interaction.dm:53,81,87,97-107).
local tints = {
    zero = "#808080",
    below = "#B900F7",
    bands = {
        { at = 120.15, color = "#0000FF" },
        { at = 200.15, color = "#00FFFF" },
        { at = 270.15, color = "#00FF00" },
        { at = 340.15, color = "#FFFF00" },
        { at = 460.15, color = "#FF9900" },
        { at = 700.15, color = "#FF0000" },
    },
}

return {
    id = "meter",
    entity_class = "installed",
    visual_layer = "floor_fixture",
    name_label = "lunatic/tfs:entity.meter.name",
    name = "flow meter",
    -- The housing, which is never tinted: tg's grayscale config paints
    -- only the needle (`color_ids: [1]` on the pressure layer).
    sprite = "meter_base",
    -- It sits on the line of the layer it reads, on BOTH axes, as tg's
    -- `PIPING_LAYER_DOUBLE_SHIFT` does (meter.dm:67): a dial on layer 1
    -- is drawn over layer 1's pipe, not over the middle of the tile.
    channel_seat = { "x", "y" },
    script = "meter",
    properties = vessel_panel.meter_properties(),
    actions = { vessel_panel.open_action() },
    occupancy = {},
    states = { "attached" },
    build = {
        sound = "smash",
        on = { "component:station_base", "component:catwalk" },
        from_item = "pipe_meter",
        tool = "wrench",
        -- tg's `wrench_act` on the fitting is instant, which reads as a
        -- dropped click here (and the schema will not take a zero on a
        -- build). Two seconds, the atmospherics wrench everywhere else
        -- in this pack.
        secs = 2.0,
        -- No run, no meter. tg's `reattach_to_layer` simply finds no
        -- candidate and the gauge reads nothing forever; a refusal at
        -- the door is the better version of that. A hand wrench-down
        -- binds a lone run beneath whatever the dial says; only a
        -- crossing needs the dial set first, by pipe or by the
        -- in-hand key.
        over = { conduit = "pipe", channel = "l3" },
        start = "You start fastening the meter to the pipe.",
        done = "You fasten the meter to the pipe.",
    },
    transitions = {
        {
            sound = "smash",
            at = "attached",
            tool = "wrench",
            -- tg's own: `wrench.use_tool(src, user, 40)` (meter.dm:139).
            secs = 4.0,
            gone = true,
            yields = { pipe_meter = 1 },
            start = "You begin to unfasten the meter...",
            done = "You unfasten the meter.",
        },
    },
    meter = {
        -- The mapped/default layer. A loose fitting starts here too,
        -- then may carry another exact layer into construction after it
        -- is used on a pipe, turned by the in-hand key, or generated by
        -- a dialled RPD.
        conduit = "pipe",
        channel = "l3",
        stops = stops,
        tints = tints,
        blank = "meter_off",
        drops = "pipe_meter",
        reads = "lunatic/tfs:structure.meter.reads",
        blind = "lunatic/tfs:structure.meter.blind",
    },
}
