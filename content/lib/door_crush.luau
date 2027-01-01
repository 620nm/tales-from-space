-- What a door does to somebody it closes on when nothing stops it: `crush()`,
-- tgstation/code/game/machinery/doors/door.dm:660-679. It hurts and floors, and
-- the caller decides whether to move the body clear.
-- Not ported: xenos take half as much again (:669), and a mech is hit too
-- (:677-679). A wound's bleeding is lib/bloodshed.luau's.
local areas = require("@lib/areas")
local bloodshed = require("@lib/bloodshed")
local knockdown = require("@lib/knockdown")

local door_crush = {}
door_crush.LEDGER_KIND = "lunatic/tfs:door_crushed"
door_crush.SEEN = "lunatic/tfs:lib.door_crush.seen"
door_crush.FELT = "lunatic/tfs:lib.door_crush.felt"
door_crush.SCREAMS = "lunatic/tfs:lib.door_crush.screams"
local BRUTE = 20 -- DOOR_CRUSH_DAMAGE, tgstation/code/__DEFINES/mobs.dm:507
local ZONE = "chest" -- BODY_ZONE_CHEST, door.dm:673
local DOWN_SECONDS = 10 -- Paralyze(10 SECONDS), door.dm:674
local SOUND = "scream"
local SEEN_TILES = 7
-- tg's `ishuman`: they scream and go down. Borgs and animals are only hurt.
local HUMANS: { [string]: boolean } = { human = true, android = true }
table.freeze(HUMANS)
-- Nothing closes on a ghost.
local GHOSTS: { [string]: boolean } = { observer = true, room_observer = true }
table.freeze(GHOSTS)

-- Who shut the door, when somebody did. A scheduled closing names nobody.
export type Closer = { read mind: Mind?, read name: string? }

local function tell(witnesses: { Handle }, at: TileAddress, body: Handle, message: Message): ()
    for _, viewer in witnesses do
        if viewer ~= body then
            sim.message.send({ recipient = viewer, message = message, seen_at = at })
        end
    end
end

-- Whether there was anybody to crush.
function door_crush.close_on(body: Handle, door: Handle, closer: Closer): boolean
    local at = body.tile
    local read = sim.body.read(body)
    if not at or not read or GHOSTS[read.plan] then
        return false
    end
    local mind = body.mind
    local names = { door = door.name or "", name = if mind then mind.name else body.name or "" }
    local witnesses = sim.query.things({
        center = at,
        shape = { circle = { radius = SEEN_TILES } },
        filter = { placement = "placed", kind = "body" },
    }).rows
    tell(witnesses, at, body, sim.msg(door_crush.SEEN, names))
    sim.message.send({ recipient = body, message = sim.msg(door_crush.FELT, { door = names.door }) })
    sim.ledger.record({
        kind = door_crush.LEDGER_KIND,
        fields = {
            body = body,
            mind = mind,
            door = names.door,
            shut_by = closer.mind,
            shut_by_name = closer.name,
            area = areas.name(at),
        },
    })
    if read.fluid then
        bloodshed.splatter(body, at, BRUTE)
    end
    local parts = sim.parts(body)
    sim.damage.apply({
        target = body,
        amounts = { brute = BRUTE },
        part = if parts and parts[ZONE] then ZONE else nil,
    })
    if HUMANS[read.plan] and read.animate then
        tell(witnesses, at, body, sim.msg(door_crush.SCREAMS, { name = names.name }))
        sim.sound.play({ sound = SOUND, at = at })
        knockdown.floor(body, DOWN_SECONDS)
    end
    return true
end

-- A refused or already satisfied order has no successful physical close.
function door_crush.at_rest(ev: DoorRestPayload): ()
    if not ev.success or ev.operation ~= "close" or not ev.subject.alive then
        return
    end
    local at = ev.subject.tile
    if not at then
        return
    end
    local actor = ev.actor
    local mind = if actor and actor.alive then actor.mind else nil
    local closer = { mind = mind, name = if mind then mind.name else nil }
    local occupants = sim.query.things({
        center = at,
        shape = { circle = { radius = 0 } },
        filter = { placement = "placed", kind = "body" },
    })
    for _, body in occupants.rows do
        if body.tile == at then
            door_crush.close_on(body, ev.subject, closer)
        end
    end
end

return table.freeze(door_crush)
