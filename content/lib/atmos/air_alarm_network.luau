-- An air alarm and the fixtures beside it on its hub: whose air it reads,
-- whose settings its modes write, and what it tells everybody.
--
-- Beside means a direct child of the alarm's own parent, never a niece.
-- `sim.link.recipients` answers the same set but stops at 16 (the engine's
-- docs/pack-ui/linked-devices.md), so a whole room is read from
-- `sim.query.link_reach`, which also names the segment above, cut down to the
-- nodes with this alarm's parent. A reach can be shared inside one synchronous
-- handler phase; no handle here outlives its handler.
local firelocks = require("@lib/access/firelock_alarm")
local firelock_networks = require("@lib/access/firelock_alarm_networks")
local modes = require("@lib/atmos/air_alarm_modes")
local netmsg = require("@lib/netmsg")
local program_slot = require("@lib/program_slot")
local readings = require("@lib/atmos/air_alarm_readings")

local air_alarm_network = {}

export type Reach = { Handle }

-- Why a program is asked: it or its alarm has just started, what stands
-- changed, or something still stands.
export type AskReason = "boot" | "reading" | "repeat"
-- What a program is told of its alarm.
export type AlarmReport = {
    kind: AskReason,
    manual: boolean,
    samples: { readings.Sample },
    limits: { readings.GuestLimit },
}

air_alarm_network.PROTOTYPE = "air_alarm"
air_alarm_network.PROGRAM_SLOT = "alarm"
-- The causes this alarm last told its network of, each at its level.
air_alarm_network.SAID_FIELD = "lunatic/tfs:air_alarm_said"
-- Set while the program faults or answers nonsense, cleared by a good run.
air_alarm_network.FAULT_FIELD = "lunatic/tfs:air_alarm_program_faulted"

-- The fixtures whose tile an alarm reads. A door senses air too, but the
-- outer leaf of a lock stands in vacuum by design.
local MONITORED: { [string]: boolean } = {
    vent = true,
    bidirectional_vent = true,
    air_scrubber = true,
    air_sensor = true,
    sump_pump = true,
    floor_drain = true,
    scupper = true,
}
table.freeze(MONITORED)

-- What a mode writes to: a sump pump moves water, whatever the air is.
local DRIVEN: { [string]: boolean } = {
    vent = true,
    bidirectional_vent = true,
    air_scrubber = true,
}
table.freeze(DRIVEN)

type Sibling = { entity: Handle, prototype: string, link: LinkState }

