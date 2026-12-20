local ignition = require("@lib/ignition")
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
-- What a fitting burns off its own emergency cell: dull amber at a
-- quarter of the tube's reach and three quarters of the cell's fraction,
-- never under half (2 W off its internal 1.2 kJ cell). Distinct from
-- softly pulsing red deadly alarms.
local ON_STORE = table.freeze({
    color = "#C87A28",
    range_mul = 0.25,
    power_mul = 0.75,
    power_min = 0.5,
})

local LIGHT_FLAGS_FIELD = "lunatic/tfs:light_flags"

type LightFlags = {
    deadly: { string }?,
    unbreathable: { string }?,
    low_power: { string }?,
}
-- A tube on its way into a fitting: the fitting, the hand that fed it,
-- and whether it came out of a replacer.
type LightRefit = { fitting: Handle, user: Handle, replacer: boolean }
-- Where the fitting last heard it is drawing from (`flow.source.done`:
-- "grid", "store" or "none") and its cell's level at that edge.
type LightFeed = { source: string, level: number }
type LightSocketState = "ok" | "empty" | "broken" | "burned"
type LightState = {
    base: string?,
    base_power: number?,
    base_range: number?,
    base_watts: number?,
    flags: LightFlags?,
    source: string?,
    level: number?,
    socket: LightSocketState?,
}

local content = {
    id = "light",

    -- Empty hand: read the ceiling.

    -- Something arrived at the fixture in somebody's hand. `target` is
    -- that item.
}

-- THE FLAG STACK, and why it is a stack rather than a color.
--
-- A fitting is told about CONDITIONS, one at a time and by name -- the
-- air is deadly, the air cannot be breathed, the panel is down to its
-- cell -- and any number of them can stand at once. What it burns is
-- the worst of them (lib/netmsg.luau), and what it goes back to when
-- the last one clears is the color of the tube somebody screwed in.
--
-- So a fitting remembers three things and none of them is a picture:
-- `base`, `base_power` and `base_range`, which are the tube it has in
-- it; `flags`, one row per condition holding the set of ADDRESSES that
-- raised it; and `source` and `level`, where it last heard it draws
-- from. Colors and brightnesses are looked up fresh every time,
-- which is what makes a retune in `lib/netmsg.luau` reach every
-- fitting already burning one -- and what stops a light that has been
-- red since before somebody's edit from staying a shade nothing names
-- any more.
--
-- THE ROWS ARE KEYED BY EMITTER because a room can have two alarms on
-- it, and one of them finding its own patch of air breathable must not
-- take the other's word off the ceiling. It also bounds what a hostile
-- sibling can do to exactly the row it holds.
--
-- `base_power` and `base_range` are captured rather than assumed: a
-- fitting's own power and reach are what its prototype declares, a
-- mapper may one day vary them, and a flag clearing back to a literal
-- 1.0 would quietly re-tune every fitting that was not 1.0 to begin
-- with.
--
-- ON ITS OWN CELL the fitting burns dull amber unless an air alarm
-- hazard flag (`deadly` or `unbreathable`) outranks it; non-hazard
-- dimming (`low_power`) stays below the backup cell. The record is
-- written whole every time, each field nobody handed in carried over,
-- so a flag arriving, a tube being fitted and a source edge never drop
-- one another's state.
local function socket_of(self: Handle): LightSocketState
    local v: LightState? = sim.field.get(self, LIGHT_FLAGS_FIELD)
    return (v and v.socket) or "ok"
end

local function sync_picture(self: Handle, socket: LightSocketState, lit: boolean)
    local state = if socket == "ok" then (if lit then "on" else "off") else socket
    sim.appearance.set_state({ entity = self, state = state })
end

local function has_any_flags(flags: LightFlags): boolean
    return flags.deadly ~= nil or flags.unbreathable ~= nil or flags.low_power ~= nil
end

local function flag_holders(flags: LightFlags, name: string): { string }?
    if name == "deadly" then
        return flags.deadly
    elseif name == "unbreathable" then
        return flags.unbreathable
    elseif name == "low_power" then
        return flags.low_power
    end
    return nil
end

local function set_flag_holders(flags: LightFlags, name: string, held: { string }?)
    if name == "deadly" then
        flags.deadly = held
    elseif name == "unbreathable" then
        flags.unbreathable = held
    elseif name == "low_power" then
        flags.low_power = held
    end
end

