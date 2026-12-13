-- The windoor assembly ladder and the finished leaf's maintenance panel.
-- A loose frame bolts down into a face frame, is wired, takes a door
-- circuit and is pried into a working leaf; the leaf's circuit pries back
-- out into a wired frame. tg code/game/objects/structures/windoor_assembly.dm
-- and code/game/machinery/doors/windowdoor.dm:396-453.
local airlock_electronics = require("@lib/access/airlock_electronics")
local assembly = require("@lib/assembly")
local turning = require("@lib/turning")
local ui_label = require("@lib/ui_label")
local welding = require("@lib/welding")

local windoor_assembly = {}

export type Hand = "left" | "right"
export type Stage = "bare" | "wired" | "ready"
export type FrameState = { secure: boolean, hand: Hand, stage: Stage }
type UseResult = boolean | { replaced: boolean }
type Row = { [string]: any }

windoor_assembly.LOOSE = "windoor_assembly"
windoor_assembly.ANCHORED = "windoor_assembly_anchored"
windoor_assembly.FACINGS = { "south", "west", "north", "east" }
windoor_assembly.PANEL_FLAG = "panel_open"

-- Every step but the hand flip takes tg's four seconds
-- (windoor_assembly.dm:113,140,169,213,231,284,307,329; windowdoor.dm:418).
local WORK_SECONDS = 4.0
-- tg drops five reinforced glass, and four rods from a secure frame
-- (windoor_assembly.dm:198-205); two plasteel secure it (:105-122).
local RGLASS = 5
local SECURE_RODS = 4
local PLASTEEL = 2
local CABLE = 1

-- Which way a built leaf slides; `windoor_hand` is the sides grant.
local HAND = "lunatic/tfs:windoor_slide_hand"
local PANEL = "lunatic/tfs:windoor_panel"
local FINISH = "lunatic/tfs:windoor/finish"
local BASES = { "left", "right", "secure_left", "secure_right" }
local SECURE_OF: { [string]: string } = { left = "secure_left", right = "secure_right" }
local FLIPPED: { [string]: string } =
    { left = "right", right = "left", secure_left = "secure_right", secure_right = "secure_left" }

local function send(actor: Handle, key: string): ()
    if actor.alive then
        sim.message.send({ recipient = actor, message = sim.msg(key, {}) })
    end
end

local function state_fact(state: string): { fact: string, value: string }
    return { fact = "target.state", value = state }
end

