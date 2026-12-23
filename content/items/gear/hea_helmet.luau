local action_rules = require("@lib/action_rules")
local media_drive = require("@lib/media_drive")
local physical_profiles = require("@lib/physical_profiles")
local seat_stock = require("@lib/seat_stock")

-- The HEA suit's helmet: a clear faceplate and two headlamps that run off
-- one power cell in the helmet's own socket. Every gesture works wherever a
-- hand can reach the helmet: on the head, in a hand, in a bag or on the deck.
local CELL_SEAT = "cell"
local CELL_TAG = "power_cell"
-- What a new helmet arrives with.
local FIRST_CELL = "power_cell"

-- tg's hard-hat lamp: range 4, power 0.8, #ffcc99
-- (code/modules/clothing/head/hardhat.dm:22-24).
local LAMP = table.freeze({ range = 4, power = 0.8, color = "#FFCC99" })
-- tg's helmet flashlight module draws a tenth of DEFAULT_CHARGE_DRAIN (50 W)
-- per tile of range (code/modules/mod/modules/modules_general.dm:439,448;
-- code/__DEFINES/mod.dm:5): a 10 kJ cell lasts 500 s.
local LAMP_W = 50 * 0.1 * LAMP.range
-- How often a lit lamp's draw is taken out of its cell.
local PAY_SECONDS = 30
-- The shortest wait for a cell on its last joules.
local LAST_SECONDS = 0.1

local LAMP_TIMER = "lunatic/tfs:headlamp"
-- The tick a lit lamp's draw is paid up to.
local PAID_FIELD = "lunatic/tfs:headlamp_paid_tick"

