-- WHO A RADIO REACHES, in one place.
--
-- The engine's half of a `;` line is a plan naming every living radio
-- carrier and the relays that settled the words (`speech.radio`,
-- docs/luau-api/speech-radio.md). This pack's opinion is that a voice
-- is a signal: a handheld reaches a few rooms on its own, and reaches
-- the station only through the towers the relay stages left speaking
-- (lib/radio_relay.luau). That opinion is a `speech.radio` transform
-- registered on every radio-declaring item this pack ships -- the
-- headset and the encryption key -- and would otherwise be spelled once
-- per item file, which is what this directory exists to prevent.
--
-- EVERY NUMBER IS HERE and nowhere else, so retuning the radio is one
-- edit. Distances are Euclidean over the offsets the engine measures from
-- the speaker, between maps on one chart too; a signal fades
-- by the fraction of a circle's radius a listener stands at, and past
-- three quarters of it the words start dropping out.
type Circle = {
    -- Where it is centered from the speaker, in tiles east and south.
    x: number,
    y: number,
    radius: number,
    text: string,
    seed: number?,
    spoken: { [number]: string }?,
}

local radio = {}

-- The channels, one word each: the bracket every listener sees, and the
-- word an encryption key carries. Common is the whole crew's; the four
-- department words belong to the jobs beside them.
radio.channels = {
    common = "Common",
    engineering = "Wrench", -- kits/engineer.luau
    medical = "Lifeline", -- kits/medic.luau
    security = "Watchline", -- kits/security.luau
    command = "Charter", -- kits/captain.luau
}

-- Which channel a fitted key lends a tower: the encryption key variant
-- ids (items/encryption_key.luau) against the words above. The blank
-- base key is deliberately absent -- a key stamped with nothing is
-- silent.
local key_for: { [string]: string } = {}
radio.key_for = key_for
local channel_words: { [string]: string } = radio.channels
for department, word in channel_words do
    radio.key_for["encryption_key." .. department] = word
end

