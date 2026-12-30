local action_rules = require("@lib/action_rules")
local physical_profiles = require("@lib/physical_profiles")

-- Portable lead-lined containment box for carrying radioactive samples, vials,
-- and ores without exposing the handler or nearby crew.
--
-- Physical shielding: 5.0 cm solid lead liner (11340 kg/m3 -> 567 kg/m2,
-- matching `lead_wall` and `lead_shutter`) inside a 3 mm steel casing
-- (24 kg/m2). With the lid shut, alpha and beta are stopped completely and
-- 1 MeV gamma from stored sources drops to ~1.54% (< 2%) outside. Opening the
-- lid (`self` or `alt_primary`) switches to `lead_box_open` and lifts the
-- closed-shell mass attenuation until shut again.
local CLOSED = "closed"
local OPEN = "open"
local LID_GESTURES = table.freeze({ "self", "alt_primary" })

local content = {
    id = "lead_box",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.lead_box.name",
    name = "lead-lined box",
    sprite = "lead_box",
    pickup_sound = "toolbox_pickup",
    drop_sound = "toolbox_drop",
    states = { CLOSED, OPEN },
    state = CLOSED,
    state_sprites = {
        [CLOSED] = "lead_box",
        [OPEN] = "lead_box_open",
    },
    gestures = { "alt_primary" },
    storage = { seat = "storage" },
    seats = { storage = { layout = "list", cap = 4 } },
    shielding = {
        { material = "lead", kg_per_m2 = 567 },
        { material = "steel", kg_per_m2 = 24 },
    },
    examine = {
        flavor = "A heavy steel carrying case lined with five centimeters of solid lead. "
            .. "Shut the lid to hold gamma rays from hot samples below two percent.",
    },
}

local actions: { action_rules.Action } = {}
for _, gesture in LID_GESTURES do
    actions[#actions + 1] = action_rules.gesture_use(
        "open_lid_" .. gesture,
        gesture,
        "lunatic/tfs:ui.affordance.open_lid",
        action_rules.fact("target.state", CLOSED)
    )
    actions[#actions + 1] = action_rules.gesture_use(
        "close_lid_" .. gesture,
        gesture,
        "lunatic/tfs:ui.desktop.close_lid",
        action_rules.fact("target.state", OPEN)
    )
end
content.actions = actions

if sim ~= nil then
    local function site_of(item: Handle): TileAddress?
        local at: Handle? = item
        for _ = 1, 8 do
            if at == nil then
                return nil
            end
            local tile = at.tile
            if tile ~= nil then
                return tile
            end
            at = sim.custody.holder(at)
        end
        return nil
    end

    local function sync_lid_shielding(box: Handle, is_open: boolean): ()
        if is_open then
            sim.radiation.set_resistance(box, { all = { ignore_mass = true } })
        else
            sim.radiation.clear_resistance(box)
        end
    end

    local function on_initialize(ev: EntityInitializeDonePayload): ()
        local box = ev.entity
        if ev.result == "done" and box.alive and box.state == OPEN then
            sync_lid_shielding(box, true)
        end
    end

    local function toggle_lid(ev: InteractionUsePayload): boolean | { replaced: boolean }
        local box = ev.subject
        if not box.alive then
            return { replaced = false }
        end
        local opening = box.state ~= OPEN
        sim.appearance.set_state({ entity = box, state = if opening then OPEN else CLOSED })
        sync_lid_shielding(box, opening)
        local at = site_of(box)
        if at ~= nil then
            sim.sound.play({ sound = if opening then "crate_open" else "crate_close", at = at })
        end
        return true
    end

    local behavior = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    behavior:handle("entity.initialize.done", { kind = "react" }, on_initialize)
    behavior:handle("interaction.use", { kind = "replace", route = "self" }, toggle_lid)
end

return content
