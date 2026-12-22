-- WHAT ONE DEVICE SAYS TO ANOTHER over the station's own network, in
-- one place.
--
-- The engine carries a table from a node to the nodes that can hear it
-- and says nothing about what is in it (docs/luau-api/devices.md): the
-- payload is data, and the words in it are entirely this pack's. Which
-- means the words have to be agreed somewhere, because an air alarm
-- writing "unbreathable" and a light fixture reading "unbreathable"
-- are two files that must not be allowed to drift apart. This is that
-- somewhere, and it is the whole reason `content/lib/` exists
-- (AGENTS.md).
--
-- TWO SENTENCES ARE SPOKEN ON THIS STATION, and no more:
--
--   * a HAZARD REPORT -- a vent or a scrubber saying what the air on
--     its own tile just became. The engine decides the band on the
--     atmos cadence against `content/tuning.luau`'s numbers
--     (docs/atmos/hazard-sensing.md); the fixture merely repeats it to
--     whoever is listening.
--   * a LIGHT FLAG -- a set or a clear of one named condition on the
--     lights that can hear it. It carries no color and no brightness,
--     only the NAME of the condition, so what a flag looks like is
--     decided once, below, and a retune reaches every fitting already
--     burning it.
--
-- NEITHER IS ADDRESSED. An emitter cannot name a recipient and there is
-- no channel to subscribe to: who hears a thing is the shape of the
-- device forest and nothing else, one hop up and one hop down. That is
-- why an alarm's flags reach the room's lights -- they hang off the
-- same area box the alarm does, so they are its siblings -- and why they do
-- not reach the next room's.
export type Flag = {
    color: string?,
    power: number,
    watts: number?,
    pulse_period_s: number?,
    pulse_min: number?,
    hazard: boolean?,
    importance: number,
}
export type LightFlag = { kind: string, op: string, flag: string }
export type Hazard = { kind: string, level: HazardLevel, previous: HazardLevel }
local netmsg = {}

-- The `kind` word every payload leads with. A listener that does not
-- recognize the kind drops the message, which is what lets a third
-- sentence be added later without auditing every handler.
netmsg.LIGHT_FLAG = "light.flag" -- { kind, op = "set" | "clear", flag }
netmsg.ATMOS_HAZARD = "atmos.hazard" -- { kind, level, previous }

-- WHAT EACH CONDITION DOES TO A TUBE, and which one wins when two of
-- them are standing at once.
--
-- `color` nil means "leave the tube its own color" -- a fitting under
-- a flag that only dims keeps the white or the tungsten somebody
-- screwed into it. `power` is tg's `bulb_power` (light.dm:24-26), the
-- unflagged fitting's own being the 1.0 its prototype declares
-- (structures/light.luau). `range` is deliberately untouched: a room
-- warning you about the air should not also shrink to a puddle around
-- each fixture, because then you cannot see the door.
--
-- The colors are pack judgments. RED for air that kills, which is
-- the one alarm color nobody has to be taught. BLUE for air that
-- merely cannot be breathed, because a blue room reads as a different
-- emergency from a fire and a crewman coming through the door should
-- be able to tell which one they have walked into. NOTHING for a
-- station on its reserve: the lights just go down, which is what
-- happens in a building running off batteries and needs no explaining.
--
-- `importance` is the whole tie-break. It is a total order over a
-- SMALL closed set on purpose -- a flag stack is not a priority queue,
-- it is three conditions and a rule about which is worse.
-- `watts` overrides traditional fluorescent tube billing (40 W full) so
-- dimmed tubes save power (18 W) and life-safety hazard modes (5 W) keep
-- full room visibility without draining a struggling grid. `deadly` also
-- breathes softly (`pulse_period_s`, `pulse_min`) to separate lethal air
-- from dull-amber backup cells at a glance. `hazard = true` marks flags
-- that outrank a fitting's own emergency cell.
netmsg.flags = table.freeze({
    deadly = table.freeze({
        color = "#FF2828",
        power = 1.0,
        watts = 5,
        pulse_period_s = 1.8,
        pulse_min = 0.25,
        hazard = true,
        importance = 100,
    }),
    unbreathable = table.freeze({
        color = "#3060FF",
        power = 0.9,
        watts = 5,
        hazard = true,
        importance = 50,
    }),
    low_power = table.freeze({
        power = 0.45,
        watts = 18,
        importance = 10,
    }),
}) :: { [string]: Flag }

