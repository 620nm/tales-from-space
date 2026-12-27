-- A belt's button and lever. Each is an endpoint that joins one belt, by a
-- map link or by hand: the first press of a control with no belt joins the
-- nearest, and a multitool moves it to the next one in range. Several may work
-- one belt and all show the same position (lib/process/belt.luau).
-- tg code/modules/recycling/conveyor.dm:414-601.
local belt = require("@lib/process/belt")
local ui_label = require("@lib/ui_label")

local belt_controls = {}

belt_controls.STATES = { belt.STOPPED, belt.FORWARD, belt.REVERSE }
belt_controls.ONE_WAY_FIELD = "lunatic/tfs:belt_one_way"

local MESSAGE = "lunatic/tfs:lib.belt_controls."
local MULTITOOL = "multitool"
local SCREWDRIVER = "screwdriver"

-- What a multitool steps the pace through, tg's typed 0.2 to 20 s in stops.
local PACES: { number } =
    table.freeze({ belt.FASTEST_SECONDS, 0.5, 1, 2, 5, 10, belt.SLOWEST_SECONDS })

-- Who asked for each join still in flight, by its token.
local joining: { [number]: Handle } = {}
local next_token = 0

-- The device block both controls declare.
function belt_controls.link(): { [string]: any }
    return {
        role = "endpoint",
        device_link_interface = true,
        class = belt.CONTROL_CLASS,
        auto_join = "never",
    }
end

local function tool_row(id: string, tool: string): { [string]: any }
    return {
        id = id,
        gesture = "primary",
        route = "receiver",
        label = "lunatic/tfs:ui.affordance." .. id,
        held = { fact = "held.proto", value = tool },
        uses_held = true,
        suggest = true,
        suggest_implement = { item = tool },
    }
end

