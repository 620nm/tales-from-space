local physical_profiles = require("@lib/physical_profiles")
local residue_kinds = require("@lib/residue_kinds")

-- A frag-grenade shrapnel pellet: tg's shrapnel force and ricochets
-- (code/modules/projectiles/projectile/bullets/shrapnel.dm:32,36), flown
-- through the engine's generic `sim.entity.launch` flight primitive.
-- Spawned by `lib/blast.luau` with a `"x,y,z"` target token; `entity.spawn.done`
-- launches it, a body strike (`lib/impact.luau`) despawns it with no floor
-- residue, and an unblocked landing deposits one shard count and despawns it.
local SHRAPNEL_SPEED_TPS = 20
local SHRAPNEL_RANGE = 10
local SHRAPNEL_BOUNCES = 2
local SHRAPNEL_KEEP_PER_TILE = 0.95

local content = {
    id = "shrapnel",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.shrapnel.name",
    name = "shrapnel",
    sprite = "shrapnel",
    no_spin = true,
    throw_force = 14,
    crossing = "thrown",
    category = "weapons",
    examine = {
        flavor = "A jagged steel fragment torn off a grenade casing.",
    },
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    script_definition:handle("entity.spawn.done", { kind = "react" }, function(ev)
        if ev.result ~= "done" or ev.entity == nil or ev.at == nil then
            return
        end
        if type(ev.token) ~= "string" then
            return
        end
        local sx, sy, sz = string.match(ev.token, "^(-?%d+),(-?%d+),(-?%d+)$")
        if sx == nil or sy == nil or sz == nil then
            return
        end
        local tx, ty, tz = tonumber(sx), tonumber(sy), tonumber(sz)
        if tx == nil or ty == nil or tz == nil then
            return
        end
        local toward = sim.map_tile(ev.at, tx, ty, tz)
        if toward == nil then
            sim.entity.despawn({ entity = ev.entity })
            return
        end
        sim.entity.launch({
            entity = ev.entity,
            toward = toward,
            speed_tps = SHRAPNEL_SPEED_TPS,
            range = SHRAPNEL_RANGE,
            bounces = SHRAPNEL_BOUNCES,
            keep_per_tile = SHRAPNEL_KEEP_PER_TILE,
            reason = "shrapnel",
        })
    end)

    script_definition:handle("entity.launch.done", { kind = "react" }, function(ev)
        if ev.result ~= "done" then
            sim.entity.despawn({ entity = ev.entity })
        end
    end)

    script_definition:handle("throw.land.done", { kind = "react", route = "land" }, function(ev)
        if ev.at ~= nil then
            sim.residue.deposit({
                at = ev.at,
                kind = residue_kinds.shard_kind,
                amount = 1,
            })
        end
        sim.entity.despawn({ entity = ev.entity })
    end)
end

return content
