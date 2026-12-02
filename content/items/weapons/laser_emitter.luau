local action_rules = require("@lib/action_rules")
local physical_profiles = require("@lib/physical_profiles")

local RANGE = 7
local DAMAGE = 20
local COOLDOWN_SECONDS = 0.3

local content = {
    id = "laser_emitter",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.laser_emitter.name",
    name = "laser emitter",
    sprite = "micro_laser",
    category = "weapons",
    uses = 2,
    actions = { action_rules.primary("fire_laser", action_rules.kind("player")) },
    ranged_use = {
        range = RANGE,
        effect = "muzzle_bullet",
        visual_layer = "effects",
        cooldown_seconds = 0,
        launch_interval_seconds = 0,
        sound = "defib_zap",
        crossing = "beam",
    },
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    script_definition:handle("interaction.use", { kind = "replace", route = "use" }, function(ev)
        local primary = ev.target
        if ev.claim ~= nil and ev.claim.entity ~= nil then
            primary = ev.claim.entity
        end
        if primary == nil or sim.body.read(primary) == nil then
            return true
        end

        local ok, found = pcall(sim.aimed_attack.targets, {
            source = ev.subject,
            primary = primary,
            reach = RANGE,
            radius = 0,
        })
        local listed = false
        if ok and type(found) == "table" then
            for _, candidate in ipairs(found) do
                if candidate == primary then
                    listed = true
                    break
                end
            end
        end
        if not listed then
            return true
        end

        sim.aimed_attack.fire({
            source = ev.subject,
            primary = primary,
            reach = RANGE,
            radius = 0,
            cooldown_group = "laser_emitter",
            cooldown_seconds = COOLDOWN_SECONDS,
            ammo_cost = 1,
            targets = {
                {
                    target = primary,
                    hit = true,
                    amounts = { burn = DAMAGE },
                    aim = sim.zone(ev.actor),
                },
            },
            report = { fired = true },
        })
        return true
    end)
end

return content