local NO_CELL = "lunatic/tfs:items.hea_helmet.no_cell"
local FLAT = "lunatic/tfs:items.hea_helmet.flat"
local EXAMINE_CELL = "lunatic/tfs:items.hea_helmet.examine_cell"
local EXAMINE_EMPTY = "lunatic/tfs:items.hea_helmet.examine_empty"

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
    seats = { cell = { accepts = { tags = { CELL_TAG } } } },
    slots = { cell = { seat = CELL_SEAT } },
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
        held = action_rules.fact("held.tag", CELL_TAG),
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
    local function is_helmet(entity: Handle?): boolean
        return entity ~= nil and entity.alive and entity.prototype == content.id
    end

    local function seated_cell(helmet: Handle): Handle?
        return sim.seat.contents(helmet, CELL_SEAT)[1]
    end

    -- What `cell` holds now, a lit lamp's unpaid draw taken off.
    local function charge_left(helmet: Handle, cell: Handle): number
        local store = sim.flow.store(cell)
        if store == nil then
            return 0
        end
        local paid: number? = sim.field.get(helmet, PAID_FIELD)
        local owed = if paid == nil then 0 else LAMP_W * sim.seconds(sim.tick() - paid)
        return math.max(0, store.charge_j - owed)
    end

    -- Takes a lit lamp's draw out of its cell and answers what is left.
    local function pay(helmet: Handle, cell: Handle): number
        local left = charge_left(helmet, cell)
        sim.property.set({ subject = cell, values = { ["cell.charge_j"] = left } })
        return left
    end

    local function burn(helmet: Handle, joules: number): ()
        sim.field.set({ entity = helmet, key = PAID_FIELD, value = sim.tick() })
        sim.timer.cancel({ id = LAMP_TIMER, scope = helmet })
        sim.timer.schedule({
            id = LAMP_TIMER,
            scope = helmet,
            delay_seconds = math.clamp(joules / LAMP_W, LAST_SECONDS, PAY_SECONDS),
        })
    end

    local function show(helmet: Handle, on: boolean): ()
        sim.appearance.set_state({ entity = helmet, state = if on then "on" else "off" })
        sim.light.set({ entity = helmet, enabled = on })
        local at = seat_stock.site_of(helmet)
        if at ~= nil then
            sim.sound.play({ sound = if on then "flashlight_on" else "flashlight_off", at = at })
        end
    end

    -- The caller has paid the cell.
    local function go_dark(helmet: Handle): ()
        sim.timer.cancel({ id = LAMP_TIMER, scope = helmet })
        sim.field.clear({ entity = helmet, key = PAID_FIELD })
        show(helmet, false)
    end

    local function toggle(helmet: Handle): boolean | { refused: string }
        local cell = seated_cell(helmet)
        if helmet.state == "on" then
            if cell ~= nil then
                pay(helmet, cell)
            end
            go_dark(helmet)
            return true
        end
        if cell == nil then
            return { refused = NO_CELL }
        end
        local left = charge_left(helmet, cell)
        if left <= 0 then
            return { refused = FLAT }
        end
        show(helmet, true)
        burn(helmet, left)
        return true
    end

    local function remove_cell(ev: InteractionUsePayload): boolean | { refused: string }
        local helmet = ev.subject
        local cell = seated_cell(helmet)
        if cell == nil then
            return { refused = NO_CELL }
        end
        if helmet.state == "on" then
            pay(helmet, cell)
            go_dark(helmet)
        end
        media_drive.eject(helmet, CELL_SEAT, ev.actor, ev.at, nil, "headlamp_cell_remove")
        return true
    end

    -- A cell in the socket already changes places with the one in the hand.
    local function insert_cell(ev: InteractionUsePayload): boolean | { replaced: boolean }
        local helmet, actor, held = ev.subject, ev.actor, ev.implement
        if held == nil or not helmet:item_slot_accepts(CELL_SEAT, held) then
            return { replaced = false }
        end
        local spent = seated_cell(helmet)
        if spent ~= nil and helmet.state == "on" then
            pay(helmet, spent)
            -- The new cell owes nothing for the old one's time.
            sim.field.set({ entity = helmet, key = PAID_FIELD, value = sim.tick() })
        end
        local hand = media_drive.hand_holding(actor, held)
        local landing = helmet.tile or actor.tile or ev.at
        sim.entity.transfer({
            entity = held,
            to = { holder = helmet, seat = CELL_SEAT },
            displace_to = if hand ~= nil then { holder = actor, seat = hand } else landing,
            fallback_to = landing,
            reason = "headlamp_cell_insert",
        })
        return true
    end

    local function on_transfer(ev: EntityTransferDonePayload): ()
        if ev.result ~= "done" then
            return
        end
        local helmet = if ev.seat == CELL_SEAT and is_helmet(ev.holder) then ev.holder else nil
        if helmet == nil and ev.from_seat == CELL_SEAT and is_helmet(ev.from_holder) then
            helmet = ev.from_holder
        end
        if helmet == nil then
            return
        end
        -- A cell anything else took out of a lit lamp still owes its draw.
        if ev.from_holder == helmet and ev.holder ~= helmet and helmet.state == "on" then
            pay(helmet, ev.entity)
        end
        local cell = seated_cell(helmet)
        sim.hints.set_flag({ entity = helmet, flag = "cell", on = cell ~= nil })
        local at = seat_stock.site_of(helmet)
        if at ~= nil and ev.token ~= seat_stock.TOKEN then
            sim.sound.play({ sound = "click", at = at })
        end
        if helmet.state ~= "on" then
            return
        end
        local left = if cell ~= nil then charge_left(helmet, cell) else 0
        if left > 0 then
            burn(helmet, left)
        else
            go_dark(helmet)
        end
    end

    sim.define("entity_field", PAID_FIELD, { schema = "int", replicate = "server" })
    sim.define("message", EXAMINE_EMPTY, { placeholders = {} })
    sim.define("message", EXAMINE_CELL, { placeholders = { "cell", "percent" } })

    local timer = sim.define("timer", LAMP_TIMER, { scope = "entity" })
    timer:handle("timer.fire", { kind = "react" }, function(ev: TimerFirePayload)
        local helmet = ev.scope_entity
        if helmet == nil or not helmet.alive or helmet.state ~= "on" then
            return
        end
        local cell = seated_cell(helmet)
        local left = if cell ~= nil then pay(helmet, cell) else 0
        if left > 0 then
            burn(helmet, left)
        else
            go_dark(helmet)
        end
    end)

    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("interaction.use", { kind = "replace", route = "self" }, function(ev)
        if ev.gesture == "alt_primary" then
            return remove_cell(ev)
        end
        return toggle(ev.subject)
    end)
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, insert_cell)

    behavior:handle("examine.lines", { kind = "transform" }, function(ev: ExamineLinesPayload)
        local lines = table.clone(ev.lines)
        local helmet = ev.subject
        local cell = if helmet ~= nil then seated_cell(helmet) else nil
        local store = if cell ~= nil then sim.flow.store(cell) else nil
        if helmet == nil or cell == nil or store == nil or store.capacity_j <= 0 then
            lines[#lines + 1] = { key = "headlamp_cell", message = sim.msg(EXAMINE_EMPTY, {}) }
        else
            local percent = (100 * charge_left(helmet, cell) / store.capacity_j + 0.5) // 1
            lines[#lines + 1] = {
                key = "headlamp_cell",
                message = sim.msg(EXAMINE_CELL, {
                    cell = cell.name or cell.prototype or "?",
                    percent = sim.qty(percent, "percent", { precision = "integer" }),
                }),
            }
        end
        return { lines = lines }
    end)

    -- A new helmet comes with a full cell in its socket.
    behavior:handle("entity.initialize.done", { kind = "react" }, function(ev: EntityInitializeDonePayload)
        seat_stock.fill(ev.entity, CELL_SEAT, FIRST_CELL)
    end)
    sim.handle("entity.transfer.done", { kind = "react" }, on_transfer)
end

return content