local function relight(
    self: Handle,
    base: string?,
    flags: LightFlags?,
    base_power: number?,
    feed: LightFeed?,
    socket: LightSocketState?,
    existing: LightState?
)
    local v: LightState = existing or sim.field.get(self, LIGHT_FLAGS_FIELD) or {}
    base = base or v.base
    base_power = base_power or v.base_power
    local base_range = v.base_range
    local base_watts = v.base_watts
    local current_flags: LightFlags = flags or v.flags or ({} :: LightFlags)
    local source = if feed then feed.source else v.source
    local level = if feed then feed.level else v.level
    local next_socket: LightSocketState? = socket or v.socket
    if base == nil or base_power == nil or base_range == nil then
        -- The first word to a fitting nobody has spoken to yet: what it
        -- is burning NOW is the tube, because nothing has replaced it.
        local l = sim.light.read(self)
        base = base or (l and l.color)
        base_power = base_power or (l and l.power)
        base_range = base_range or (l and l.range)
        if base_watts == nil then
            base_watts = l and l.watts
        end
    end
    local stored_flags: LightFlags? = if has_any_flags(current_flags) then current_flags else nil
    sim.field.set({
        entity = self,
        key = LIGHT_FLAGS_FIELD,
        value = {
            base = base,
            base_power = base_power,
            base_range = base_range,
            base_watts = base_watts,
            flags = stored_flags,
            source = source,
            level = level,
            socket = next_socket,
        },
    })
    if feed ~= nil and (next_socket or "ok") == "ok" then
        sync_picture(self, "ok", feed.source ~= "none")
    end
    -- Priority order (highest to lowest):
    -- 1. Air alarm hazard (deadly pulsing red, unbreathable blue) — outranks
    --    everything, including the internal emergency cell.
    -- 2. APC powered, full or charging from live generation — full brightness.
    -- 3. APC powered, discharging or fed from discharging storage — dimmed.
    -- 4. Internal small battery only (`source == "store"`) — dull amber.
    -- `enabled` is deliberately absent: a shattered tube stays dark.
    local worst = netmsg.winner(current_flags)
    if worst ~= nil and worst.hazard then
        sim.light.set({
            entity = self,
            color = worst.color or base,
            range = base_range,
            power = worst.power,
            watts = if base_watts ~= nil then worst.watts else nil,
            pulse_period_s = worst.pulse_period_s or 0,
            pulse_min = worst.pulse_min,
        })
        return
    end
    if source == "store" then
        local scaled_power = ON_STORE.power_mul * (level or 1)
        sim.light.set({
            entity = self,
            color = ON_STORE.color,
            range = if base_range ~= nil then base_range * ON_STORE.range_mul else nil,
            power = if ON_STORE.power_min > scaled_power then ON_STORE.power_min else scaled_power,
            watts = if base_watts ~= nil then 0 else nil,
            pulse_period_s = 0,
        })
        return
    end
    local target_watts: number? = nil
    if base_watts ~= nil then
        target_watts = if worst ~= nil and worst.watts ~= nil then worst.watts else base_watts
    end
    sim.light.set({
        entity = self,
        color = if worst ~= nil and worst.color ~= nil then worst.color else base,
        range = base_range,
        power = if worst ~= nil then worst.power else base_power,
        watts = target_watts,
        pulse_period_s = if worst ~= nil then (worst.pulse_period_s or 0) else 0,
        pulse_min = if worst ~= nil then worst.pulse_min else nil,
    })
end

if sim ~= nil then
    -- The stack, on the fitting itself. `server` rather than `sight`:
    -- nothing draws it, the color it comes to is already on the wire
    -- as light, and the round record is where somebody asking why
    -- Medical was red goes looking.
    local emitter_list = {
        kind = "list",
        optional = true,
        item = { kind = "str", max_bytes = 64 },
        max_len = 64,
    }
    sim.define("entity_field", LIGHT_FLAGS_FIELD, {
        schema = {
            kind = "record",
            fields = {
                base = { kind = "str", optional = true, max_bytes = 32 },
                base_power = "float?",
                base_range = "float?",
                base_watts = "float?",
                flags = {
                    kind = "record",
                    optional = true,
                    fields = {
                        deadly = emitter_list,
                        unbreathable = emitter_list,
                        low_power = emitter_list,
                    },
                },
                source = { kind = "enum", optional = true, values = { "grid", "store", "none" } },
                level = "float?",
                socket = {
                    kind = "enum",
                    optional = true,
                    values = { "ok", "empty", "broken", "burned" },
                },
            },
        },
        replicate = "server",
    })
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
        local self = ev.self
        local v: LightState = sim.field.get(self, LIGHT_FLAGS_FIELD) or {}
        local raw_flags: LightFlags? = v.flags
        local name: string = ev.payload.flag
        local raw_held: { string }? = if raw_flags ~= nil then flag_holders(raw_flags, name) else nil
        local idx = if raw_held ~= nil then table.find(raw_held, ev.from) else nil
        local on = ev.payload.op == "set"
        if (idx ~= nil) == on then
            -- A repeat of what this sender already said. It relights
            -- nothing and writes nothing.
            return
        end
        local flags: LightFlags = {
            deadly = if raw_flags ~= nil and raw_flags.deadly then table.clone(raw_flags.deadly) else nil,
            unbreathable = if raw_flags ~= nil and raw_flags.unbreathable
                then table.clone(raw_flags.unbreathable)
                else nil,
            low_power = if raw_flags ~= nil and raw_flags.low_power
                then table.clone(raw_flags.low_power)
                else nil,
        }
        local held: { string } = flag_holders(flags, name) or {}
        if on then
            held[#held + 1] = ev.from
            set_flag_holders(flags, name, held)
        elseif idx ~= nil then
            table.remove(held, idx)
            set_flag_holders(flags, name, if #held > 0 then held else nil)
        end
        relight(self, v.base, flags, v.base_power, nil, nil, v)
    end)

    -- OFF THE GRID AND BACK. The engine decides where a fitting draws
    -- from -- the grid, its own cell, or nothing -- and says so on the
    -- edge; what it looks like on its cell is this file's.
    script_definition:handle("flow.source.done", { kind = "react" }, function(ev: FlowSourceDonePayload)
        relight(ev.subject, nil, nil, nil, { source = ev.source, level = ev.level })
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
            relight(fitting, TUBE_COLOR, nil, nil, nil, "ok")
            sync_picture(fitting, "ok", l ~= nil and l.lit)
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
            local socket = socket_of(self)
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
        local stored: LightState? = sim.field.get(self, LIGHT_FLAGS_FIELD)
        local socket: LightSocketState = (stored and stored.socket) or "ok"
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
        local v: LightState = stored or {}
        sim.field.set({
            entity = self,
            key = LIGHT_FLAGS_FIELD,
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
        sync_picture(self, "broken", l.lit)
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
