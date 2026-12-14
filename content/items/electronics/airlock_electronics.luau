-- A door circuit: in hand it opens a panel choosing which grant the leaf
-- it goes into asks for, the name that leaf takes and the sides anyone may
-- open it from (tg code/game/machinery/doors/airlock_electronics.dm:1-122).
-- tg's multi-grant control is not ported: a placement holds one access word.
local action_rules = require("@lib/action_rules")
local airlock_electronics = require("@lib/access/airlock_electronics")
local physical_profiles = require("@lib/physical_profiles")
local windoor_assembly = require("@lib/access/windoor_assembly")
local ui_label = require("@lib/ui_label")

local content = {
    id = airlock_electronics.PROTOTYPE,
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.airlock_electronics.name",
    name = "airlock electronics",
    sprite = "airlock_electronics",
    inhand_sprite = { "held_board_l", "held_board_r" },
    category = "machine components",
    interaction_labels = {
        self = { label = "lunatic/tfs:ui.affordance.view_interface" },
    },
    actions = { action_rules.self_use("view_interface") },
}

if sim ~= nil then
    airlock_electronics.register()
    local definition = sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    local ACTIONS: { [string]: number } = { [airlock_electronics.RENAME] = airlock_electronics.NAME_MAX }
    local LABELS: { [string]: ui_label.PackLabel } = {
        [airlock_electronics.RENAME] = ui_label.pack("lunatic/tfs:items.airlock_electronics.door_name"),
    }
    for _, choice in airlock_electronics.CHOICES do
        ACTIONS[choice.action] = 0
        LABELS[choice.action] = ui_label.pack(choice.label)
    end
    for _, side in airlock_electronics.SIDE_CHOICES do
        ACTIONS[side.action] = 0
        LABELS[side.action] = ui_label.pack(side.label)
    end

    -- Fields written this turn read back next turn, so the view takes the config.
    local function view_of(config: airlock_electronics.ElectronicsConfig): { [string]: any }
        local choice = airlock_electronics.choice(config.access)
        local view: { [string]: any } = { labels = LABELS }
        if choice ~= nil then
            view.access = ui_label.pack(choice.status)
        end
        if config.name ~= "" then
            view.name = { plain = config.name }
        end
        for _, side in airlock_electronics.SIDE_CHOICES do
            if airlock_electronics.has_side(config.free, side.dir) then
                view[side.action] = ui_label.pack(side.status)
            end
        end
        return view
    end

    local function open(ev: InteractionUsePayload): boolean
        ui.open({
            viewer = ev.actor,
            owner = ev.subject,
            view = view_of(airlock_electronics.read(ev.subject)),
            actions = ACTIONS,
        })
        return true
    end

    -- tg's `hands_state` (airlock_electronics.dm:44-45): only the holder edits it.
    local function act(ev: InteractionActPayload): boolean | { replaced: boolean }
        local board = ev.subject
        if ev.channel ~= nil then
            return { replaced = false }
        end
        if sim.custody.holder(board) ~= ev.actor then
            return true
        end
        local config = airlock_electronics.read(board)
        if ev.action == airlock_electronics.RENAME then
            local name = airlock_electronics.clean_name(ev.value)
            if name == nil then
                return true
            end
            config.name = name
        else
            local picked: string? = nil
            for _, choice in airlock_electronics.CHOICES do
                if choice.action == ev.action then
                    picked = choice.word
                end
            end
            local toggled: string? = nil
            for _, side in airlock_electronics.SIDE_CHOICES do
                if side.action == ev.action then
                    toggled = side.dir
                end
            end
            if picked ~= nil then
                config.access = picked
            elseif toggled ~= nil then
                config.free = airlock_electronics.toggle_side(config.free, toggled)
            else
                return { replaced = false }
            end
        end
        if not airlock_electronics.write(board, config) then
            sim.message.send({
                recipient = ev.actor,
                message = sim.msg("lunatic/tfs:items.airlock_electronics.not_saved", {}),
            })
            return true
        end
        ui.update_all({ owner = board, view = view_of(config), actions = ACTIONS })
        return true
    end

    definition:handle("interaction.use", { kind = "replace", route = "self" }, open)
    definition:handle("interaction.act", { kind = "replace", route = "act" }, act)
    definition:handle("entity.spawn.done", { kind = "react" }, airlock_electronics.dress)
    definition:handle("item.consume.done", { kind = "react" }, windoor_assembly.installed)
end

return content