-- The direct online siblings with a wanted prototype. When `peers` is passed,
-- direct alarm peers append there during this same reach walk.
-- A survey also detects any firelock in reach, including indirect ones.
-- The delayed room check decides which leaves actually belong to this hub.
local function siblings(
    alarm: Handle,
    parent: string?,
    wanted: { [string]: boolean },
    reach: Reach?,
    peers: { Handle }?
): ({ Sibling }, boolean)
    local out: { Sibling } = {}
    local has_leaf = false
    if parent == nil then
        return out, false
    end
    local nodes = reach or sim.query.link_reach(alarm)
    for _, node in nodes do
        local prototype = node.base or node.prototype
        if peers == nil and not has_leaf and firelock_networks.is_leaf_prototype(prototype) then
            has_leaf = true
        end
        local collect_peer = prototype == air_alarm_network.PROTOTYPE and peers ~= nil
        if prototype ~= nil and (wanted[prototype] or collect_peer) then
            local link = sim.link_state(node)
            if link ~= nil and link.parent == parent then
                if wanted[prototype] then
                    out[#out + 1] = { entity = node, prototype = prototype, link = link }
                elseif collect_peer and peers ~= nil then
                    peers[#peers + 1] = node
                end
            end
        end
    end
    return out, has_leaf
end

export type FixtureAir = { entity: Handle, mac: string, class: string, read: MatterRead }

-- The air on the tile of every monitored sibling. `link` is the alarm's own.
function air_alarm_network.air_beside(
    alarm: Handle,
    link: LinkState,
    reach: Reach?
): ({ FixtureAir }, boolean)
    local out: { FixtureAir } = {}
    local monitored, has_leaf = siblings(alarm, link.parent, MONITORED, reach, nil)
    for _, sibling in monitored do
        local tile = sibling.entity.tile
        local read = if tile ~= nil then sim.matter_read(tile.matter) else nil
        if read ~= nil then
            out[#out + 1] = {
                entity = sibling.entity,
                mac = sibling.link.mac,
                class = sibling.link.class or sibling.prototype,
                read = read,
            }
        end
    end
    return out, has_leaf
end

-- Writes `mode` to driven siblings; returns their count and direct alarm peers.
function air_alarm_network.drive(
    alarm: Handle,
    link: LinkState,
    mode: modes.AlarmModeId,
    reach: Reach?
): (number, { Handle })
    local peers: { Handle } = {}
    -- Collect both categories in one walk. Device effects stay in their own
    -- phase below, before the caller writes any peer alarm status.
    local driven_rows = siblings(alarm, link.parent, DRIVEN, reach, peers)

    local driven = 0
    for _, sibling in driven_rows do
        local now = sim.property.read(sibling.entity)
        if now == nil then
            continue
        end
        local values = modes.vent_values_for_mode(mode, now)
            or modes.scrubber_values_for_mode(mode, now)
        if
            values ~= nil
            and sim.property.set({ subject = sibling.entity, values = values, remote = true })
                == nil
        then
            driven += 1
        end
    end
    return driven, peers
end

local function read_said(alarm: Handle): readings.Causes
    return sim.field.get(alarm, air_alarm_network.SAID_FIELD) or {}
end

local function write_said(alarm: Handle, said: readings.Causes): ()
    if next(said) == nil then
        sim.field.clear({ entity = alarm, key = air_alarm_network.SAID_FIELD })
    else
        sim.field.set({ entity = alarm, key = air_alarm_network.SAID_FIELD, value = said })
    end
end

local function write_fault(alarm: Handle, faulted: boolean): ()
    if air_alarm_network.faulted(alarm) == faulted then
        return
    elseif faulted then
        sim.field.set({ entity = alarm, key = air_alarm_network.FAULT_FIELD, value = true })
    else
        sim.field.clear({ entity = alarm, key = air_alarm_network.FAULT_FIELD })
    end
end

function air_alarm_network.faulted(alarm: Handle): boolean
    return sim.field.get(alarm, air_alarm_network.FAULT_FIELD) == true
end

-- What to say, or nil to ask again later: a throttled run is no answer. An
-- empty slot keeps quiet, since somebody took the program out. A broken one
-- must not hide bad air, so the alarm's own reading goes out without a
-- motor order.
local function ask(
    alarm: Handle,
    report: AlarmReport,
    truth: readings.Causes
): readings.Answer?
    local run = program_slot.run(alarm, air_alarm_network.PROGRAM_SLOT, {
        event = { kind = report.kind, manual = report.manual },
        readings = readings.rows(report.samples),
        limits = report.limits,
    })
    if run.outcome == "throttled" then
        return nil
    elseif run.outcome == "empty" then
        write_fault(alarm, false)
        return { causes = {} }
    end
    local answer = if run.outcome == "ran" then readings.read_answer(run.value) else nil
    write_fault(alarm, answer == nil)
    return answer or { causes = truth }
end

-- What a `clear` carries home in its completion: the warning it ends.
type EndedWarning = { cause: netmsg.AirCause, level: readings.StandingLevel? }

-- Runs the program and sends what it asks for: each cause at its level, and
-- `clear` once for a cause it no longer names. At most one message a cause, so
-- a run stays inside an address's four a second. Answers whether the program
-- was heard, and whether anything stands.
function air_alarm_network.tell(
    alarm: Handle,
    link: LinkState,
    report: AlarmReport,
    truth: readings.Causes
): (boolean, boolean)
    local answer = ask(alarm, report, truth)
    if answer == nil then
        return false, false
    end
    firelocks.record(alarm, link.parent, answer.firelocks)
    local said = read_said(alarm)
    local changed = false
    for _, cause in readings.CAUSES do
        local level = answer.causes[cause]
        changed = changed or level ~= said[cause]
        if level ~= nil or said[cause] ~= nil then
            local ended: EndedWarning? = if level == nil
                then { cause = cause, level = said[cause] }
                else nil
            sim.link.emit({
                subject = alarm,
                payload = netmsg.air_warning(level or "clear", cause),
                token = ended,
            })
        end
    end
    if changed then
        write_said(alarm, answer.causes)
    end
    return true, next(answer.causes) ~= nil
end

-- Takes back a message that reached nobody, by the token it was sent with. The
-- network still holds a warning it never heard the end of, so the next run
-- sends that end again; an unheard warning is sent again as it stands.
function air_alarm_network.unsent(alarm: Handle, token: EndedWarning?): ()
    if token == nil then
        return
    end
    local said = read_said(alarm)
    if said[token.cause] == nil then
        said[token.cause] = token.level
        write_said(alarm, said)
    end
end

-- Warnings expire when repeats stop. Keep the room's last closure on
-- suspension so another alarm cannot mistake an outage for recovery.
function air_alarm_network.forget(alarm: Handle): ()
    firelocks.suspended(alarm)
    if sim.field.has(alarm, air_alarm_network.SAID_FIELD) then
        write_said(alarm, {})
    end
end

return air_alarm_network
