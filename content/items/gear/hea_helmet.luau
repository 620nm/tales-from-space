local action_rules = require("@lib/action_rules")
local cell_gear = require("@lib/cell_gear")
local physical_profiles = require("@lib/physical_profiles")

-- The HEA suit's helmet: a clear faceplate and two headlamps that run off
-- one power cell in the helmet's own socket. Every gesture works wherever a
-- hand can reach the helmet: on the head, in a hand, in a bag or on the deck.

-- tg's hard-hat lamp: range 4, power 0.8, #ffcc99
-- (code/modules/clothing/head/hardhat.dm:22-24).
local LAMP = table.freeze({ range = 4, power = 0.8, color = "#FFCC99" })
-- tg's helmet flashlight module draws a tenth of DEFAULT_CHARGE_DRAIN (50 W)
-- per tile of range (code/modules/mod/modules/modules_general.dm:439,448;
-- code/__DEFINES/mod.dm:5): a 10 kJ cell lasts 500 s.
local LAMP_W = 50 * 0.1 * LAMP.range
local LAMP_TIMER = "lunatic/tfs:headlamp"

local FLAT = "lunatic/tfs:items.hea_helmet.flat"
local NO_CELL = "lunatic/tfs:lib.cell_gear.no_cell"

local LAMP_GESTURES = { "self", "ctrl_secondary" }

local content = {
    id = "hea_helmet",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.hea_helmet.name",
    name = "HEA helmet",
    sprite = "hea_helmet",
    inhand_sprite = { "held_hea_helmet_l", "held_hea_helmet_r" },
    pickup_sound = "helmet_pickup",
    drop_sound = "helmet_drop",
    slot = "headwear",
    worn_sprite = "worn_hea_helmet",
    states = { "off", "on" },
    state = "off",
    state_sprites = {
        on = {
            world = "hea_helmet_on",
            worn = "worn_hea_helmet_on",
            inhand = { "held_hea_helmet_on_l", "held_hea_helmet_on_r" },
        },
    },
    light = { range = LAMP.range, power = LAMP.power, color = LAMP.color, enabled = false },
    seats = { cell = { accepts = { tags = { cell_gear.TAG } } } },
    slots = { cell = { seat = cell_gear.SEAT, stock = "power_cell" } },
    gestures = { "ctrl_secondary", "alt_primary" },
    hint_flags = { "cell" },
    hint_tags = { "sealed_helmet" },
}

local actions: { action_rules.Action } = {
    {
        id = "insert_cell",
        gesture = "primary",
        route = "receiver",
        uses_held = true,
        label = "lunatic/tfs:ui.affordance.insert_cell",
        target = true,
        held = action_rules.fact("held.tag", cell_gear.TAG),
    },
    action_rules.gesture_use(
        "remove_cell",
        "alt_primary",
        "lunatic/tfs:ui.affordance.remove_cell",
        action_rules.fact("target.flag", "cell")
    ),
}
for _, gesture in LAMP_GESTURES do
    actions[#actions + 1] = action_rules.gesture_use(
        "lamp_on_" .. gesture,
        gesture,
        "lunatic/tfs:ui.affordance.lamp_on",
        action_rules.fact("target.state", "off")
    )
    actions[#actions + 1] = action_rules.gesture_use(
        "lamp_off_" .. gesture,
        gesture,
        "lunatic/tfs:ui.affordance.lamp_off",
        action_rules.fact("target.state", "on")
    )
end
content.actions = actions

if sim ~= nil then
    local function lamp_readout(on: boolean): cell_gear.GearReadout
        return { status = if on then "on" else "off", watts = if on then LAMP_W else nil }
    end

    local function show(helmet: Handle, on: boolean): ()
        sim.appearance.set_state({ entity = helmet, state = if on then "on" else "off" })
        sim.light.set({ entity = helmet, enabled = on })
        local at = cell_gear.site_of(helmet)
        if at ~= nil then
            sim.sound.play({ sound = if on then "flashlight_on" else "flashlight_off", at = at })
        end
    end

    local function tick_later(helmet: Handle): ()
        sim.timer.schedule({
            id = LAMP_TIMER,
            scope = helmet,
            delay_seconds = cell_gear.TICK_SECONDS,
        })
    end

    -- Goes out; answers what the part of a second since the last tick drew.
    local function go_dark(helmet: Handle): number
        if helmet.state ~= "on" then
            return 0
        end
        local rest = sim.timer.remaining({ id = LAMP_TIMER, scope = helmet }) or cell_gear.TICK_SECONDS
        sim.timer.cancel({ id = LAMP_TIMER, scope = helmet })
        show(helmet, false)
        return LAMP_W * math.max(0, cell_gear.TICK_SECONDS - rest)
    end

    local gear: cell_gear.Gear = {
        prototype = content.id,
        slot = content.slot,
        label = "lunatic/tfs:ui.gear.helmet",
        order = 1,
        readout = function(helmet)
            return lamp_readout(helmet.state == "on")
        end,
        unpowered = go_dark,
        -- A swap keeps a lit lamp lit while the new cell has charge.
        refitted = function(helmet)
            if cell_gear.left(helmet) <= 0 then
                go_dark(helmet)
            end
        end,
    }

    local function toggle(ev: InteractionUsePayload): boolean | { refused: string }
        local helmet = ev.subject
        if helmet.state == "on" then
            cell_gear.draw(helmet, go_dark(helmet))
            cell_gear.show(gear, helmet, lamp_readout(false))
        elseif cell_gear.cell(helmet) == nil then
            return { refused = NO_CELL }
        elseif cell_gear.left(helmet) <= 0 then
            return { refused = FLAT }
        else
            show(helmet, true)
            tick_later(helmet)
            cell_gear.show(gear, helmet, lamp_readout(true))
        end
        return true
    end

    local timer = sim.define("timer", LAMP_TIMER, { scope = "entity" })
    timer:handle("timer.fire", { kind = "react" }, function(ev: TimerFirePayload)
        local helmet = ev.scope_entity
        if helmet == nil or not helmet.alive or helmet.state ~= "on" then
            return
        end
        local left = cell_gear.left(helmet)
        local lit = left > cell_gear.draw(helmet, LAMP_W * cell_gear.TICK_SECONDS)
        if lit then
            tick_later(helmet)
        else
            show(helmet, false)
        end
        cell_gear.show(gear, helmet, lamp_readout(lit))
    end)

    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    cell_gear.attach(behavior, gear, toggle)
end

return content
