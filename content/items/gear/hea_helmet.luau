local action_rules = require("@lib/action_rules")
local breathing = require("@lib/breathing")
local cell_gear = require("@lib/cell_gear")
local physical_profiles = require("@lib/physical_profiles")

-- The HEA suit's helmet: a clear faceplate and two headlamps that run off
-- one power cell in the helmet's own socket. Wearing it traps 0.25 m³ of air
-- from the wearer's tile in its sealed vessel and returns it on doff. Every
-- gesture works wherever a hand can reach the helmet: on the head, in a hand,
-- in a bag or on the deck.

-- tg's hard-hat lamp: range 4, power 0.8, #ffcc99
-- (code/modules/clothing/head/hardhat.dm:22-24).
local LAMP = table.freeze({ range = 4, power = 0.8, color = "#FFCC99" })
-- tg's helmet flashlight module draws a tenth of DEFAULT_CHARGE_DRAIN (50 W)
-- per tile of range (code/modules/mod/modules/modules_general.dm:439,448;
-- code/__DEFINES/mod.dm:5): a 10 kJ cell lasts 500 s.
local LAMP_W = 50 * 0.1 * LAMP.range
local LAMP_TIMER = "lunatic/tfs:headlamp"
local HELMET_VOLUME_L = 250.0
local HELMET_VOLUME_ML = HELMET_VOLUME_L * 1000
local GAS_PHASES: { "gas" | "liquid" | "solid" | "suspended" } = { "gas" }
local AIRBORNE_PHASES: { "gas" | "liquid" | "solid" | "suspended" } = { "gas", "suspended" }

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
    covers_slots = { "headwear" },
    -- Composite hazard helmet (~2.7 mm titanium shell at 4506 kg/m3 and ~6 mm
    -- polycarbonate visor/liner): stops alpha/beta over the headwear share and
    -- trims 1 MeV gamma by ~10.8% locally (~2.2% whole-body).
    shielding = {
        { material = "titanium", kg_per_m2 = 12.0 },
        { material = "plastic", kg_per_m2 = 6.0 },
    },
    worn_sprite = "worn_hea_helmet",
    volume_ml = HELMET_VOLUME_ML,
    sealed = true,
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
    local function helmet_readout(on: boolean, wearer: Handle?): cell_gear.GearReadout
        return {
            status = if on then "on" else "off",
            watts = if on then LAMP_W else nil,
            internals = if wearer ~= nil then breathing.internals_readout(wearer) else nil,
        }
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
        readout = function(helmet, _body, wearer)
            return helmet_readout(helmet.state == "on", wearer)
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
        local wearer, wearer_body = cell_gear.wearer(helmet, content.slot)
        if helmet.state == "on" then
            cell_gear.draw(helmet, go_dark(helmet))
            cell_gear.show(gear, helmet, helmet_readout(false, wearer), wearer, wearer_body)
        elseif cell_gear.cell(helmet) == nil then
            return { refused = NO_CELL }
        elseif cell_gear.left(helmet) <= 0 then
            return { refused = FLAT }
        else
            show(helmet, true)
            tick_later(helmet)
            cell_gear.show(gear, helmet, helmet_readout(true, wearer), wearer, wearer_body)
        end
        return true
    end

    local function on_helmet_moved(ev: EntityLocationChangedPayload): ()
        local helmet = ev.entity
        if not helmet.alive then
            return
        end
        local now_holder = sim.custody.holder(helmet)
        local now_worn = now_holder ~= nil and sim.seat.contents(now_holder, content.slot)[1] == helmet
        local was_worn = ev.from_holder ~= nil and ev.from_seat == content.slot
        if was_worn and now_worn and ev.from_holder == now_holder then
            return
        end
        if was_worn then
            local from_tile = if ev.from_holder ~= nil and ev.from_holder.alive
                then ev.from_holder.tile or ev.from_holder.site
                else nil
            local out_tile = from_tile or cell_gear.site_of(helmet)
            if out_tile ~= nil then
                sim.matter.transfer({
                    from = helmet,
                    to = out_tile.matter,
                    amount = "all",
                    phases = AIRBORNE_PHASES,
                    reason = "helmet_unseal",
                })
            end
        end
        if now_worn and now_holder ~= nil then
            local in_tile = now_holder.tile or now_holder.site
            local room = if in_tile ~= nil then sim.matter_read(in_tile.matter) else nil
            if in_tile ~= nil and room ~= nil and room.headspace_l > 0 then
                local gas_mol = 0.0
                for _, entry in room.contents do
                    gas_mol += entry.gas or 0.0
                end
                local share = math.min(1.0, HELMET_VOLUME_L / room.headspace_l)
                local take_mol = gas_mol * share
                if take_mol > 0 then
                    sim.matter.transfer({
                        from = in_tile.matter,
                        to = helmet,
                        amount = take_mol,
                        phases = GAS_PHASES,
                        reason = "helmet_seal",
                    })
                end
            end
        end
    end

    local timer = sim.define("timer", LAMP_TIMER, { scope = "entity" })
    timer:handle("timer.fire", { kind = "react" }, function(ev: TimerFirePayload)
        local helmet = ev.scope_entity
        if helmet == nil or not helmet.alive or helmet.state ~= "on" then
            return
        end
        local _, lit = cell_gear.draw(helmet, LAMP_W * cell_gear.TICK_SECONDS)
        if lit then
            tick_later(helmet)
        else
            show(helmet, false)
        end
        local wearer, wearer_body = cell_gear.wearer(helmet, content.slot)
        cell_gear.show(gear, helmet, helmet_readout(lit, wearer), wearer, wearer_body)
    end)

    breathing.add_internals_listener(function(body: Handle)
        local helmet = sim.seat.contents(body, content.slot)[1]
        if helmet ~= nil and helmet.alive and helmet.prototype == content.id then
            cell_gear.show(gear, helmet, nil)
        end
    end)

    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("entity.location.changed", { kind = "react" }, on_helmet_moved)
    cell_gear.attach(behavior, gear, toggle)
end

return content