-- How far each word goes (the engine's docs/luau-api/speech-radio.md). A
-- ship in flight is its own map over the station's, and every channel
-- reaches across.
local scopes: { [string]: "plane" | "chart" } = {}
for _, word in channel_words do
    scopes[word] = "chart"
end
radio.scopes = table.freeze(scopes)

local CLEAR_FRACTION = 0.75
local LOCAL_RADIUS = 10
local TRANSCEIVER_RADIUS = 30
local DEVICE_LINK_MULT = 1.2

-- How far a handheld radio carries on its own: the local circle every
-- transmission gets whatever the towers are doing.
radio.LOCAL_RADIUS = LOCAL_RADIUS
-- One powered tower's reach: a 60-tile diameter.
radio.TRANSCEIVER_RADIUS = TRANSCEIVER_RADIUS
-- Each further POWERED tower on the same device-network tree stretches
-- every tower on it by a fifth. THE HARDWARE IS THE AMPLIFIER: a
-- blank-keyed tower still buffs the tree it stands in, an unpowered
-- one contributes nothing, and keys decide only which channels a tower
-- CARRIES, never how far its tree reaches.
radio.DEVICE_LINK_MULT = DEVICE_LINK_MULT
-- Inside this fraction of a circle the words arrive whole; between it
-- and the rim they drop out character by character.
radio.CLEAR_FRACTION = CLEAR_FRACTION

-- What one tower on a tree of `n` powered towers reaches.
local function radius_for(n: number): number
    return TRANSCEIVER_RADIUS * math.pow(DEVICE_LINK_MULT, n - 1)
end
radio.radius_for = radius_for

-- The circle that reaches (x, y) best and the fraction of its radius
-- the listener stands at. Above 1 the listener is outside every circle
-- offered. Ties keep the EARLIER circle, which is why `deliver` lists
-- the handheld's own first and the relays after it, in the order
-- `ev.sources` arrives (docs/luau-api/speech-radio.md).
local function nearest(circles: { Circle }, x: number, y: number): (Circle?, number)
    local best: Circle? = nil
    local best_f = math.huge
    for _, circle in circles do
        local dx, dy = x - circle.x, y - circle.y
        local f = math.sqrt(dx * dx + dy * dy) / circle.radius
        if f < best_f then
            best, best_f = circle, f
            if f == 0 then
                break
            end
        end
    end
    return best, best_f
end

-- djb2 over the spoken line: the per-transmission seed the static is
-- keyed on. 32-bit by modulus; every intermediate stays under 2^53, so
-- the arithmetic is exact in Luau's doubles.
local function djb2(text: string): number
    local h = 5381
    for i = 1, #text do
        h = (h * 33 + string.byte(text, i)) % 4294967296
    end
    return h
end

-- A deterministic 32-bit scramble. NO RNG anywhere in the radio: the
-- same words at the same fraction garble the same way every time, on
-- every server, which is what lets a spec assert the exact string a
-- listener at the rim reads (tests/devices/radio_coverage_test.luau).
--
-- Multiply-add-shift stays: the radio specs pin these exact strings, and
-- every intermediate stays under 2^38, exact in doubles.
-- The floor-divisions are the right-shifts of an ordinary avalanche;
-- the quality bar is "spread a seed over 4096 buckets", nothing more.
local function mix32(n: number): number
    local h = n % 4294967296
    h = (h * 33 + 421 + h // 8192) % 4294967296
    h = (h * 33 + 421 + h // 128) % 4294967296
    h = (h * 33 + 421 + h // 131072) % 4294967296
    return h
end

-- The line as a listener at fraction `f` reads it: whole inside the
-- clear band, and losing characters to "~" toward the rim. Spaces are
-- never garbled, so a sentence keeps its shape however little of it
-- survives. The seed comes in from outside so `deliver` pays djb2 once
-- per CIRCLE rather than once per listener -- the host meters fuel per
-- invocation, and an exhausted handler forfeits its whole answer.
local function garble_seeded(seed: number, text: string, f: number): string
    if f <= CLEAR_FRACTION then
        return text
    end
    local g = (f - CLEAR_FRACTION) / (1 - CLEAR_FRACTION)
    local out = table.create(#text) :: { string }
    for i = 1, #text do
        local c = string.sub(text, i, i)
        if c ~= " " and mix32(seed + i * 2654435761) % 4096 / 4096 < g then
            c = "~"
        end
        out[i] = c
    end
    return table.concat(out)
end

function radio.garble(text: string, f: number): string
    return garble_seeded(djb2(text), text, f)
end

-- Every channel word a tower's encryption sockets carry, in socket
-- order, or nil against a machine with none. Reads the settled roster
-- (`Handle.components`, docs/luau-api/queries.md), so a swapped key counts
-- from the tick the swap settled.
local function keyed_words(machine: Handle): { string }?
    local components = machine.components
    if components == nil then
        return nil
    end
    local words: { string }? = nil
    for _, slot in components do
        if slot.kind == "encryption" then
            local word = key_for[slot.item]
            if word ~= nil then
                words = words or {}
                words[#words + 1] = word
            end
        end
    end
    return words
end
radio.keyed_words = keyed_words

-- The one sentence a crewman standing at a tower gets
-- (fixtures/transceiver.luau): what it carries, and whether anything is
-- feeding it -- the access point's own contract, in this machine's
-- words (fixtures/access_point.luau, lib/device_link.luau).
function radio.status_line(machine: Handle): Message
    if not sim.is_powered(machine) then
        return sim.msg("lunatic/tfs:lib.radio.dark", {})
    end
    local words = keyed_words(machine)
    if words == nil then
        return sim.msg("lunatic/tfs:lib.radio.unkeyed", {})
    end
    -- The channels are content's own words and travel as ONE argument:
    -- which sentence frames them is the catalog's to say, and the two
    -- outcomes are two keys rather than a tail glued on (docs/WORDS.md).
    local channels = table.concat(words, " and ")
    local state = sim.link_state(machine)
    if state ~= nil and state.parent ~= nil and not state.suspended then
        return sim.msg("lunatic/tfs:lib.radio.relayed", { channels = channels })
    end
    return sim.msg("lunatic/tfs:lib.radio.carrying", { channels = channels })
end

-- The `speech.radio` policy itself, shared by every transmitting item
-- (items/headset.luau, items/encryption_key.luau). The offered rows are
-- rebuilt whole -- each answered row carries `heard`, `text` AND
-- `channel`, the anchor's own contract (a row missing one discards or
-- mutes, docs/luau-api/speech-radio.md) -- and nothing is ever added.
--
-- WHICH TOWERS ARE SPEAKING is settled before this runs: `ev.sources`
-- is one row per relay that survived `radio.send`, carrying its tree's
-- words and its `peers` count (lib/radio_relay.luau). The rows arrive
-- tree by tree, ascending address within a tree. All that is left here
-- is geometry.
function radio.deliver(ev: SpeechRadioPayload): { listeners: { SpeechListenerRow } }
    -- One circle per signal in the air, filed under the word it is
    -- spoken in: the handheld's own first -- it reaches this far
    -- whatever the towers are doing -- then every source, the tree's
    -- hardware count deciding its reach.
    --
    -- A listener only ever hears a circle whose word is the one their
    -- own radio is tuned to, which is what makes a rewritten channel a
    -- REBROADCAST rather than a leak: the towers move the line onto
    -- another band and the crew still on the old one keep their own.
    local bands: { [string]: { Circle } } = {}
    local function circle(channel: string, x: number, y: number, radius: number, text: string)
        local band = bands[channel]
        if band == nil then
            band = {}
            bands[channel] = band
        end
        band[#band + 1] = { x = x, y = y, radius = radius, text = text }
    end
    circle(ev.channel, 0, 0, LOCAL_RADIUS, ev.text)
    for _, source in ev.sources do
        circle(
            source.channel,
            source.offset_x,
            source.offset_y,
            radius_for(source.peers),
            source.text
        )
    end

    -- Only fading signals need a hash or a cache. Listeners at the same
    -- fraction of one circle share the same garbled words.
    local answered: { SpeechListenerRow } = {}
    for index, row in ev.listeners do
        -- A LIVING listener may have no tile at all: a body shut in
        -- a closet keeps its radio and loses its coordinates
        -- (t.bodies_at's "no tile" case). A signal model has one
        -- honest answer for someone standing nowhere: not heard.
        local placed = row.who.tile ~= nil
        -- An unheard row still has to answer with a string, so it keeps
        -- the one it was offered: the row is muted, not rewritten.
        local band = bands[row.channel]
        local heard, text = false, row.text
        if placed and band ~= nil then
            local reach, f = nearest(band, row.offset_x, row.offset_y)
            if reach ~= nil and f <= 1 then
                heard = true
                if f <= CLEAR_FRACTION then
                    text = reach.text
                else
                    local spoken: { [number]: string } = reach.spoken or {}
                    if reach.spoken == nil then
                        reach.spoken = spoken
                    end
                    local garbled = spoken[f]
                    if garbled == nil then
                        local seed = reach.seed or djb2(reach.text)
                        reach.seed = seed
                        garbled = garble_seeded(seed, reach.text, f)
                        spoken[f] = garbled
                    end
                    text = garbled
                end
            end
        end
        answered[index] = {
            who = row.who,
            item = row.item,
            offset_x = row.offset_x,
            offset_y = row.offset_y,
            heard = heard,
            text = text,
            channel = row.channel,
        }
    end
    return { listeners = answered }
end

return radio