local function any_state(suffix: string): Row
    local clauses = {}
    for _, base in BASES do
        clauses[#clauses + 1] = state_fact(base .. suffix)
    end
    return { any = clauses }
end

local function held(proto: string): { fact: string, value: string }
    return { fact = "held.proto", value = proto }
end

-- The frame a state word names, or nil for a word no frame wears.
function windoor_assembly.parse(state: string?): FrameState?
    if state == nil then
        return nil
    end
    local secure = string.sub(state, 1, 7) == "secure_"
    local rest = if secure then string.sub(state, 8) else state
    local hand: Hand
    if string.sub(rest, 1, 4) == "left" then
        hand = "left"
    elseif string.sub(rest, 1, 5) == "right" then
        hand = "right"
    else
        return nil
    end
    local tail = string.sub(rest, #hand + 1)
    local stage: Stage
    if tail == "" then
        stage = "bare"
    elseif tail == "_wired" then
        stage = "wired"
    elseif tail == "_ready" then
        stage = "ready"
    else
        return nil
    end
    return { secure = secure, hand = hand, stage = stage }
end

function windoor_assembly.state_of(frame: FrameState): string
    local base = if frame.secure then "secure_" .. frame.hand else frame.hand
    if frame.stage == "bare" then
        return base
    end
    return base .. "_" .. frame.stage
end

-- Every state of the bolted frame: bare, wired and holding a circuit.
function windoor_assembly.anchored_states(): { string }
    local states = {}
    for _, suffix in { "", "_wired", "_ready" } do
        for _, base in BASES do
            states[#states + 1] = base .. suffix
        end
    end
    return states
end

function windoor_assembly.loose_states(): { string }
    return table.clone(BASES)
end

-- tg draws the bare and wired frame per hand, grade and dir
-- (windoor_assembly.dm:65-67; assets/sprites/14-windoor.ron).
function windoor_assembly.facing_sprites(states: { string }): { [string]: { [string]: string } }
    local rows: { [string]: { [string]: string } } = {}
    for _, state in states do
        local frame = assert(windoor_assembly.parse(state))
        local stem = "windoor_frame_" .. (if frame.secure then "secure_" else "") .. frame.hand
        if frame.stage ~= "bare" then
            stem ..= "_wired"
        end
        rows[state] = { north = stem .. "_n", south = stem .. "_s", east = stem .. "_e", west = stem .. "_w" }
    end
    return rows
end

local function reinforce(at: string): Row
    return {
        at = at,
        with = { plasteel = PLASTEEL },
        secs = WORK_SECONDS,
        to = SECURE_OF[at],
        hint = assembly.next(ui_label.pack("lunatic/tfs:ui.affordance.reinforce_windoor")),
        start = "lunatic/tfs:lib.windoor_assembly.reinforce_start",
        done = "lunatic/tfs:lib.windoor_assembly.reinforce_done",
    }
end

-- Plasteel secures a frame either side of the bolts (:105-125).
function windoor_assembly.loose_transitions(): { Row }
    return { reinforce("left"), reinforce("right") }
end

-- Plasteel, cable in and out, and the torch on a bare bolted frame
-- (:105-150, 182-207, 273-293).
function windoor_assembly.anchored_transitions(): { Row }
    local rows = { reinforce("left"), reinforce("right") }
    for _, base in BASES do
        rows[#rows + 1] = {
            at = base,
            with = { cable_coil = CABLE },
            secs = WORK_SECONDS,
            to = base .. "_wired",
            hint = assembly.next(ui_label.pack("lunatic/tfs:ui.affordance.wire_frame")),
            start = "lunatic/tfs:lib.windoor_assembly.wire_start",
            done = "lunatic/tfs:lib.windoor_assembly.wire_done",
        }
        rows[#rows + 1] = {
            sound = "wirecutter",
            at = base .. "_wired",
            tool = "cutters",
            secs = WORK_SECONDS,
            yields = { cable_coil = CABLE },
            to = base,
            hint = assembly.back(),
            start = "lunatic/tfs:lib.windoor_assembly.cut_start",
            done = "lunatic/tfs:lib.windoor_assembly.cut_done",
        }
        local secure = assert(windoor_assembly.parse(base)).secure
        rows[#rows + 1] = {
            sound = "weld",
            at = base,
            tool = "welder",
            secs = WORK_SECONDS,
            yields = if secure then { rglass = RGLASS, rod = SECURE_RODS } else { rglass = RGLASS },
            gone = true,
            hint = welding.lit(assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.dismantle_frame"))),
            start = "lunatic/tfs:lib.windoor_assembly.weld_start",
            done = "lunatic/tfs:lib.windoor_assembly.weld_done",
        }
    end
    return rows
end

function windoor_assembly.loose_actions(): { Row }
    return {
        {
            id = "anchor",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.anchor",
            held = held("wrench"),
            uses_held = true,
        },
    }
end

function windoor_assembly.loose_labels(): { [string]: { label: string } }
    local labels = turning.labels()
    labels.secondary = { label = "lunatic/tfs:ui.affordance.flip_windoor" }
    return labels
end

function windoor_assembly.anchored_actions(): { Row }
    local wired, ready = any_state("_wired"), any_state("_ready")
    return {
        {
            id = "unanchor",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.unanchor",
            held = held("wrench"),
            uses_held = true,
            target = any_state(""),
        },
        {
            id = "install_electronics",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.install_electronics",
            held = held(airlock_electronics.PROTOTYPE),
            uses_held = true,
            target = wired,
        },
        {
            id = "remove_electronics",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.remove_electronics",
            held = held("screwdriver"),
            uses_held = true,
            target = ready,
        },
        {
            id = "finish_windoor",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.finish_windoor",
            held = held("crowbar"),
            uses_held = true,
            target = { any = { wired, ready } },
            refuse = {
                {
                    when = wired,
                    label = ui_label.pack("lunatic/tfs:lib.windoor_assembly.missing_electronics"),
                },
            },
        },
    }
end

-- The finished leaf's three panel rows (windowdoor.dm:396-453).
function windoor_assembly.panel_actions(): { Row }
    local need_open = {
        {
            when = { fact = "target.door_open", value = "false" },
            label = ui_label.pack("lunatic/tfs:lib.windoor_assembly.panel_needs_open"),
        },
    }
    local panel_open = { fact = "target.flag", value = windoor_assembly.PANEL_FLAG }
    return {
        {
            id = "open_panel",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.open_panel",
            held = held("screwdriver"),
            uses_held = true,
            target = { ["not"] = panel_open },
            refuse = need_open,
        },
        {
            id = "close_panel",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.close_panel",
            held = held("screwdriver"),
            uses_held = true,
            target = panel_open,
            refuse = need_open,
        },
        {
            id = "remove_electronics",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.remove_electronics",
            held = held("crowbar"),
            uses_held = true,
            target = { all = { panel_open, { fact = "target.door_open", value = "true" } } },
        },
    }
end

-- One four-second job on `subject`: the tool stays in hand, and `still`
-- re-asks the world when the wait ends.
local function work(actor: Handle, subject: Handle, tool: Handle, still: () -> boolean, finish: () -> ()): ()
    sim.spawn_task(actor, function()
        if sim.do_after(actor, WORK_SECONDS, { subject = subject, target_stationary = true }) ~= "ok" then
            send(actor, "lunatic/tfs:lib.windoor_assembly.stopped")
            return
        end
        if not actor.alive or not subject.alive or sim.custody.holder(tool) ~= actor or not still() then
            return
        end
        finish()
    end)
end

local function exchange(subject: Handle, definition: string, state: string, props: { [string]: any }?): StructureReplaceCommand?
    local at, facing = subject.tile, subject.facing
    if at == nil or facing == nil then
        return nil
    end
    local command: StructureReplaceCommand = {
        remove = { subject },
        spawn = { definition = definition, at = at, state = state, facing = facing, props = props },
    }
    return if sim.structure.can_replace(command).ok then command else nil
end

-- Wrench on a loose frame: bolt it onto the edge it faces (:209-240).
local function bolt(ev: InteractionUsePayload, wrench: Handle): UseResult
    local frame, actor = ev.subject, ev.actor
    local state = frame.state
    if state == nil or exchange(frame, windoor_assembly.ANCHORED, state, nil) == nil then
        send(actor, "lunatic/tfs:lib.windoor_assembly.edge_taken")
        return true
    end
    send(actor, "lunatic/tfs:lib.windoor_assembly.secure_start")
    sim.sound.play({ sound = "ratchet", at = ev.at })
    work(actor, frame, wrench, function()
        return frame.state == state
    end, function()
        local command = exchange(frame, windoor_assembly.ANCHORED, state, nil)
        if command == nil or sim.structure.replace(command) ~= nil then
            send(actor, "lunatic/tfs:lib.windoor_assembly.edge_taken")
            return
        end
        sim.sound.play({ sound = "ratchet", at = command.spawn.at })
        send(actor, "lunatic/tfs:lib.windoor_assembly.secure_done")
    end)
    return true
end

-- Right-click with a wrench flips which way a loose leaf will slide (:255-268).
local function flip(ev: InteractionUsePayload): UseResult
    local frame = ev.subject
    local flipped = FLIPPED[frame.state or ""]
    if flipped == nil or sim.appearance.set_state({ entity = frame, state = flipped }) ~= nil then
        return true
    end
    local right = assert(windoor_assembly.parse(flipped)).hand == "right"
    send(ev.actor, if right
        then "lunatic/tfs:lib.windoor_assembly.slides_right"
        else "lunatic/tfs:lib.windoor_assembly.slides_left")
    return true
end

function windoor_assembly.loose_use(ev: InteractionUsePayload): UseResult
    if turning.is_turn(ev) then
        return turning.turn(ev)
    end
    local tool = ev.implement
    if tool == nil or tool.prototype ~= "wrench" then
        return { replaced = false }
    end
    if ev.gesture == "secondary" then
        return flip(ev)
    end
    if ev.gesture == "primary" then
        return bolt(ev, tool)
    end
    return { replaced = false }
end

-- Wrench on a bare bolted frame: back to the loose frame (:242-253).
local function unbolt(ev: InteractionUsePayload, wrench: Handle, state: string): UseResult
    local frame, actor = ev.subject, ev.actor
    send(actor, "lunatic/tfs:lib.windoor_assembly.unsecure_start")
    sim.sound.play({ sound = "ratchet", at = ev.at })
    work(actor, frame, wrench, function()
        return frame.state == state
    end, function()
        local command = exchange(frame, windoor_assembly.LOOSE, state, nil)
        if command == nil or sim.structure.replace(command) ~= nil then
            send(actor, "lunatic/tfs:lib.windoor_assembly.blocked")
            return
        end
        sim.sound.play({ sound = "ratchet", at = command.spawn.at })
        send(actor, "lunatic/tfs:lib.windoor_assembly.unsecure_done")
    end)
    return true
end

-- The circuit goes in whole; the frame keeps what it carried (:152-178).
local function install(ev: InteractionUsePayload, board: Handle, frame_state: FrameState): UseResult
    local frame, actor = ev.subject, ev.actor
    local wired = windoor_assembly.state_of(frame_state)
    local ready = windoor_assembly.state_of({ secure = frame_state.secure, hand = frame_state.hand, stage = "ready" })
    send(actor, "lunatic/tfs:lib.windoor_assembly.install_start")
    sim.sound.play({ sound = "smash", at = ev.at })
    work(actor, frame, board, function()
        return frame.state == wired
    end, function()
        if sim.appearance.set_state({ entity = frame, state = ready }) ~= nil then
            return
        end
        airlock_electronics.write(frame, airlock_electronics.read(board))
        board:consume(nil)
        send(actor, "lunatic/tfs:lib.windoor_assembly.install_done")
    end)
    return true
end

-- A screwdriver takes the circuit back out onto the deck (:295-314).
local function uninstall(ev: InteractionUsePayload, screwdriver: Handle, frame_state: FrameState): UseResult
    local frame, actor = ev.subject, ev.actor
    local ready = windoor_assembly.state_of(frame_state)
    local wired = windoor_assembly.state_of({ secure = frame_state.secure, hand = frame_state.hand, stage = "wired" })
    send(actor, "lunatic/tfs:lib.windoor_assembly.uninstall_start")
    sim.sound.play({ sound = "smash", at = ev.at })
    work(actor, frame, screwdriver, function()
        return frame.state == ready
    end, function()
        local at = frame.tile
        if at == nil or sim.appearance.set_state({ entity = frame, state = wired }) ~= nil then
            return
        end
        airlock_electronics.mint(at, airlock_electronics.read(frame))
        airlock_electronics.forget(frame)
        send(actor, "lunatic/tfs:lib.airlock_electronics.removed")
    end)
    return true
end

-- Every knob the finished leaf reads: the map defaults are not laid under a
-- replacement's bag (finish_door, :355-408).
local function finished_props(frame_state: FrameState, config: airlock_electronics.ElectronicsConfig): { [string]: any }
    local props: { [string]: any } = {
        paint = frame_state.hand,
        open = true,
        free_north = false,
        free_south = false,
        free_east = false,
        free_west = false,
    }
    if config.access ~= "" then
        props.access = config.access
    end
    if config.name ~= "" then
        props.name = config.name
    end
    return props
end

-- A crowbar pries the leaf into the frame; it starts open and shuts (:316-336).
local function finish(ev: InteractionUsePayload, crowbar: Handle, frame_state: FrameState): UseResult
    local frame, actor = ev.subject, ev.actor
    local ready = windoor_assembly.state_of(frame_state)
    local definition = if frame_state.secure then "windoor_secure" else "windoor"
    if exchange(frame, definition, "idle", finished_props(frame_state, airlock_electronics.read(frame))) == nil then
        send(actor, "lunatic/tfs:lib.windoor_assembly.blocked")
        return true
    end
    send(actor, "lunatic/tfs:lib.windoor_assembly.finish_start")
    sim.sound.play({ sound = "crowbar", at = ev.at })
    work(actor, frame, crowbar, function()
        return frame.state == ready
    end, function()
        local config = airlock_electronics.read(frame)
        local command = exchange(frame, definition, "idle", finished_props(frame_state, config))
        if command == nil then
            send(actor, "lunatic/tfs:lib.windoor_assembly.blocked")
            return
        end
        sim.structure.replace({
            remove = command.remove,
            spawn = command.spawn,
            token = { kind = "finish", hand = frame_state.hand, name = config.name },
        })
        send(actor, "lunatic/tfs:lib.windoor_assembly.finish_done")
    end)
    return true
end

function windoor_assembly.anchored_use(ev: InteractionUsePayload): UseResult
    local tool = ev.implement
    local frame_state = windoor_assembly.parse(ev.subject.state)
    if tool == nil or frame_state == nil or ev.gesture ~= "primary" then
        return { replaced = false }
    end
    local proto, stage = tool.prototype, frame_state.stage
    if proto == "wrench" and stage == "bare" then
        return unbolt(ev, tool, windoor_assembly.state_of(frame_state))
    elseif proto == airlock_electronics.PROTOTYPE and stage == "wired" then
        return install(ev, tool, frame_state)
    elseif proto == "screwdriver" and stage == "ready" then
        return uninstall(ev, tool, frame_state)
    elseif proto == "crowbar" and stage == "ready" then
        return finish(ev, tool, frame_state)
    elseif proto == "crowbar" and stage == "wired" then
        send(ev.actor, "lunatic/tfs:lib.windoor_assembly.missing_electronics")
        return true
    end
    return { replaced = false }
end

-- `structure.replace.done` on the bolted frame: the new leaf remembers its
-- hand and name, then shuts as tg's finish_door closes it.
function windoor_assembly.finished(ev: StructureReplaceDonePayload): ()
    local door, token = ev.entity, ev.token
    if ev.result ~= "done" or door == nil or type(token) ~= "table" or token.kind ~= "finish" then
        return
    end
    if token.hand == "left" or token.hand == "right" then
        sim.field.set({ entity = door, key = HAND, value = token.hand })
    end
    if type(token.name) == "string" and token.name ~= "" then
        sim.field.set({ entity = door, key = airlock_electronics.NAME, value = token.name })
    end
    sim.door.close({ subject = door, request_id = FINISH, force = true })
end

-- The finished leaf's maintenance panel.

function windoor_assembly.panel_open(leaf: Handle): boolean
    return sim.field.get(leaf, PANEL) == true
end

-- A screwdriver flips the panel of an open, resting leaf (windowdoor.dm:396-405).
function windoor_assembly.toggle_panel(leaf: Handle, actor: Handle, door: DoorState): UseResult
    if not door.open or door.moving then
        send(actor, "lunatic/tfs:lib.windoor_assembly.panel_needs_open")
        return true
    end
    local open = not windoor_assembly.panel_open(leaf)
    if sim.field.set({ entity = leaf, key = PANEL, value = open }) ~= nil then
        return true
    end
    sim.hints.set_flag({ entity = leaf, flag = windoor_assembly.PANEL_FLAG, on = open })
    send(actor, if open
        then "lunatic/tfs:lib.windoor_assembly.panel_opened"
        else "lunatic/tfs:lib.windoor_assembly.panel_closed")
    return true
end

local function extractable(leaf: Handle): boolean
    local door = sim.door.state(leaf)
    return door ~= nil and door.open and not door.moving and windoor_assembly.panel_open(leaf)
end

-- A crowbar behind the open panel leaves a wired frame and the circuit
-- (windowdoor.dm:407-453). A burned-out circuit is thrown away.
function windoor_assembly.extract(ev: InteractionUsePayload, damaged: (Handle) -> boolean): UseResult
    local leaf, actor, crowbar = ev.subject, ev.actor, ev.implement
    local hand = sim.field.get(leaf, HAND)
    if crowbar == nil or (hand ~= "left" and hand ~= "right") then
        send(actor, "lunatic/tfs:lib.windoor_assembly.hand_unknown")
        return true
    end
    local frame_state: FrameState =
        { secure = leaf.prototype == "windoor_secure", hand = hand, stage = "wired" }
    local state = windoor_assembly.state_of(frame_state)
    if exchange(leaf, windoor_assembly.ANCHORED, state, nil) == nil then
        send(actor, "lunatic/tfs:lib.windoor_assembly.blocked")
        return true
    end
    send(actor, "lunatic/tfs:lib.windoor_assembly.extract_start")
    sim.sound.play({ sound = "crowbar", at = ev.at })
    work(actor, leaf, crowbar, function()
        return extractable(leaf)
    end, function()
        local command = exchange(leaf, windoor_assembly.ANCHORED, state, nil)
        if command == nil then
            send(actor, "lunatic/tfs:lib.windoor_assembly.blocked")
            return
        end
        local burned = damaged(leaf)
        local requirements = sim.access.requirement_of(leaf)
        local requirement = if requirements then requirements.door else nil
        -- A leaf's requirement comes from one placement or circuit word.
        local word = if requirement then requirement:word() or "" else ""
        local name = sim.field.get(leaf, airlock_electronics.NAME)
        sim.structure.replace({
            remove = command.remove,
            spawn = command.spawn,
            token = {
                kind = "extract",
                burned = burned,
                access = word,
                name = if type(name) == "string" then name else "",
            },
        })
        send(actor, if burned
            then "lunatic/tfs:lib.windoor_assembly.discard_damaged"
            else "lunatic/tfs:lib.airlock_electronics.removed")
    end)
    return true
end

-- `structure.replace.done` on the leaf: the circuit lands beside the frame
-- only once the frame stands.
function windoor_assembly.extracted(ev: StructureReplaceDonePayload): ()
    local token, at = ev.token, ev.at
    if ev.result ~= "done" or at == nil or type(token) ~= "table" or token.kind ~= "extract" or token.burned then
        return
    end
    if type(token.access) == "string" and type(token.name) == "string" then
        airlock_electronics.mint(at, { access = token.access, name = token.name })
    end
end

function windoor_assembly.register_leaf(): ()
    sim.define("entity_field", HAND, { schema = { kind = "str", max_bytes = 8 }, replicate = "server" })
    sim.define("entity_field", PANEL, { schema = "bool", replicate = "server" })
end

return windoor_assembly
