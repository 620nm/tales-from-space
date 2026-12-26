local radio = require("@lib/radio")
local radio_relay = require("@lib/radio_relay")
local media_drive = require("@lib/media_drive")
local native_panel = require("@lib/native_panel")
local pulse_queue = require("@lib/pulse_queue")

-- The transceiver's behaviors (machines/transceiver.luau): a sentence
-- for whoever touches it, a face that follows its keys and its traffic,
-- and its four stages of the relay walk. WHO FINALLY HEARS is still the transmitting
-- item's `speech.radio` and never a handler here (lib/radio.luau) -- a
-- second path to "who hears" would be a second answer to it. These
-- stages settle which towers are speaking at all, and the answers
-- themselves live in lib/radio_relay.luau.
local content = {
    id = "transceiver",
}

-- One line the tower shows: the dial level while it plays, and a lamp for
-- what the tower did with it.
type ShownLine = {
    transmission: number,
    received: boolean,
    sent: boolean,
}

-- The line playing, then the one queued behind it.
local LINES = "lunatic/tfs:transceiver_lines"
local MAX_LINES = 2
-- The `on` tag of transceiver.aseprite: 32 frames of 100 ms.
local LINE_SECONDS = 3.2
local PULSE = "line"

-- Put on what a keyed tower shows; a tower with no key in it shows
-- nothing. `restart` runs the dial level again from its first frame.
local function paint(tower: Handle, playing: ShownLine?, restart: boolean): ()
    local layers: { string } = {}
    if radio.keyed_words(tower) ~= nil then
        layers = { "transceiver_reel_l", "transceiver_reel_r" }
        if playing ~= nil then
            layers[#layers + 1] = "transceiver_wave"
        end
        layers[#layers + 1] = "transceiver_needle"
        if playing ~= nil and playing.received then
            layers[#layers + 1] = "transceiver_led_rx"
        end
        if playing ~= nil and playing.sent then
            layers[#layers + 1] = "transceiver_led_tx"
        end
    end
    sim.appearance.set_layers({ subject = tower, layers = layers, restart = restart })
end

local function lines_on(tower: Handle): { ShownLine }
    return sim.field.get(tower, LINES) or {}
end

local function store_lines(tower: Handle, lines: { ShownLine }): ()
    if #lines == 0 then
        sim.field.clear({ entity = tower, key = LINES })
    else
        sim.field.set({ entity = tower, key = LINES, value = lines })
    end
end

-- Show that the tower received or sent `transmission`. One line is one
-- play however many of the two happen to it; a third line waiting is
-- dropped (lib/pulse_queue.luau).
local function show_line(
    queue: pulse_queue.PulseQueue,
    tower: Handle,
    transmission: number,
    did: "received" | "sent"
): ()
    if radio.keyed_words(tower) == nil then
        return
    end
    local lines = lines_on(tower)
    for index, line in lines do
        if line.transmission == transmission then
            lines[index] = {
                transmission = transmission,
                received = line.received or did == "received",
                sent = line.sent or did == "sent",
            }
            store_lines(tower, lines)
            if index == 1 then
                paint(tower, lines[1], false)
            end
            return
        end
    end
    if #lines >= MAX_LINES then
        return
    end
    lines[#lines + 1] = {
        transmission = transmission,
        received = did == "received",
        sent = did == "sent",
    }
    store_lines(tower, lines)
    pulse_queue.push(queue, tower, PULSE)
end

if sim ~= nil then
    sim.define("entity_field", LINES, {
        schema = {
            kind = "list",
            item = {
                kind = "record",
                fields = { transmission = "int", received = "bool", sent = "bool" },
            },
            max_len = MAX_LINES,
        },
    })
    local dial = pulse_queue.define({
        id = "lunatic/tfs:transceiver_dial",
        seconds = LINE_SECONDS,
        on_start = function(tower: Handle)
            local lines = lines_on(tower)
            -- A second line here is the queued one, starting as the first ends.
            if #lines == MAX_LINES then
                lines = { lines[MAX_LINES] }
                store_lines(tower, lines)
            end
            paint(tower, lines[1], true)
        end,
        on_idle = function(tower: Handle)
            store_lines(tower, {})
            paint(tower, nil, false)
        end,
    })
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    -- A disk into the drive, or a bare hand opens the panel with live parts
    -- and prints the tower's status line.
    media_drive.attach(
        script_definition,
        native_panel.opener({
            live = { "parts" },
            decline_protos = { "screwdriver", "crowbar", "part_replacer", "laptop", "encryption_key" },
            on_open = function(ev)
                sim.message.send({ recipient = ev.actor, message = radio.status_line(ev.subject) })
            end,
        })
    )

    -- The face follows the SETTLED sockets: `parts.refresh.done` fires
    -- whenever a roster settles -- boot, a finished frame, a swap --
    -- and the completion's subject answers what is in them now
    -- (fixtures/chem_heater.luau, the same seam).
    -- Losing the last key forgets the line playing and the one behind it.
    script_definition:handle("parts.refresh.done", { kind = "react", route = "parts" }, function(ev)
        local tower: Handle = ev.subject
        if radio.keyed_words(tower) == nil then
            pulse_queue.clear(dial, tower)
            store_lines(tower, {})
        end
        paint(tower, lines_on(tower)[1], false)
    end)

    -- All four stages. Each is a transform because each writes
    -- something back -- `reads`, a reader, the words, `canceled` --
    -- and a station is where the decision is made, never where state is
    -- recorded (docs/luau-api/radio-relay.md).
    --
    -- `radio.read` is here because a tower joined to nothing IS its own
    -- tree's top, and the tree of one it stands in has to answer the
    -- same question a wall box would: with no key for the word, it
    -- reads nothing and carries nothing. Without it the engine's
    -- fail-open default hands a blank tower the words of every line
    -- spoken beside it.
    script_definition:handle(
        "radio.receive",
        { kind = "transform", route = "receive" },
        radio_relay.receive
    )
    script_definition:handle("radio.read", { kind = "transform", route = "read" }, radio_relay.read)
    script_definition:handle(
        "radio.carry",
        { kind = "transform", route = "carry" },
        radio_relay.carry
    )
    script_definition:handle("radio.send", { kind = "transform", route = "send" }, radio_relay.send)

    -- What the stages settled, shown on the dial. The companions carry the
    -- outcome, so the stages above stay free of state.
    script_definition:handle(
        "radio.receive.done",
        { kind = "react", route = "receive" },
        function(ev: RadioReceiveDonePayload)
            if ev.result == "done" then
                show_line(dial, ev.self, ev.transmission, "received")
            end
        end
    )
    script_definition:handle(
        "radio.send.done",
        { kind = "react", route = "send" },
        function(ev: RadioSendDonePayload)
            if ev.result == "done" then
                show_line(dial, ev.self, ev.transmission, "sent")
            end
        end
    )
end

return content
