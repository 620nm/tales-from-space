-- The finished windoor's maintenance panel: a screwdriver opens it on an
-- open leaf, and a crowbar behind it leaves a wired frame and the circuit
-- (tg code/game/machinery/doors/windowdoor.dm:396-453).
local airlock_electronics = require("@lib/access/airlock_electronics")
local rules = require("@lib/action_rules")
local sides = require("@lib/access/windoor_sides")
local ui_label = require("@lib/ui_label")
local windoor_assembly = require("@lib/access/windoor_assembly")

local windoor_panel = {}

windoor_panel.FLAG = "panel_open"

local PANEL = "lunatic/tfs:windoor_panel"
local send = windoor_assembly.send

-- The leaf's three panel rows.
function windoor_panel.actions(): { rules.Action }
    local need_open: { rules.Refusal } = {
        {
            when = rules.fact("target.door_open", false),
            label = ui_label.pack("lunatic/tfs:lib.windoor_assembly.panel_needs_open"),
        },
    }
    local panel_open = rules.fact("target.flag", windoor_panel.FLAG)
    return {
        {
            id = "open_panel",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.open_panel",
            held = rules.fact("held.proto", "screwdriver"),
            uses_held = true,
            target = { ["not"] = panel_open },
            refuse = need_open,
        },
        {
            id = "close_panel",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.close_panel",
            held = rules.fact("held.proto", "screwdriver"),
            uses_held = true,
            target = panel_open,
            refuse = need_open,
        },
        {
            id = "remove_electronics",
            gesture = "primary",
            route = "receiver",
            label = "lunatic/tfs:ui.affordance.remove_electronics",
            held = rules.fact("held.proto", "crowbar"),
            uses_held = true,
            target = { all = { panel_open, rules.fact("target.door_open", true) } },
        },
    }
end

function windoor_panel.is_open(leaf: Handle): boolean
    return sim.field.get(leaf, PANEL) == true
end

-- A screwdriver flips the panel of an open, resting leaf (windowdoor.dm:396-405).
function windoor_panel.toggle(leaf: Handle, actor: Handle, door: DoorState): windoor_assembly.UseResult
    if not door.open or door.moving then
        send(actor, "lunatic/tfs:lib.windoor_assembly.panel_needs_open")
        return true
    end
    local open = not windoor_panel.is_open(leaf)
    if sim.field.set({ entity = leaf, key = PANEL, value = open }) ~= nil then
        send(actor, windoor_assembly.BLOCKED)
        return true
    end
    sim.hints.set_flag({ entity = leaf, flag = windoor_panel.FLAG, on = open })
    send(actor, if open
        then "lunatic/tfs:lib.windoor_assembly.panel_opened"
        else "lunatic/tfs:lib.windoor_assembly.panel_closed")
    return true
end

local function extractable(leaf: Handle): boolean
    local door = sim.door.state(leaf)
    return door ~= nil and door.open and not door.moving and windoor_panel.is_open(leaf)
end

-- The leaf's requirement as one word a board can carry, or nil when it is
-- not one word or would not fit the board.
local function access_word(leaf: Handle): string?
    local requirements = sim.access.requirement_of(leaf)
    local requirement = if requirements then requirements.door else nil
    if requirement == nil then
        return ""
    end
    local word = requirement:word()
    if word == nil or #word > airlock_electronics.ACCESS_MAX_BYTES then
        return nil
    end
    return word
end

-- The leaf's free sides as a circuit carries them (tg's board keeps its
-- `unres_sides`, airlock_electronics.dm:11).
local function free_sides(leaf: Handle): string
    local parts: { string } = {}
    for _, dir in airlock_electronics.SIDES do
        if sides.is_free(leaf, dir) then
            parts[#parts + 1] = dir
        end
    end
    return table.concat(parts, ",")
end

-- A crowbar behind the open panel (windowdoor.dm:407-453): the frame takes
-- the leaf's paint as its hand, and a circuit carrying the leaf's current
-- requirement comes out even from a mapped leaf that never held one
-- (:441-447). A door's requirement is placement text, so it has a word.
function windoor_panel.extract(ev: InteractionUsePayload, damaged: (Handle) -> boolean): windoor_assembly.UseResult
    local leaf, actor, crowbar = ev.subject, ev.actor, ev.implement
    local paint = leaf.paint
    if crowbar == nil or (paint ~= "left" and paint ~= "right") or access_word(leaf) == nil then
        send(actor, windoor_assembly.BLOCKED)
        return true
    end
    local hand: windoor_assembly.Hand = if paint == "right" then "right" else "left"
    local state = windoor_assembly.state_of({ secure = leaf.prototype == "windoor_secure", hand = hand, stage = "wired" })
    if windoor_assembly.exchange(leaf, windoor_assembly.ANCHORED, state, nil) == nil then
        send(actor, windoor_assembly.BLOCKED)
        return true
    end
    send(actor, "lunatic/tfs:lib.windoor_assembly.extract_start")
    sim.sound.play({ sound = "crowbar", at = ev.at })
    windoor_assembly.work(actor, leaf, crowbar, function()
        return extractable(leaf)
    end, function()
        local word = access_word(leaf)
        local command = windoor_assembly.exchange(leaf, windoor_assembly.ANCHORED, state, nil)
        if word == nil or command == nil then
            send(actor, windoor_assembly.BLOCKED)
            return
        end
        local burned = damaged(leaf)
        local name = sim.field.get(leaf, airlock_electronics.NAME)
        local token: windoor_assembly.Token = {
            kind = "extract",
            done = if burned
                then "lunatic/tfs:lib.windoor_assembly.discard_damaged"
                else "lunatic/tfs:lib.airlock_electronics.removed",
            burned = burned,
            access = word,
            name = if type(name) == "string" then name else "",
            free = free_sides(leaf),
        }
        if not windoor_assembly.replace(command, actor, token) then
            send(actor, windoor_assembly.BLOCKED)
        end
    end)
    return true
end

-- The circuit an extraction's token carries lands beside the frame once
-- the frame stands; false when it should and does not.
local function minted(token: any, at: TileAddress): boolean
    if token.burned == true then
        return true
    end
    local config = airlock_electronics.carried(token)
    return config ~= nil and airlock_electronics.mint(at, config)
end

-- `structure.replace.done` on the leaf: the token's circuit lands first;
-- the ticket only says whom to tell.
function windoor_panel.extracted(ev: StructureReplaceDonePayload): ()
    local token, at = ev.token, ev.at
    if type(token) ~= "table" or token.kind ~= "extract" then
        return
    end
    local landed = false
    if ev.result == "done" and at ~= nil then
        landed = minted(token, at)
    end
    windoor_assembly.reply(windoor_assembly.answer(token), if landed then token.done else windoor_assembly.BLOCKED)
end

function windoor_panel.register(): ()
    sim.define("entity_field", PANEL, { schema = "bool", replicate = "server" })
end

return windoor_panel
