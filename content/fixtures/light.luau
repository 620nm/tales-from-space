local ignition = require("@lib/ignition")
local light_flags = require("@lib/light_flags")
local netmsg = require("@lib/netmsg")

-- The ceiling light. It knows three things about itself, and they are
-- all things only IT could know: what is in its socket, what a tube or
-- a replacer does to that socket, and what happens when somebody swings
-- something at the glass. No tool carries a list of the fixtures it can
-- fix (docs/CONSTRUCTION.md — the tool is equipment, the target is the
-- expert); tg dispatches the same way, through
-- `/obj/machinery/light/item_interaction` (light.dm:386).
--
-- The engine owns the half a script must not: whether a socket state
-- emits, what the room then looks like, and who is told about it.
--
-- One deliberate divergence from tg: there, hitting a fixture with an
-- ordinary item damages it and enough damage breaks the tube. We have
-- no machine integrity yet, so one swing shatters it. The ledger names
-- who swung.
-- What a fresh tube burns. tg's own default fluorescent white
-- (LIGHT_COLOR_DEFAULT "#f3fffa", code/__DEFINES/colors.dm:254; it is
-- /obj/machinery/light's `bulb_colour`, light.dm:24-28). It lives here
-- because the FITTING is what knows what went into it — the engine
-- ships no color but white, and a tube is a game word.
local TUBE_COLOR = "#F3FFFA"
-- A tube on its way into a fitting: the fitting, the hand that fed it,
-- and whether it came out of a replacer.
type LightRefit = { fitting: Handle, user: Handle, replacer: boolean }
local content = {
    id = "light",

    -- Empty hand: read the ceiling.

    -- Something arrived at the fixture in somebody's hand. `target` is
    -- that item.
}

if sim ~= nil then
    light_flags.register()
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })

    -- WHAT A FITTING LISTENS TO: `parent` and `sibling`, and nothing
    -- else. That is the panel feeding it and everything else that
    -- panel feeds, which is precisely the room. A `child` would be
    -- something joined to a light and nothing can be; a `grandchild`
    -- or a `sibling_child` is another room's plant reaching across a
    -- router, and one room's air alarm has no business dimming another
    -- room's corridor (docs/luau-api/devices.md).
    --
    -- The payload is checked before it is believed. It arrived over a
    -- network, which is exactly where a table turns up claiming to be
    -- something it is not.
    script_definition:handle("link.message.done", { kind = "react" }, function(ev)
        if ev.relation ~= "parent" and ev.relation ~= "sibling" then
            return
        end
        if not netmsg.is_light_flag(ev.payload) then
            return
        end
        light_flags.hold(ev.self, ev.payload.flag, ev.from, ev.payload.op == "set")
    end)

    -- OFF THE GRID AND BACK. The engine decides where a fitting draws
    -- from -- the grid, its own cell, or nothing -- and says so on the
    -- edge, and when another box takes it over; what it looks like on its
    -- cell, and under a box on stored power, is lib/light_flags.luau's.
    script_definition:handle("flow.source.done", { kind = "react" }, function(ev: FlowSourceDonePayload)
        light_flags.refeed(ev.subject, { source = ev.source, level = ev.level })
    end)

    -- A REFIT LANDS. The tube or the replacer's charge is spent first and
    -- the fitting relit only once it was: a consume an exchange holds
    -- spends nothing, and a fitting must not come back burning a tube
    -- nobody gave it. `issued_by_me = true` routes our own consumes back
    -- to this fixture's behavior, correlated by the token id.
    local next_refit_id = 0
    local refits: { [number]: LightRefit } = {}
    script_definition:handle(
        "item.consume.done",
        { kind = "react", issued_by_me = true },
        function(ev: ItemConsumeDonePayload)
            local id = ev.token
            if type(id) ~= "number" then
                return
            end
            local refit = refits[id]
            refits[id] = nil
            if refit == nil or ev.result ~= "done" or not refit.fitting.alive then
                return
            end
            local fitting = refit.fitting
            -- The tube is the new base, and a fitting refitted under a
            -- standing flag comes back burning that flag rather than
            -- fluorescent white for a pass.
            local l = sim.light.read(fitting)
            sim.light.set({ entity = fitting, enabled = true, color = TUBE_COLOR })
            light_flags.relight(fitting, TUBE_COLOR, nil, nil, nil, "ok")
            light_flags.sync_picture(fitting, "ok", l ~= nil and l.lit)
            if refit.replacer then
                local at = fitting.tile
                if at ~= nil then
                    sim.sound.play({ sound = "click", at = at })
                end
                sim.message.send({
                    recipient = refit.user,
                    message = sim.msg("lunatic/tfs:fixtures.light.you_replace_the_light_tube", {}),
                })
            else
                sim.message.send({
                    recipient = refit.user,
                    message = sim.msg("lunatic/tfs:fixtures.light.you_fit_the_new_tube", {}),
                })
            end
        end
    )

    script_definition:handle(
        "interaction.use",
        { kind = "replace", route = "interact" },
        function(ev)
            local self, user = ev.subject, ev.actor
            local l = sim.light.read(self)
            if l == nil then
                return true
            end
            local socket = light_flags.socket_of(self)
            if socket == "broken" then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:fixtures.light.the_tube_is_shattered_in", {}),
                })
            elseif socket == "empty" then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:fixtures.light.the_fitting_is_empty", {}),
                })
            elseif socket == "burned" then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:fixtures.light.the_tube_is_burned_out", {}),
                })
            elseif l.lit then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:fixtures.light.the_light_is_on", {}),
                })
            else
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:fixtures.light.the_light_is_dark_its", {}),
                })
            end
            return true
        end
    )
    script_definition:handle("attack.swing", { kind = "replace", route = "attack" }, function(ev)
        local self, user, target = ev.implement, ev.actor, ev.target
        local l = sim.light.read(self)
        if l == nil then
            return true
        end
        local stored: light_flags.LightState? = sim.field.get(self, light_flags.FIELD)
        local socket: light_flags.LightSocketState = (stored and stored.socket) or "ok"
        local id = target.prototype

        if id == "light_replacer" then
            if socket == "ok" then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:fixtures.light.there_is_already_a_good", {}),
                })
                return true
            end
            -- tg's Use(): no charges, no work, and it says so
            -- (lightreplacer.dm:259).
            if (target.uses or 0) <= 0 then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:fixtures.light.the_replacer_is_empty", {}),
                })
                return true
            end
            -- The replacer carries tubes, so the fitting comes back
            -- burning what a tube burns — a warm bulb fitting serviced
            -- out of a janitor's device turns fluorescent, exactly as
            -- it would if you did it in a real corridor. The relight
            -- waits for the charge to be spent (above).
            next_refit_id += 1
            local token = next_refit_id
            target:consume(token)
            refits[token] = { fitting = self, user = user, replacer = true }
            return true
        end

        if id == "light_tube" then
            if socket == "ok" then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:fixtures.light.there_is_already_a_tube", {}),
                })
                return true
            end
            -- Spent, not destroyed: a tube that went into a fitting is
            -- work and reads `ItemConsumed`, where `sim.entity.despawn`
            -- would file it as loss. The relight waits for the spend.
            next_refit_id += 1
            local token = next_refit_id
            target:consume(token)
            refits[token] = { fitting = self, user = user, replacer = false }
            return true
        end

        if id == "light_bulb" then
            -- tg light.dm:396, verbatim in spirit: the fitting takes
            -- what the fitting takes.
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:fixtures.light.this_type_of_light_requires", {}),
            })
            return true
        end

        -- Anything else is a blow. tg refuses to re-break glass that is
        -- already gone (break_light_tube, light.dm:689).
        if socket == "broken" or socket == "empty" then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:fixtures.light.there_is_nothing_left_in", {}),
            })
            return true
        end
        local v: light_flags.LightState = stored or {}
        sim.field.set({
            entity = self,
            key = light_flags.FIELD,
            value = {
                base = v.base,
                base_power = v.base_power,
                base_range = v.base_range,
                base_watts = v.base_watts,
                flags = v.flags,
                source = v.source,
                level = v.level,
                socket = "broken",
            },
        })
        sim.light.set({ entity = self, enabled = false })
        light_flags.sync_picture(self, "broken", l.lit)
        local tile = self.tile
        sim.sound.play({ sound = "glass_break", at = tile })
        -- Only a tube that was on sparks when it breaks (tg light.dm:690-702).
        if l.lit then
            ignition.spark(tile)
        end
        sim.message.send({
            recipient = user,
            message = sim.msg("lunatic/tfs:fixtures.light.you_smash_the_light_tube", {}),
        })
        return true
    end)
end

return content
