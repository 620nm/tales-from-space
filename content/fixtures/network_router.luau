local device_link = require("@lib/device_link")
local native_panel = require("@lib/native_panel")
local radio_relay = require("@lib/radio_relay")

-- The network router's one sentence, which is the access point's one
-- sentence with a different noun in it (fixtures/access_point.luau
-- explains why this is all there is, and lib/device_link.luau is where the
-- sentence itself lives).
--
-- Everything a player DOES to a router is native panel work, and who
-- hears whom is the shape of the forest and nothing else -- neither of
-- those is a handler's business (docs/DEVICES.md §5, §9).
--
-- A ROOT CARRIES HUBS. That is the whole of what this file knows that
-- the access point's does not: a router accepts access points and never
-- devices, so the word its line counts in is the access point's name
-- rather than the general one.
local content = {
    id = "network_router",
}

local NOUN = "router"
local MEMBER = "access point"

-- One directly joined access point and what its unit's yellow lamp is doing.
-- `seen` is the member's `passed_up` count at the last look; `lit` and `gap`
-- are the two halves of a blink.
type Unit = {
    mac: string,
    online: boolean,
    seen: number,
    phase: "idle" | "lit" | "gap",
    waiting: number,
}

local UNITS = "lunatic/tfs:router_units"
local LAMPS = "lunatic/tfs:router_lamps"
local SCREEN = "network_router_screen"
-- The rack has eight units; a ninth access point and later light nothing.
-- They count down the left column, then the right.
local UNIT_NAMES = table.freeze({ "l1", "l2", "l3", "l4", "r1", "r2", "r3", "r4" })
-- Half a blink: on this long, then off this long. The rack looks at its
-- members once a half, so its cost does not follow the traffic.
local HALF_BLINK_SECONDS = 0.2

-- The unit half a blink later. A blink that is showing leaves room for one
-- more behind it; everything past that is dropped.
local function advance(before: Unit?, link: LinkState): Unit
    local seen = link.passed_up
    if before == nil or link.suspended then
        return {
            mac = link.mac,
            online = not link.suspended,
            seen = seen,
            phase = "idle",
            waiting = 0,
        }
    end
    local room = if before.phase == "idle" then 2 else 1
    -- A node the network forgot and took back counts from zero again.
    local passed = if seen > before.seen then seen - before.seen else 0
    local waiting = before.waiting + passed
    if waiting > room then
        waiting = room
    elseif waiting < 0 then
        -- A member rebuilt between two looks counts from zero again.
        waiting = 0
    end
    local phase: "idle" | "lit" | "gap" = "idle"
    if before.phase == "lit" then
        phase = "gap"
    elseif waiting > 0 then
        phase = "lit"
        waiting -= 1
    end
    return { mac = link.mac, online = true, seen = seen, phase = phase, waiting = waiting }
end

local function unit_of(units: { Unit }, mac: string): Unit?
    for _, unit in units do
        if unit.mac == mac then
            return unit
        end
    end
    return nil
end

-- The rack's access points in member order, a half blink after `before`.
-- They are picked by link role, so anything that is a hub counts.
local function read_units(router: Handle, before: { Unit }): { Unit }
    local units: { Unit } = {}
    for _, member in sim.query.link_members(router) do
        if #units == #UNIT_NAMES then
            break
        end
        local link = sim.link_state(member)
        if link ~= nil and link.role == "hub" then
            units[#units + 1] = advance(unit_of(before, link.mac), link)
        end
    end
    return units
end

local function lit_layers(units: { Unit }): { string }
    local layers = { SCREEN }
    for index, unit in units do
        local name = "network_router_led_" .. UNIT_NAMES[index]
        if unit.online then
            layers[#layers + 1] = name .. "_lower"
        end
        if unit.phase == "lit" then
            layers[#layers + 1] = name .. "_upper"
        end
    end
    return layers
end

-- Whether the two lists differ in anything kept, and in anything drawn.
local function compare(before: { Unit }, after: { Unit }): (boolean, boolean)
    if #before ~= #after then
        return true, true
    end
    local kept = false
    for index, unit in after do
        local old = before[index]
        if unit.online ~= old.online or (unit.phase == "lit") ~= (old.phase == "lit") then
            return true, true
        end
        kept = kept
            or unit.mac ~= old.mac
            or unit.seen ~= old.seen
            or unit.phase ~= old.phase
            or unit.waiting ~= old.waiting
    end
    return kept, false
end

local function show_lamps(router: Handle): ()
    local held: { Unit }? = sim.field.get(router, UNITS)
    local before = held or {}
    local units = read_units(router, before)
    local kept, drawn = compare(before, units)
    if held == nil or kept then
        sim.field.set({ entity = router, key = UNITS, value = units })
    end
    if held == nil or drawn then
        sim.appearance.set_layers({ subject = router, layers = lit_layers(units) })
    end
    sim.timer.schedule({ id = LAMPS, scope = router, delay_seconds = HALF_BLINK_SECONDS })
end

local function on_initialize(ev: EntityInitializeDonePayload): ()
    show_lamps(ev.entity)
end

local function on_lamps_timer(ev: TimerFirePayload): ()
    local router = ev.scope_entity
    if router ~= nil and router.alive then
        show_lamps(router)
    end
end

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    sim.define("entity_field", UNITS, {
        schema = {
            kind = "list",
            item = {
                kind = "record",
                fields = {
                    mac = "str",
                    online = "bool",
                    seen = "int",
                    phase = "str",
                    waiting = "int",
                },
            },
            max_len = #UNIT_NAMES,
        },
    })
    sim.define("timer", LAMPS, { scope = "entity" })
        :handle("timer.fire", { kind = "react" }, on_lamps_timer)
    script_definition:handle("entity.initialize.done", { kind = "react" }, on_initialize)
    native_panel.attach(script_definition, {
        live = { "parts" },
        decline_protos = { "screwdriver", "crowbar", "part_replacer", "laptop" },
        on_open = function(ev)
            local said = device_link.line(ev.subject, NOUN, MEMBER)
                or sim.msg("lunatic/tfs:fixtures.network_router.no_card", {})
            sim.message.send({ recipient = ev.actor, message = said })
        end,
    })

    -- The two stages a top stands on. `radio.read` is the tree's key
    -- check -- the router is asked which tower reads a line no tower
    -- could make out, and it names the first one keyed to the word --
    -- and `radio.carry` is the hop that changes nothing, registered so
    -- that the words pass through this rack at all
    -- (lib/radio_relay.luau, docs/luau-api/radio-relay.md).
    script_definition:handle("radio.read", { kind = "transform", route = "read" }, radio_relay.read)
    script_definition:handle(
        "radio.carry",
        { kind = "transform", route = "carry" },
        radio_relay.carry
    )
end

return content
