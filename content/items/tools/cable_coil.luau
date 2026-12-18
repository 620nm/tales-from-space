local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local pipe_layer_cycle = require("@lib/pipe_layer_cycle")

-- Repairs what the wirecutters undo, on whichever of the station's
-- three power lines you have the coil set to.
--
-- A reel is 30 lengths, tg's coil size. That count is what lets a
-- machine frame ask for five of them: wiring an assembly is a
-- structure transition, and transitions spend stacks.
--
-- Laying cable is NOT a structure transition -- there is nothing on the
-- tile that owns the answer -- so it stays an interaction.use handler, which the
-- interpreter falls through to when no table names this item.
--
-- Cable goes UNDER the deck, so the tile has to be open -- the same rule
-- pipe.luau states, and for the same tg reason (a covered turf hides its
-- contents: code/game/turfs/turf.dm:503-506). Unlike the cutters, this
-- refusal SPEAKS: you are placing something you are holding onto a floor
-- you can see, so the message describes the floor and gives away nothing
-- about what may already be buried.
--
-- THE LINES. tg has three cable layers, and they are the real thing:
-- connection is gated on the layer bitflag and nothing else
-- (cable.dm:121), so three cables can share a tile and be three
-- separate circuits. The colors are a mnemonic for the layer, not a
-- mechanism -- tg's own names for them are "Red/Yellow/Blue Power
-- Line" (__DEFINES/power.dm:5,8,11), and its coil recolors itself to
-- match whichever layer you picked (cable.dm:596,602,608).
--
-- THE HUBS. tg's coil also lays a multi-z cable hub (cable.dm:585,
-- 620-628; power/multiz.dm:1-12), the one fitting that joins the hub
-- stacked directly above or below it. One channel per hub -- a divergence
-- from tg's all-layer hub -- so each line has its own, and a hub costs one
-- length like any other piece. tg picks it from the radial menu; here the
-- same dial carries it after the three lines.
local LINES = {
    { channel = "l1", kind = "cable", name = "the red power line" },
    { channel = "l2", kind = "cable", name = "the yellow power line" },
    { channel = "l3", kind = "cable", name = "the blue power line" },
    { channel = "l1", kind = "hub", name = "the red multi-level cable hub" },
    { channel = "l2", kind = "hub", name = "the yellow multi-level cable hub" },
    { channel = "l3", kind = "hub", name = "the blue multi-level cable hub" },
}
-- Dial index to the next one: yellow, blue, red, then the hubs in the
-- same order, then round again.
local NEXT_SETTING: { [number]: number } = { [1] = 2, [2] = 0, [0] = 4, [4] = 5, [5] = 3, [3] = 1 }

local content = {
    id = "cable_coil",
    category = "tools/engineering",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.cable_coil.name",
    name = "cable coil",
    sprite = "coil",
    inhand_sprite = { "held_coil_l", "held_coil_r" },
    stack = 30,
    -- Six settings, minted on the second: tg's coil defaults to
    -- CABLE_LAYER_2 (cable.dm:513), which is the line the shipped
    -- station runs its backbone on.
    modes = 6,
    mode = 1,
    gestures = pipe_layer_cycle.GESTURES,
    -- tg's "Use it in hand to change the layer you are placing on"
    -- (cable.dm:529). tg pops a radial menu there (cable.dm:589); we
    -- have no radial widget, so this cycles and says where it landed,
    -- which is the same information in one keypress instead of two.
}

content.actions = {
    action_rules.primary("lay_cable", action_rules.exposed_deck("power")),
    action_rules.self_use("set_layer"),
    pipe_layer_cycle.shift_row(),
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    script_definition:handle("interaction.use", { kind = "replace", route = "self" }, function(ev)
        local self, user = ev.subject, ev.actor
        local dial = assert(sim.mode.read(self))
        local next_index = assert(NEXT_SETTING[dial.index])
        sim.mode.set({ entity = self, mode = next_index })
        sim.message.send({
            recipient = user,
            message = sim.msg("lunatic/tfs:items.cable_coil.set", {
                line = LINES[next_index + 1].name,
            }),
        })
        return true
    end)
    script_definition:handle("interaction.use", { kind = "replace", route = "use" }, function(ev)
        if ev.claim ~= nil and ev.claim.entity ~= nil then
            return { replaced = false }
        end
        local self, user, at, choice = ev.subject, ev.actor, ev.at, ev.choice
        local _choice = choice
        local line = LINES[assert(sim.mode.read(self)).index + 1]
        if not sim.conduit_installable(at, "power", line.channel, line.kind) then
            return { replaced = false }
        end
        sim.message.send({
            recipient = user,
            message = sim.msg("lunatic/tfs:items.cable_coil.you_start_laying_cable", {}),
        })
        sim.spawn_task(user, function()
            if sim.do_after(user, 1.0, {}) == "interrupted" then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.cable_coil.you_stop_laying_cable", {}),
                })
                return true
            end
            -- The same question again at the end: while you worked, another
            -- engineer may have cabled this very tile. The dial is asked
            -- again too -- a do_after is a whole second, and nothing stops
            -- you turning it mid-job.
            line = LINES[assert(sim.mode.read(self)).index + 1]
            if not sim.conduit_installable(at, "power", line.channel, line.kind) then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.cable_coil.taken", {
                        line = line.name,
                    }),
                })
                return true
            end
            sim.conduit.place({
                at = at,
                conduit = "power",
                channel = line.channel,
                kind = line.kind,
                facing = 15,
                material = self,
                count = 1,
            })
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.cable_coil.laid", {
                    line = line.name,
                }),
            })
        end)
        return true
    end)
end

return content
