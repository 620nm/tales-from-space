local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local breathing = require("@lib/breathing")
local item_actions = require("@lib/item_actions")
local vessel_panel = require("@lib/vessel_panel")

-- The pocket bottle: three liters, small enough to live in a bag, and
-- the reason a hull breach is a bad afternoon rather than a death. THE
-- SHELL IS THE PROTOTYPE and the gas is a variant of it: an empty
-- three-liter bottle is a real thing to hand somebody, and what the
-- station packs is `emergency_tank.oxygen` -- ten atmospheres of it,
-- about twenty breaths and not one more.
--
-- tg: /obj/item/tank/internals/emergency_oxygen (code/game/objects/
-- items/tanks/tank_types.dm:166-183) -- 3 L (:179), distributing at
-- TANK_DEFAULT_RELEASE_PRESSURE (:178), small enough for a pocket
-- (:176) and carried on the belt (:175). tg splits the same way this
-- file does: the shell fills with oxygen in `populate_gas` (:182-183)
-- and `/empty` overrides that with nothing (:186-187). Weight class
-- and slot fit are not things a prototype can say here yet, so this
-- one rides the kit like any other packed item; the numbers that DO
-- exist are tg's.
--
-- The bigger pocket bottles -- tg's `engi` at 6 L (:189-197) and
-- `double` at 12 L (:202-208) -- are NOT variants of this one: a
-- variant charges the tank the base declared and never resizes it
-- (docs/CONTENT-SCHEMA.md 1.1a), so each of those is its own shell the
-- day the station stocks one. Neither is a nitrogen pocket bottle: tg
-- has none at this size, its plasmaman belt tank being a 6 L shell of
-- plasma (:143-159).
--
-- The valve is left unstated because 16 kPa is already the engine's
-- default, and tg's own file sets it from the same define rather than
-- from a number.

