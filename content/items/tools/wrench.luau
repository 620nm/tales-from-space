local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
type Removal = { item: string, start: string, done: string }
local PIPE_START = "lunatic/tfs:items.wrench.you_start_unwrenching_the_pipe"
local PIPE_DONE = "lunatic/tfs:items.wrench.the_pipe_comes_free"
local REMOVALS: { [string]: Removal } = {
    standard = { item = "pipe", start = PIPE_START, done = PIPE_DONE },
    radiator_pipe = { item = "radiator_pipe", start = PIPE_START, done = PIPE_DONE },
    spine = {
        item = "deck_spine",
        start = "lunatic/tfs:items.wrench.loosen_spine",
        done = "lunatic/tfs:items.wrench.remove_spine",
    },
    hatch = {
        item = "deck_hatch",
        start = "lunatic/tfs:items.wrench.loosen_hatch",
        done = "lunatic/tfs:items.wrench.remove_hatch",
    },
}
table.freeze(REMOVALS)

-- Anchors and unanchors. A girder bolts to the deck under it (4 s,
-- tg's rate) and comes loose the same way -- and a loose girder is one
-- a crewmate can shove across the room, which is the whole reason the
-- distinction is worth having.
--
-- The same wrench pulls plumbing. That is not a second job bolted on:
-- in tg a pipe IS wrenched down, so unwrenching it is the same motion,
-- and a length that comes up gives back a length you can lay again.
-- Anything the run was holding goes into the room you are standing in,
-- which is why an engineer opens the shutoff before touching a charged
-- line.
--
-- ONE PULL, ONE LENGTH -- the wirecutters' rule, for the same reason.
-- The client alpha-tests the actual conduit art and names the clicked run;
-- a Spine or Hatch click resolves to canonical pipe/l1, so one pull returns
-- one fitting. The server validates that exact target before dispatch and
-- again when applying the cut.
--
-- Structures claim a click before this handler ever runs, so a wrench on a
-- girder still bolts the girder; this only sees tiles nothing else
-- wanted.
--
-- And it only reaches plumbing the deck is not covering. A finished
-- floor tile hides its subfloor outright: in tg an intact turf's
-- levelupdate() sends COMSIG_OBJ_HIDE (code/game/turfs/turf.dm:503-506)
-- and the pipe sits at UNDERFLOOR_HIDDEN (code/__DEFINES/turfs.dm:50-54;
-- atmospherics registers for the signal in code/modules/atmospherics/
-- machinery/atmosmachinery.dm:135-145, `var/hide = TRUE` on line 38), so
-- the click never resolves against the pipe at all. Hence "pass" and NO
-- message: a run you cannot see is a run the game must not mention, and
-- "you can't reach the pipe" would be a probe for buried cable. Pry the
-- tile up and the same click works.
local content = {
    id = "wrench",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.wrench.name",
    name = "wrench",
    sprite = "wrench",
    inhand_sprite = { "held_wrench_l", "held_wrench_r" },
    stowed_sprite = "belt_wrench",
    -- tg wrench.dm:20-21.
    pickup_sound = "wrench_pickup",
    drop_sound = "wrench_drop",
    tool = "wrench",
    -- A named loose pipe is the wrench's target, not a request to pick it
    -- up. Anything else still returns "pass" and keeps the ordinary pickup
    -- behavior (tg `/obj/item/pipe/wrench_act`, construction.dm:268-312).
    acts_on_items = true,
}

content.actions = {
    action_rules.primary("unfasten_pipe", action_rules.conduit("pipe")),
    action_rules.primary("fasten_pipe", {
        all = {
            action_rules.kind("item"),
            action_rules.fact("target.proto", "pipe"),
            action_rules.fact("target.conduit_installable", "pipe"),
        },
    }),
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    script_definition:handle("interaction.use", { kind = "replace", route = "use" }, function(ev)
        local user, at, x, y, choice = ev.actor, ev.at, ev.at.x, ev.at.y, ev.choice
        local target = ev.claim
        local _x, _y, _choice = x, y, choice
        if target ~= nil and target.kind == "item" then
            local pipe = target.entity
            if pipe.prototype ~= "pipe" then
                return { replaced = false }
            end
            local px, py = pipe.tile.x, pipe.tile.y
            if px ~= x or py ~= y then
                return { replaced = false }
            end
            local mode = sim.mode.read(pipe)
            if mode == nil then
                return { replaced = false }
            end
            local channel = "l" .. tostring(mode.index + 1)
            if not sim.conduit_installable(x, y, "pipe", channel, "standard") then
                return { replaced = false }
            end
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.wrench.you_start_fastening_the_pipe", {}),
            })
            sim.spawn_task(user, function()
                if sim.do_after(user, 1.0, {}) == "interrupted" then
                    sim.message.send({
                        recipient = user,
                        message = sim.msg(
                            "lunatic/tfs:items.wrench.you_stop_fastening_the_pipe",
                            {}
                        ),
                    })
                    return true
                end
                -- Revalidate this exact atom, not whichever pipe is now first
                -- on the tile. It may have been picked up or moved while the
                -- wrench was turning, and its per-instance layer may have
                -- changed too.
                if pipe.prototype ~= "pipe" then
                    return true
                end
                px, py = pipe.tile.x, pipe.tile.y
                if px ~= x or py ~= y then
                    return true
                end
                mode = sim.mode.read(pipe)
                if mode == nil then
                    return true
                end
                channel = "l" .. tostring(mode.index + 1)
                if not sim.conduit_installable(x, y, "pipe", channel, "standard") then
                    return true
                end
                sim.conduit.place({
                    at = at,
                    conduit = "pipe",
                    channel = channel,
                    kind = "standard",
                    facing = 15,
                    material = pipe,
                    count = 1,
                })
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.wrench.you_fasten_the_pipe", {}),
                })
                sim.sound.play({ sound = "ratchet", at = at })
            end)
            return true
        end
        if target == nil or target.kind ~= "conduit" then
            return { replaced = false }
        end
        local instance = target.instance
        local conduit = sim.conduit.read(x, y, instance)
        if conduit == nil or conduit.conduit ~= "pipe" or not sim.conduit_accessible(x, y, instance) then
            return { replaced = false }
        end
        local removal = REMOVALS[conduit.kind]
        if removal == nil then
            return { replaced = false }
        end
        sim.message.send({
            recipient = user,
            message = sim.msg(removal.start, {}),
        })
        sim.spawn_task(user, function()
            if sim.do_after(user, 1.0, {}) == "interrupted" then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.wrench.you_stop_unwrenching", {}),
                })
                return true
            end
            if not sim.conduit_accessible(x, y, instance) then
                return true
            end
            sim.sound.play({ sound = "ratchet", at = at })
            sim.conduit.remove({
                at = at,
                instance = instance,
                return_item = removal.item,
            })
            sim.message.send({
                recipient = user,
                message = sim.msg(removal.done, {}),
            })
        end)
        return true
    end)
end

return content
