local strange_disk = require("@lib/strange_disk/init")

export type Presentation = {
    bitmap: {
        width: number,
        height: number,
        palette: { string },
        pixels: string,
    },
}

type OpenStrangeFile = {
    key: string,
    holder: Handle,
    uid: number,
    revision: number,
    notes: { ToneNote },
    -- The engine declined to start this file's sequence; skipped until reopened.
    refused: boolean?,
}

-- `started` turns true when `sound.sequence.done` confirms the sequence.
type ActivePlayback = {
    file_key: string,
    revision: number,
    handle: SoundHandle,
    serial: number,
    started: boolean,
}

type PlaybackToken = {
    device: string,
    serial: number,
}

type DeviceAudio = {
    device: Handle,
    open_order: { string },
    open_files: { [string]: OpenStrangeFile },
    playing: ActivePlayback?,
}

local COLORS = { "#000000", "#AA0000", "#AAAAAA", "#555555", "#FFFFFF" }
-- G major scale starting on G4 (MIDI 67..79), matching TempleOS GodSong.HC.
local MIDI_PITCHES = { 67, 69, 71, 72, 74, 76, 77, 79 }
local SEQUENCE_RANGE = 7
local SEQUENCE_VOLUME = 0.25

local reader = {}
local registered = false
local devices_by_key: { [string]: DeviceAudio } = {}
local next_serial = 0

local function build_notes(song: strange_disk.Song): { ToneNote }
    local notes: { ToneNote } = {}
    local unit_ms = 60000 / (song.tempo * 12)
    local gate = song.gate / 100
    local total_units = 0
    local prev_ms = 0
    for index = 1, #song.notes do
        local source = song.notes[index]
        local midi = MIDI_PITCHES[source.pitch + 1] or 67
        local freq_hz = 440 * math.pow(2, (midi - 69) / 12)
        total_units += source.duration
        local next_ms = math.floor(total_units * unit_ms + 0.5)
        local duration_ms = math.max(1, next_ms - prev_ms)
        prev_ms = next_ms
        notes[index] = {
            freq_hz = freq_hz,
            duration_ms = duration_ms,
            gate = gate,
        }
    end
    return notes
end

