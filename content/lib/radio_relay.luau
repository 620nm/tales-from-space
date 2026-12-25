-- WHAT A TOWER DOES TO A LINE crossing it, in one place.
--
-- The engine walks every powered, unsuspended relay four times per `;`
-- line -- receive, read, carry, send -- standing on one machine at a
-- time (docs/luau-api/radio-relay.md). These are this pack's answers,
-- shared by the tower, the access point and the router because the
-- three of them disagree about nothing here (fixtures/transceiver.luau,
-- fixtures/access_point.luau, fixtures/network_router.luau).
--
-- The division of labor: RANGE is receipt's, KEYS are the reader's and
-- the mouth's. A tower takes in whatever it can hear whether or not it
-- can make the word out, so a blank tower beside the speaker still puts
-- the line on its tree and a keyed tower elsewhere on that tree reads
-- it out. lib/radio.luau owns the numbers.
--
-- NOTHING HERE WRITES `reason`, deliberately. A stage that states one
-- earns a round-record row; range and keys are arithmetic every tower
-- does on every line, and writing those down would bury the rows that
-- mean something. A mod that wants its own drop on the record says so.
local radio = require("@lib/radio")
local program_slot = require("@lib/program_slot")

local radio_relay = {}
local key_for: { [string]: string } = radio.key_for

-- Whether a machine's encryption sockets carry `channel`. A machine
-- with no keys in it carries nothing, which is the blank tower. Read the
-- settled sockets once and use the radio's shared key mapping directly.
local function keyed_to(node: Handle, channel: string): boolean
    local components = node.components
    if components == nil then
        return false
    end
    for _, slot in components do
        if slot.kind == "encryption" and key_for[slot.item] == channel then
            return true
        end
    end
    return false
end
radio_relay.keyed_to = keyed_to

-- Receipt is RANGE, and deliberately key-blind: `ev.distance` is the
-- speaker's Euclidean tiles from this tower and the tree's hardware
-- count sets what that buys. `reads` is the separate question of
-- whether this tower could make the word out; answering it false is not
-- a refusal, it just sends the question up to the tree's top.
function radio_relay.receive(ev: RadioReceivePayload): { canceled: boolean } | { reads: boolean }
    if ev.distance > radio.radius_for(ev.peers) then
        return { canceled = true }
    end
    return { reads = keyed_to(ev.self, ev.channel) }
end

-- Nobody on this tree could make the word out, so the top picks the
-- tower the words are read from: the first one on it keyed to the
-- channel, in the engine's ascending-address order. None means the tree
-- has no business with this line at all.
function radio_relay.read(ev: RadioReadPayload): { reader: Handle } | { canceled: boolean }
    for _, row in ev.relays do
        if keyed_to(row.node, ev.channel) then
            return { reader = row.node }
        end
    end
    return { canceled = true }
end

-- The hop that changes nothing -- unless the machine crossing it hosts
-- a guest script. A tower declares a `carry` program slot
-- (machines/transceiver.luau); a crewman who loads a program into it
-- (the panes document's program slot rows) owns what the words become here.
-- The guest sees one in-flight line -- `content`, `channel`, the
-- speaker's name as `source` (a Handle cannot cross the guest
-- boundary, so the word is what crosses), and `pass` as the hop count
-- -- and its answer is honored as: a `text`/`channel` pair rewrites,
-- `pass == false` drops the line, and anything else, an empty slot
-- or a faulted script passes the words UNCHANGED. Fail-open, matching
-- the stage's own policy (docs/luau-api/radio-relay.md): delivery
-- matters more than the script, and the fault is on the record either
-- way (docs/diegetic-scripting/attribution.md §10). The stage
-- re-sanitizes whatever this answers, so nothing here sanitizes.
function radio_relay.carry(
    ev: RadioCarryPayload
): { canceled: boolean } | { text: string, channel: string }
    local result = program_slot.run(ev.self, "carry", {
        content = ev.text,
        channel = ev.channel,
        source = ev.speaker.name,
        pass = ev.hop,
    }, { memory = true })
    local answer = if result.outcome == "ran" then result.value else nil
    if type(answer) ~= "table" then
        return { text = ev.text, channel = ev.channel }
    end
    local fields = answer :: { [string]: unknown }
    if fields.pass == false then
        return { canceled = true }
    end
    return {
        text = if type(fields.text) == "string" then fields.text else ev.text,
        channel = if type(fields.channel) == "string" then fields.channel else ev.channel,
    }
end

-- The mouth. A tower speaks exactly the words its keys are cut with,
-- and the channel here is the one the tree SETTLED on -- so a line
-- moved onto another band goes back out only through towers keyed to
-- that band.
function radio_relay.send(ev: RadioSendPayload): { canceled: boolean }
    return { canceled = not keyed_to(ev.self, ev.channel) }
end

return radio_relay