local content = {
    interaction_labels = {
        self = { label = "lunatic/tfs:ui.affordance.toggle_internals" },
    },
    id = "emergency_tank",
    category = "atmos/tanks",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    hint_tags = { "gas_tank" },
    name_label = "lunatic/tfs:entity.emergency_tank.name",
    name = "emergency tank",
    sprite = "emergency_tank",
    properties = vessel_panel.held_tank_properties(),
    inhand_sprite = { "held_emergency_tank_l", "held_emergency_tank_r" },
    -- tg tanks.dm:26-27.
    pickup_sound = "gas_tank_pickup",
    drop_sound = "gas_tank_drop",
    -- The shell, and nothing in it. `fill` is optional exactly so an
    -- empty bottle is representable, and an empty one is what a spent
    -- bottle and a fresh shell both are.
    tank = {
        volume_l = 3,
        -- The valve: TANK_DEFAULT_RELEASE_PRESSURE 16 and the range
        -- TANK_MIN/MAX_RELEASE_PRESSURE, 0 to ONE_ATMOSPHERE*3
        -- (code/__DEFINES/atmospherics/atmos_piping.dm:48-52).
        release_kpa = 16,
        release_min_kpa = 0,
        release_max_kpa = 3 * 101.325,
    },
    -- WHAT IT DOES WHEN SOMEBODY OVERFILLS IT. tg's handheld tank
    -- ladder, verbatim: nothing at all below 30 atm, brute damage
    -- between there and 35, and by 35 it is going within a pass
    -- (`handle_tolerances`, code/game/objects/items/tanks/tanks.dm:
    -- 366-368, over TANK_LEAK_PRESSURE / TANK_RUPTURE_PRESSURE,
    -- code/__DEFINES/atmospherics/atmos_piping.dm:60,62). Past 40 atm
    -- the ending is violent rather than merely final
    -- (TANK_FRAGMENT_PRESSURE, :64) -- which the ledger records and
    -- nothing else acts on yet, the blast being unported
    -- (sim/holder/pressure_failure.rs).
    --
    -- 200 integrity is `/obj/item`'s own (code/game/objects/items.dm:71)
    -- and half of it is where a tank gives (`integrity_failure = 0.5`,
    -- tanks.dm:39): from there it LEAKS -- still a tank, no longer a
    -- sealed one -- and sheds a quarter of what it holds every pass
    -- until it is empty or gone (tanks.dm:342-345).
    --
    -- ONE tg SUBTLETY IS FOLDED IN RATHER THAN BUILT: tg's tank wears
    -- `bomb = 10` armor (`/datum/armor/item_tank`, tanks.dm:68-71),
    -- and `run_atom_armor` takes that 10% off every point of the BOMB
    -- damage this ladder deals -- so a tg tank effectively holds
    -- 200/0.9 = 222 points of it. There is no armor system here and a
    -- vessel does not want one, so the number stays 200 and a tank
    -- here gives up about a tenth sooner than tg's. Noted rather than
    -- silently absorbed, because the day armor lands this is the
    -- comment that says the rating was never rescaled.
    failure = {
        integrity = 200,
        break_at = 0.5,
        leak_kpa = 30 * 101.325,
        rupture_kpa = 35 * 101.325,
        fragment_kpa = 40 * 101.325,
        on_break = "leak",
        -- A leaking tank sheds a quarter of what it holds every pass
        -- (`air_contents.remove_ratio(0.25)`, tanks.dm:344).
        leak_fraction = 0.25,
        -- tg plays this the moment it springs (`playsound(src,
        -- 'sound/effects/spray.ogg', 10, TRUE, -3)`, tanks.dm:386) and
        -- says exactly this (`"[src] springs a leak!"`, tanks.dm:385).
        sound = "spray",
        message = "lunatic/tfs:lib.vessel.tank_leak",
    },
    -- And what the object itself has to say about going: the hiss of a
    -- tank's worth of gas arriving where a tank used to be. What the
    -- failure DID -- the gas in the room, the tank gone, the rows on
    -- the record -- is the engine's and is already done by the time
    -- this runs (docs/LUAU-API.md, `matter.rupture.done`).
    -- The activate-in-hand key, which is where tg puts the valve
    -- (`toggle_internals` off the tank's own action button) -- and
    -- then the panel tg opens from the other one
    -- (`attack_self_secondary` -> `ui_interact`, tanks.dm:431-433),
    -- because "handle your bottle" is one gesture here and the panel
    -- is the gauge: what is in it, what it reads, and the release
    -- valve a breath is drawn at. Whether the valve OPENS is the
    -- engine's to decide: apparatus on the face, tank on the body,
    -- body alive. Closing is never refused, and neither is looking.
    --
    -- What the station actually issues (docs/CONTENT-SCHEMA.md 1.1a).
    -- A charge is a line of data, not a second file, and the handlers
    -- below are bound to this shell and govern every variant of it.
    variants = {
        -- tg's own: oxygen at 10*ONE_ATMOSPHERE in three liters
        -- (tank_types.dm:182-183).
        oxygen = {
            name_label = "lunatic/tfs:entity.emergency_tank.oxygen.name",
            name = "emergency oxygen tank",
            tank = {
                fill = { { substance = "o2", kpa = 10 * 101.325 } },
            },
            -- tg's desc, verbatim (tank_types.dm:168).
            examine = {
                flavor = "Used for emergencies. Contains very little oxygen, "
                    .. "so try to conserve it until you actually need it.",
            },
        },
    },
}

content.actions = { action_rules.self_use("toggle_internals") }

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    script_definition:handle(
        "matter.rupture.done",
        { kind = "react", route = "rupture" },
        function(ev)
            sim.sound.play({ sound = "spray", at = ev.at })
        end
    )
    script_definition:handle(
        "interaction.use",
        { kind = "replace", route = "self" },
        item_actions.internals
    )
    item_actions.attach(script_definition, {
        id = content.id,
        sprite = content.sprite,
        state = "supply",
        label = "lunatic/tfs:ui.actions.internals",
    }, item_actions.internals, breathing.handle_tank_act)
end

return content