local function upsert_open(state: DeviceAudio, entry: OpenStrangeFile): ()
    if state.open_files[entry.key] == nil then
        state.open_order[#state.open_order + 1] = entry.key
    end
    state.open_files[entry.key] = entry
end

local function remove_open(state: DeviceAudio, file_key: string): ()
    if state.open_files[file_key] == nil then
        return
    end
    state.open_files[file_key] = nil
    for index = #state.open_order, 1, -1 do
        if state.open_order[index] == file_key then
            table.remove(state.open_order, index)
            return
        end
    end
end

local function prune_device(device_key: string, state: DeviceAudio): ()
    if state.playing == nil and #state.open_order == 0 then
        devices_by_key[device_key] = nil
    end
end

local function stop_playback(state: DeviceAudio): ()
    local playing = state.playing
    if playing == nil then
        return
    end
    state.playing = nil
    if state.device.alive == true then
        sim.sound.stop({ handle = playing.handle })
    end
    if state.device.alive == true and playing.started then
        sim.ledger.record({
            kind = "lunatic/tfs:strange_disk_audio",
            fields = {
                device = state.device,
                playing = false,
            },
        })
    end
end

-- Issue the sequence; it counts as playing (ledger row) once
-- `sound.sequence.done` answers `done` for this serial.
local function start_playback(state: DeviceAudio, entry: OpenStrangeFile): boolean
    if state.device.alive ~= true or entry.holder.alive ~= true or #entry.notes == 0 then
        return false
    end
    next_serial += 1
    local token: PlaybackToken = { device = tostring(state.device), serial = next_serial }
    local handle = sim.sound.sequence({
        at = state.device,
        voice = "square",
        notes = entry.notes,
        loop = true,
        range = SEQUENCE_RANGE,
        volume = SEQUENCE_VOLUME,
        token = token,
    })
    state.playing = {
        file_key = entry.key,
        revision = entry.revision,
        handle = handle,
        serial = next_serial,
        started = false,
    }
    return true
end

local function play_next_open(state: DeviceAudio): ()
    if state.device.alive ~= true then
        return
    end
    local index = 1
    while index <= #state.open_order do
        local key = state.open_order[index]
        local candidate = state.open_files[key]
        if candidate == nil or candidate.holder.alive ~= true or #candidate.notes == 0 then
            state.open_files[key] = nil
            table.remove(state.open_order, index)
        elseif candidate.refused == true then
            index += 1
        elseif start_playback(state, candidate) then
            return
        else
            index += 1
        end
    end
end

local function decode_notes(holder: Handle, uid: number): { ToneNote }?
    if holder.alive ~= true then
        return nil
    end
    local doc = sim.documents.read(holder, uid)
    if doc == nil then
        return nil
    end
    local decoded = strange_disk.parse(doc.body)
    if decoded == nil then
        return nil
    end
    local notes = build_notes(decoded.song)
    if #notes == 0 then
        return nil
    end
    return notes
end

local function ensure_device(device_key: string, device: Handle): DeviceAudio
    local existing = devices_by_key[device_key]
    if existing ~= nil then
        existing.device = device
        return existing
    end
    local created: DeviceAudio = {
        device = device,
        open_order = {},
        open_files = {},
        playing = nil,
    }
    devices_by_key[device_key] = created
    return created
end

local function on_file_view(ev: DocumentsViewDonePayload): ()
    if ev.reader ~= "strange_disk" then
        return
    end
    local device_key = tostring(ev.device)
    local file_key = tostring(ev.holder) .. ":" .. tostring(ev.uid)

    if ev.active then
        if ev.device.alive ~= true then
            devices_by_key[device_key] = nil
            return
        end
        local state = ensure_device(device_key, ev.device)

        local existing = state.open_files[file_key]
        local notes: { ToneNote }? = nil
        if existing ~= nil and existing.revision == ev.revision then
            notes = existing.notes
        else
            notes = decode_notes(ev.holder, ev.uid)
        end
        if notes == nil then
            remove_open(state, file_key)
            if state.playing ~= nil and state.playing.file_key == file_key then
                stop_playback(state)
                play_next_open(state)
            end
            prune_device(device_key, state)
            return
        end

        local entry: OpenStrangeFile = {
            key = file_key,
            holder = ev.holder,
            uid = ev.uid,
            revision = ev.revision,
            notes = notes,
        }
        upsert_open(state, entry)

        local playing = state.playing
        if playing ~= nil and playing.file_key == file_key and playing.revision == ev.revision then
            return
        end
        if playing ~= nil then
            stop_playback(state)
        end
        start_playback(state, entry)
        prune_device(device_key, state)
    else
        if ev.viewers ~= 0 then
            return
        end
        local state = devices_by_key[device_key]
        if state == nil then
            return
        end
        if state.device.alive ~= true then
            devices_by_key[device_key] = nil
            return
        end
        remove_open(state, file_key)
        if state.playing ~= nil and state.playing.file_key == file_key then
            stop_playback(state)
            play_next_open(state)
        end
        prune_device(device_key, state)
    end
end

-- The engine's answer to `start_playback`: confirm it, or fall through to
-- the next open file when it refused.
local function on_sequence_done(ev: SoundSequenceDonePayload): ()
    local token = ev.token
    if type(token) ~= "table" then
        return
    end
    local state = devices_by_key[tostring(token.device)]
    local playing = if state ~= nil then state.playing else nil
    if state == nil or playing == nil or playing.serial ~= token.serial then
        return
    end
    local entry = state.open_files[playing.file_key]
    if ev.result ~= "done" then
        state.playing = nil
        if entry ~= nil then
            entry.refused = true
        end
        play_next_open(state)
        prune_device(tostring(token.device), state)
        return
    end
    playing.started = true
    sim.ledger.record({
        kind = "lunatic/tfs:strange_disk_audio",
        fields = {
            device = state.device,
            playing = true,
            notes = if entry ~= nil then #entry.notes else 0,
        },
    })
end

function reader.read(body: string): Presentation?
    local decoded = strange_disk.parse(body)
    if decoded == nil then
        return nil
    end
    return {
        bitmap = {
            width = decoded.width,
            height = decoded.height,
            palette = COLORS,
            pixels = decoded.pixels,
        },
    }
end

function reader.register()
    sim.documents.reader.register("strange_disk", reader.read)
    if not registered then
        registered = true
        sim.handle("documents.view.done", { kind = "react" }, on_file_view)
        sim.handle("sound.sequence.done", { kind = "react", issued_by_me = true }, on_sequence_done)
    end
end

return reader
