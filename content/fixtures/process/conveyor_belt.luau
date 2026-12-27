-- The belt's own gestures and what its controls are told
-- (lib/process/belt.luau). Joining, carrying, power and pictures are the
-- engine's.
local belt = require("@lib/process/belt")
local controller = require("@lib/controller")

local content = { id = belt.ID }

local WRENCH = "wrench"
local STATUS = "lunatic/tfs:structures.conveyor_belt."

-- A wrench turns a tile clockwise, and the other way on the right click
-- (conveyor.dm:354-358, 404-408).
local function use(ev: InteractionUsePayload): boolean | { replaced: boolean }
    local tool = ev.implement
    if tool == nil or not tool.alive or (tool.base or tool.prototype) ~= WRENCH then
        return { replaced = false }
    end
    if ev.gesture ~= "primary" and ev.gesture ~= "secondary" then
        return { replaced = false }
    end
    if sim.facing.turn({ entity = ev.subject, clockwise = ev.gesture == "primary" }) ~= nil then
        return { replaced = false }
    end
    sim.sound.play({ sound = "ratchet", at = ev.at })
    return true
end

local function examine(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local tile = ev.subject
    local settings = if tile ~= nil then belt.settings(tile) else nil
    if tile == nil or settings == nil then
        return { lines = lines }
    end
    local word = if sim.is_powered(tile) then belt.position(settings.running, settings.reversed) else "unpowered"
    local key = STATUS .. word
    lines[#lines + 1] = { key = key, message = sim.msg(key, {}) }
    return { lines = lines }
end

if sim ~= nil then
    belt.register()
    local behavior = sim.define("behavior", "lunatic/tfs:conveyor_belt", { prototype = content.id })
    behavior:handle("interaction.use", { kind = "replace", route = "interact" }, use)
    behavior:handle("examine.lines", { kind = "transform" }, examine)
    behavior:handle("conveyance.run.done", { kind = "react" }, belt.on_run)
    behavior:handle("link.message.done", { kind = "react" }, function(ev: LinkMessageDonePayload)
        controller.device(ev)
    end)
    -- A tile laid or turned may join two runs whose controls disagreed. At
    -- boot every control asks for itself.
    behavior:handle("entity.initialize.done", { kind = "react" }, function(ev: EntityInitializeDonePayload)
        if ev.origin == "built" then
            belt.refresh_later(ev.entity)
        end
    end)
    behavior:handle("structure.changed", { kind = "react" }, function(ev: StructureChangedPayload)
        if ev.structure.alive then
            belt.refresh_later(ev.structure)
        end
    end)
end

return content