-- One flag, set or cleared. The name is checked by the listener rather
-- than here: a sender is entitled to be wrong and a fitting is not
-- entitled to trust it.
function netmsg.light_flag(op: string, flag: string): LightFlag
    return { kind = netmsg.LIGHT_FLAG, op = op, flag = flag }
end

-- One band crossing, in the engine's own three words. `previous` rides
-- along because a listener that missed a delivery can still tell which
-- way the air is going.
function netmsg.hazard(level: HazardLevel, previous: HazardLevel): Hazard
    return { kind = netmsg.ATMOS_HAZARD, level = level, previous = previous }
end

-- Is this thing a light flag, and a well-formed one? Anything that
-- reaches a handler came over the network, and a network is exactly
-- where a payload arrives from something that is not what it claims to
-- be -- a hand-built script on a spliced-in board, or simply an older
-- version of this pack. So the shape is checked at the door: the kind,
-- an operation from the closed pair, and a flag name this file has an
-- answer for.
function netmsg.is_light_flag(payload: unknown): boolean
    if type(payload) ~= "table" then
        return false
    end
    local value = payload :: { [string]: unknown }
    if value.kind ~= netmsg.LIGHT_FLAG then
        return false
    end
    if value.op ~= "set" and value.op ~= "clear" then
        return false
    end
    return type(value.flag) == "string" and netmsg.flags[value.flag] ~= nil
end

-- Is this row of the stack standing? A flag is held BY somebody, so
-- the row under a name is the set of addresses currently holding it
-- and the flag stands while anybody is in it. `true` is the older
-- spelling for "held, by nobody in particular" and still counts, which
-- is what lets a caller that has no emitter to name use the same
-- table.
--
-- WHY IT IS A SET AND NOT A BOOL: two alarms under one panel both
-- report the room, and one of them fixing its own patch of air must
-- not take the other's word off a light. Keying by emitter also bounds
-- what a hostile sibling can do to exactly its own row.
local function standing(held: unknown): boolean
    if held == true then
        return true
    end
    if type(held) ~= "table" then
        return false
    end
    for _ in held :: { [unknown]: unknown } do
        return true
    end
    return false
end
netmsg.standing = standing

-- The worst flag standing, or nil for none. `flags` is a map of name
-- to the row of holders above, because the only thing a fitting
-- remembers is WHICH conditions it was told about and by whom, never
-- what they look like.
--
-- Ties break on the name so that two flags of equal importance always
-- pick the same one; table iteration has no order to rely on, and
-- a picture that flickered with the iteration order would be a bug
-- nobody could reproduce.
function netmsg.winner(flags: unknown): (Flag?, string?)
    if type(flags) ~= "table" then
        return nil, nil
    end
    local best: Flag? = nil
    local best_name: string? = nil
    for name, held in flags :: { [unknown]: unknown } do
        if type(name) ~= "string" then
            continue
        end
        local spec = standing(held) and netmsg.flags[name] or nil
        if spec ~= nil then
            if
                best == nil
                or spec.importance > best.importance
                or (spec.importance == best.importance and best_name ~= nil and name < best_name)
            then
                best, best_name = spec, name
            end
        end
    end
    return best, best_name
end

-- The whole of what a vent and a scrubber do with the band the engine
-- just sorted their tile into: repeat it, and let the room's alarm
-- decide what it means. Written once here rather than twice there,
-- which is the rule for a gesture two roster files would otherwise
-- spell out (AGENTS.md); the `Definition:handle` naming it still lives
-- in each fixture file, because `lib/` may not define anything.
function netmsg.report_hazard(ev: AtmosHazardDonePayload): ()
    sim.link.emit({
        subject = ev.self,
        payload = netmsg.hazard(ev.level, ev.previous),
    })
end

return netmsg
