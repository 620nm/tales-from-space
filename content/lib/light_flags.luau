local netmsg = require("@lib/netmsg")

-- What a ceiling light burns, and why: its own tube, the conditions raised
-- over it and the store it falls back on (fixtures/light.luau). A room's air
-- reaches a fitting over its device network; that its circuit is low reaches
-- it from the box feeding it, on a network or not
-- (lib/power/area_power_panel.luau).
local light_flags = {}

light_flags.PROTOTYPE = "light"
-- On an area power box while the circuit it feeds runs on stored power.
light_flags.LOW = "lunatic/tfs:circuit_low"
-- Who holds a light's `low_power`: the one box feeding it, whichever it is.
local CIRCUIT = "circuit"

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

light_flags.FIELD = "lunatic/tfs:light_flags"

export type LightFlags = {
    deadly: { string }?,
    unbreathable: { string }?,
    low_power: { string }?,
}
-- Where the fitting last heard it is drawing from (`flow.source.done`:
-- "grid", "store" or "none") and its cell's level at that edge.
export type LightFeed = { source: string, level: number }
export type LightSocketState = "ok" | "empty" | "broken" | "burned"
export type LightState = {
    base: string?,
    base_power: number?,
    base_range: number?,
    base_watts: number?,
    flags: LightFlags?,
    source: string?,
    level: number?,
    socket: LightSocketState?,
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
-- raised it (`circuit` for the box feeding it); and `source` and
-- `level`, where it last heard it draws from. Colors and brightnesses
-- are looked up fresh every time, which is what makes a retune in `lib/netmsg.luau` reach every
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
function light_flags.socket_of(self: Handle): LightSocketState
    local v: LightState? = sim.field.get(self, light_flags.FIELD)
    return (v and v.socket) or "ok"
end

function light_flags.sync_picture(self: Handle, socket: LightSocketState, lit: boolean)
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

function light_flags.relight(
    self: Handle,
    base: string?,
    flags: LightFlags?,
    base_power: number?,
    feed: LightFeed?,
    socket: LightSocketState?,
    existing: LightState?
)
    local v: LightState = existing or sim.field.get(self, light_flags.FIELD) or {}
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
        key = light_flags.FIELD,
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
        light_flags.sync_picture(self, "ok", feed.source ~= "none")
    end
    -- Priority order (highest to lowest):
    -- 1. Air alarm hazard (deadly pulsing red, unbreathable blue) — outranks
    --    everything, including the internal emergency cell.
    -- 2. Area box powered, full or charging from live generation — full brightness.
    -- 3. Area box powered, discharging or fed from discharging storage — dimmed.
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

-- The flags with `holder`'s word on `name` raised (`on`) or dropped; nil when
-- that is how they stand already.
local function with_word(raw: LightFlags?, name: string, holder: string, on: boolean): LightFlags?
    local raw_held: { string }? = if raw ~= nil then flag_holders(raw, name) else nil
    local idx = if raw_held ~= nil then table.find(raw_held, holder) else nil
    if (idx ~= nil) == on then
        return nil
    end
    local flags: LightFlags = {
        deadly = if raw ~= nil and raw.deadly then table.clone(raw.deadly) else nil,
        unbreathable = if raw ~= nil and raw.unbreathable then table.clone(raw.unbreathable) else nil,
        low_power = if raw ~= nil and raw.low_power then table.clone(raw.low_power) else nil,
    }
    local held: { string } = flag_holders(flags, name) or {}
    if on then
        held[#held + 1] = holder
    elseif idx ~= nil then
        table.remove(held, idx)
    end
    set_flag_holders(flags, name, if #held > 0 then held else nil)
    return flags
end

-- Raises (`on`) or drops `holder`'s word that `name` stands over a fitting.
-- A repeat relights nothing and writes nothing.
function light_flags.hold(self: Handle, name: string, holder: string, on: boolean): ()
    local v: LightState = sim.field.get(self, light_flags.FIELD) or {}
    local flags = with_word(v.flags, name, holder, on)
    if flags ~= nil then
        light_flags.relight(self, v.base, flags, v.base_power, nil, nil, v)
    end
end

-- `flow.source.done`: where the fitting draws from now, and the box behind
-- it. A fitting is as low as the box feeding it and no other, so one moved to
-- another circuit, or left by a box taken down, drops the old box's word.
function light_flags.refeed(self: Handle, feed: LightFeed): ()
    local v: LightState = sim.field.get(self, light_flags.FIELD) or {}
    local store = sim.flow.store(self)
    local box = if store ~= nil then store.bridge else nil
    local low = box ~= nil and box.alive and sim.field.get(box, light_flags.LOW) == true
    local flags = with_word(v.flags, "low_power", CIRCUIT, low)
    light_flags.relight(self, v.base, flags, v.base_power, feed, nil, v)
end

-- A box feeding lights says its circuit runs on stored power, or no longer
-- does: on the box, for a light that comes to it later, and to each it feeds.
function light_flags.set_low(box: Handle, on: boolean): ()
    if on then
        sim.field.set({ entity = box, key = light_flags.LOW, value = true })
    else
        sim.field.clear({ entity = box, key = light_flags.LOW })
    end
    for _, consumer in sim.flow.fed(box) do
        if consumer.prototype == light_flags.PROTOTYPE then
            light_flags.hold(consumer, "low_power", CIRCUIT, on)
        end
    end
end

function light_flags.register(): ()
    sim.define("entity_field", light_flags.LOW, { schema = "bool", replicate = "server" })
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
    sim.define("entity_field", light_flags.FIELD, {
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
end

return light_flags