function belt_controls.actions(is_lever: boolean): { { [string]: any } }
    local rows: { { [string]: any } } = {
        {
            id = "press",
            gesture = "primary",
            route = "receiver",
            label = if is_lever then "lunatic/tfs:ui.affordance.throw_lever" else "lunatic/tfs:ui.affordance.press",
            held = { fact = "held.present", value = "false" },
            needs = ui_label.pack("lunatic/tfs:entity.airlock_button.hand_full"),
        },
        tool_row("choose_belt", MULTITOOL),
    }
    if is_lever then
        rows[#rows + 1] = tool_row("belt_one_way", SCREWDRIVER)
    end
    return rows
end

local function say(actor: Handle, word: string, args: { [string]: Quantity | boolean | number | string }?): ()
    if actor.alive then
        sim.message.send({ recipient = actor, message = sim.msg(MESSAGE .. word, args or {}) })
    end
end

-- The addresses of the belts with a tile in range. A hub listing names no
-- class, so this is what tells a belt from an access point.
local function belts_near(at: TileAddress): { [string]: boolean }
    local macs: { [string]: boolean } = {}
    for _, tile in sim.query.range(at, belt.CONTROL_RADIUS, { prototype = belt.ID }) do
        local link = sim.link_state(tile)
        if link ~= nil then
            macs[link.mac] = true
        end
    end
    return macs
end

-- Joins the belt listed after the one it is on, nearest first and round again.
local function join_next(control: Handle, actor: Handle): ()
    local at = control.tile
    if at == nil then
        return
    end
    local macs = belts_near(at)
    local belts: { LinkHub } = {}
    local current = 0
    for _, hub in sim.query.link_hubs(control, actor) do
        if macs[hub.mac] then
            belts[#belts + 1] = hub
            if hub.connected then
                current = #belts
            end
        end
    end
    if #belts == 0 then
        say(actor, "no_belt")
        return
    end
    local pick = belts[current % #belts + 1]
    if pick.connected then
        say(actor, "only_belt")
        return
    end
    if not pick.online then
        say(actor, "belt_unpowered")
        return
    end
    next_token += 1
    joining[next_token] = actor
    if sim.link.join({ subject = control, hub = pick.mac, actor = actor, token = next_token }) ~= nil then
        joining[next_token] = nil
        say(actor, "join_refused")
    end
end

local function on_join_done(ev: LinkJoinDonePayload): ()
    local token = ev.token
    local actor = if type(token) == "number" then joining[token] else nil
    if actor == nil then
        return
    end
    joining[token] = nil
    say(actor, if ev.result == "done" then "joined" else "join_refused")
end

-- The belt a control works now, or nil after telling `actor` why it has none.
local function working_belt(control: Handle, actor: Handle): Handle?
    local link = sim.link_state(control)
    local node = if link ~= nil and link.state ~= "out_of_range" then belt.of_control(control) else nil
    if node == nil then
        say(actor, "no_belt")
    end
    return node
end

local function press(ev: InteractionUsePayload, is_lever: boolean): ()
    local control, actor = ev.subject, ev.actor
    local link = sim.link_state(control)
    if link ~= nil and link.parent == nil then
        join_next(control, actor)
        return
    end
    local node = working_belt(control, actor)
    local settings = if node ~= nil then belt.settings(node) else nil
    if node == nil or settings == nil then
        return
    end
    -- A running belt stops whichever way it is pushed (conveyor.dm:517-532).
    local running = not settings.running
    local reversed = settings.reversed
    if running and is_lever then
        reversed = ev.gesture == "secondary" and sim.field.get(control, belt_controls.ONE_WAY_FIELD) ~= true
    end
    belt.order(node, running, reversed)
    local sound = if not is_lever then "click" elseif running then "lever_start" else "lever_stop"
    sim.sound.play({ sound = sound, at = ev.at })
end

local function step_pace(control: Handle, actor: Handle): ()
    local node = working_belt(control, actor)
    local settings = if node ~= nil then belt.settings(node) else nil
    if node == nil or settings == nil then
        return
    end
    local seconds = PACES[1]
    for _, pace in PACES do
        if pace > settings.seconds + 0.001 then
            seconds = pace
            break
        end
    end
    if belt.set_pace(node, seconds) then
        say(actor, "pace", { seconds = seconds })
    end
end

local function toggle_one_way(control: Handle, actor: Handle, at: TileAddress): ()
    local one_way = sim.field.get(control, belt_controls.ONE_WAY_FIELD) ~= true
    sim.field.set({ entity = control, key = belt_controls.ONE_WAY_FIELD, value = one_way })
    sim.sound.play({ sound = "click", at = at })
    say(actor, if one_way then "one_way" else "both_ways")
end

local function use(ev: InteractionUsePayload, is_lever: boolean): boolean | { replaced: boolean }
    local tool = ev.implement
    local held = if tool ~= nil then tool.base or tool.prototype else nil
    local primary = ev.gesture == "primary"
    if not primary and not (is_lever and ev.gesture == "secondary") then
        return { replaced = false }
    end
    if held == nil then
        press(ev, is_lever)
    elseif held == MULTITOOL and primary then
        join_next(ev.subject, ev.actor)
    elseif held == MULTITOOL then
        step_pace(ev.subject, ev.actor)
    elseif held == SCREWDRIVER and is_lever and primary then
        toggle_one_way(ev.subject, ev.actor, ev.at)
    else
        return { replaced = false }
    end
    return true
end

local function examine_lines(ev: ExamineLinesPayload, is_lever: boolean): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local control = ev.subject
    if control == nil then
        return { lines = lines }
    end
    local node = belt.of_control(control)
    local settings = if node ~= nil then belt.settings(node) else nil
    if settings == nil then
        local key = MESSAGE .. "examine_unjoined"
        lines[#lines + 1] = { key = key, message = sim.msg(key, {}) }
    else
        local key = MESSAGE .. "examine_pace"
        lines[#lines + 1] = { key = key, message = sim.msg(key, { seconds = settings.seconds }) }
    end
    if is_lever then
        local one_way = sim.field.get(control, belt_controls.ONE_WAY_FIELD) == true
        local key = MESSAGE .. (if one_way then "examine_one_way" else "examine_both_ways")
        lines[#lines + 1] = { key = key, message = sim.msg(key, {}) }
    end
    return { lines = lines }
end

-- Binds one control. The engine sews a map's links after a placed thing's
-- first handler runs, so every control asks for its belt a beat later.
function belt_controls.attach(definition: Definition, is_lever: boolean): ()
    definition:handle("interaction.use", { kind = "replace", route = "interact" }, function(ev: InteractionUsePayload)
        return use(ev, is_lever)
    end)
    definition:handle("examine.lines", { kind = "transform" }, function(ev: ExamineLinesPayload)
        return examine_lines(ev, is_lever)
    end)
    definition:handle("entity.initialize.done", { kind = "react" }, function(ev: EntityInitializeDonePayload)
        belt.refresh_later(ev.entity)
    end)
    definition:handle("link.accept.done", { kind = "react" }, function(ev: LinkAcceptDonePayload)
        belt.refresh_later(ev.self)
    end)
    definition:handle("link.release.done", { kind = "react" }, function(ev: LinkReleaseDonePayload)
        belt.refresh_later(ev.self)
    end)
    definition:handle("link.join.done", { kind = "react", issued_by_me = true }, function(ev: LinkJoinDonePayload)
        on_join_done(ev)
        if ev.subject ~= nil and ev.subject.alive then
            belt.refresh_later(ev.subject)
        end
    end)
end

return belt_controls
