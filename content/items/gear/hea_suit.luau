local action_rules = require("@lib/action_rules")
local body_heat = require("@lib/medical/body_heat")
local cell_gear = require("@lib/cell_gear")
local physical_profiles = require("@lib/physical_profiles")

-- The HEA suit (Hazardous Environment Activity): a sealed rust and navy work
-- suit, one half of a pair with its helmet (items/gear/hea_helmet.luau). It
-- keeps a vacuum off the skin only with that helmet on (lib/breathing.luau),
-- as every tg space suit needs its helmet
-- (code/modules/clothing/spacesuits/_spacesuits.dm:4-35,80-110).
--
-- Worn, it warms a body that is getting cold, off a power cell of its own,
-- and cannot cool one: the colder the air, the faster the body loses heat and
-- the more the suit draws to put it back. tg's space suits run a thermal
-- regulator off a cell the same way (_spacesuits.dm:87-104,160-200); the
-- numbers here are this pack's.
--
-- 35 C, where a cold body starts to fail. A body holds itself above it down to
-- about 8 C of air, so an ordinary room costs the cell nothing.
local HOLD_K = 308.15
-- The most the heater gives: enough for 60 K of air.
local HEATER_W = 150
-- The body gives its heat up in pulses, so the readout's draw is an average
-- over the last few seconds; under half a watt reads as idle.
local AVERAGE_SHARE = 0.15
local IDLE_W = 0.5

local HEATER_TIMER = "lunatic/tfs:suit_heater"
local WATTS_FIELD = "lunatic/tfs:suit_heater_w"

local content = {
    id = "hea_suit",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.hea_suit.name",
    name = "HEA suit",
    sprite = "hea_suit",
    inhand_sprite = { "held_hea_suit_l", "held_hea_suit_r" },
    pickup_sound = "helmet_pickup",
    drop_sound = "helmet_drop",
    slot = "suit",
    covers_slots = { "suit" },
    -- Heavy industrial hazard suit shell (~4 mm titanium-alloy plating at
    -- 4506 kg/m3, ~5 mm HDPE thermal liner, and 3 kg/m2 heavy aramid fabric):
    -- stops alpha/beta completely and cuts 1 MeV gamma by ~15% locally
    -- (~10.5% whole-body), clearly stronger than `eva_suit`.
    shielding = {
        { material = "titanium", kg_per_m2 = 18.0 },
        { material = "plastic", kg_per_m2 = 5.0 },
        { material = "cloth", kg_per_m2 = 3.0 },
    },
    worn_sprite = "worn_hea_suit",
    hint_tags = { "sealed_suit" },
    -- tg's HIDEJUMPSUIT, as items/gear/eva_suit.luau has it.
    conceals = { "uniform" },
    seats = { cell = { accepts = { tags = { cell_gear.TAG } } } },
    -- 100 kJ: about 40 minutes on Mars (210 K).
    slots = { cell = { seat = cell_gear.SEAT, stock = "power_cell.tier_2" } },
    gestures = { "alt_primary" },
    hint_flags = { "cell" },
}

content.actions = {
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

if sim ~= nil then
    local function tick_later(suit: Handle): ()
        sim.timer.schedule({
            id = HEATER_TIMER,
            scope = suit,
            delay_seconds = cell_gear.TICK_SECONDS,
        })
    end

    local gear: cell_gear.Gear = {
        prototype = content.id,
        slot = content.slot,
        label = "lunatic/tfs:ui.gear.suit",
        order = 2,
        readout = function(suit, body, _wearer)
            local watts: number = sim.field.get(suit, WATTS_FIELD) or 0
            local heating = watts >= IDLE_W
            return {
                status = if heating then "on" else "off",
                watts = if heating then watts else nil,
                core_k = body.properties.core_temperature_k,
            }
        end,
        unpowered = function(_suit)
            return 0
        end,
        refitted = function(_suit) end,
    }

    -- Warms `wearer` toward `HOLD_K`; answers the joules it took.
    local function warm(suit: Handle, wearer: Handle, body: BodyRead): number
        local core = body.properties.core_temperature_k
        if not body.animate or core == nil or core >= HOLD_K then
            return 0
        end
        local wanted = (HOLD_K - core) * body_heat.CAPACITY_J_PER_K
        local given = cell_gear.draw(suit, math.min(wanted, HEATER_W * cell_gear.TICK_SECONDS))
        if given > 0 then
            sim.body.set_temperature({
                body = wearer,
                kelvin = core + given / body_heat.CAPACITY_J_PER_K,
            })
        end
        return given
    end

    sim.define("entity_field", WATTS_FIELD, { schema = "float", replicate = "server" })
    local timer = sim.define("timer", HEATER_TIMER, { scope = "entity" })
    timer:handle("timer.fire", { kind = "react" }, function(ev: TimerFirePayload)
        local suit = ev.scope_entity
        if suit == nil or not suit.alive then
            return
        end
        local wearer, body = cell_gear.wearer(suit, content.slot)
        if wearer == nil or body == nil then
            sim.field.clear({ entity = suit, key = WATTS_FIELD })
            return
        end
        local watts = warm(suit, wearer, body) / cell_gear.TICK_SECONDS
        local average: number = sim.field.get(suit, WATTS_FIELD) or 0
        sim.field.set({
            entity = suit,
            key = WATTS_FIELD,
            value = average + (watts - average) * AVERAGE_SHARE,
        })
        cell_gear.show(gear, suit, nil, wearer, body)
        tick_later(suit)
    end)

    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    cell_gear.attach(behavior, gear, function(_ev)
        return { replaced = false }
    end)
    local function start_if_worn(suit: Handle): ()
        if cell_gear.wearer(suit, content.slot) ~= nil
            and sim.timer.remaining({ id = HEATER_TIMER, scope = suit }) == nil
        then
            tick_later(suit)
        end
    end
    behavior:handle("inventory.present", { kind = "react" }, function(ev: InventoryPresentPayload)
        start_if_worn(ev.subject)
    end)
    -- A patient nobody is playing gets no inventory: someone else put it on.
    sim.handle("entity.transfer.done", { kind = "react" }, function(ev: EntityTransferDonePayload)
        if ev.result == "done" and ev.seat == content.slot and ev.entity.prototype == content.id then
            start_if_worn(ev.entity)
        end
    end)
end

return content
