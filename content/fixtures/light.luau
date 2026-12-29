local ignition = require("@lib/ignition")
local light_flags = require("@lib/light_flags")
local light_page = require("@lib/light_page")
local light_program = require("@lib/light_program")
local research_awards = require("@lib/research/awards")

-- The ceiling light: what is in its socket, what a tube or a replacer does to
-- that socket, and what happens when somebody swings something at the glass. No
-- tool carries a list of the fixtures it can fix; tg dispatches the same way,
-- through `/obj/machinery/light/item_interaction` (light.dm:386). What a good
-- tube burns is its program's (lib/light_flags.luau).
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
-- Held to a light it is the way into its program, never a blow at the glass
-- (items/electronics/laptop.luau answers the click, open or shut).
local LAPTOP = "laptop"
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

    -- The stock look comes from the program a light is made with, so the first
    -- one made hands it over. A failure here would destroy the light, and nothing
    -- in it raises.
    script_definition:handle("entity.initialize.done", { kind = "react" }, function(ev)
        light_program.remember_stock(ev.entity)
        light_flags.initialize_socket(ev.entity)
    end)
    script_definition:handle("link.message.done", { kind = "react" }, light_flags.heed)
    script_definition:handle(
        "interaction.act",
        { kind = "replace", route = "act" },
        light_page.on_act
    )

    -- The engine decides where a fitting draws from -- the grid, its own cell, or
    -- nothing -- and says so on the edge, and when another box takes it over.
    script_definition:handle("flow.source.done", { kind = "react" }, function(ev)
        light_flags.refeed(ev.subject, ev.source, ev.previous)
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
            local at = fitting.tile
            light_flags.fit_tube(fitting, TUBE_COLOR)
            if refit.replacer then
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
            research_awards.grant("eng_light_refit", {
                actor = refit.user,
                site = at,
                target_key = tostring(fitting),
            })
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
        if target.prototype == LAPTOP then
            return false
        end
        local l = sim.light.read(self)
        if l == nil then
            return true
        end
        local socket = light_flags.socket_of(self)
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
        light_flags.shatter(self, l.lit)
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
