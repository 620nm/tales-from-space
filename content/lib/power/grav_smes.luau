local tile_steps = require("@lib/tile_steps")
local ui_label = require("@lib/ui_label")

-- The gravity battery's assembly rules: where the eight parts must stand
-- and face, the wrench that sets a packed ring between two emitters, and the
-- torch weld that fuses the parts into one 3x3 machine.
--
-- Layout, center C, north up:  ring emitter ring / emitter C emitter /
-- ring emitter ring. An emitter's facing is the way its nozzle points, so
-- the north emitter faces south. A ring's facing names the corner arc it
-- draws: north is the north-west arc, then clockwise.

local grav_smes = {}

local WELDER = "welder"
local BODY = "grav_smes"
local EMITTER = "grav_emitter"
local PACKED_RING = "grav_supermagnet"
local RING = "grav_supermagnet_ring"
local ANCHORED = "anchored"
local WELDED = "welded"
local LIT = "lit"
-- Hint flags: whether this part's assembly would weld, and whether this
-- cart would set where it stands. The click inspects again, so a flag a
-- missed event left stale only misleads a tooltip.
grav_smes.ASSEMBLY_READY = "assembly_ready"
grav_smes.RING_FITS = "ring_fits"
-- Far enough to reach every part of an assembly from any one of them.
local REFRESH_TILES = 3

-- The welder's reservoir substance (items/tools/welder.luau `fuel`).
local FUEL = "naphtha"
-- Pack-tuned: tg has no machine like this one. The weld takes three
-- times a tank-frame seam's fuel (tank.dm:675-697 spends 0.3).
local WELD_FUEL_MOLES = 0.9
local WELD_SECONDS = 6.0
local RING_SECONDS = 1.0

type PartSpec = {
    position: string,
    prototype: string,
    facing: string,
    dx: number,
    dy: number,
}

-- Fixed report order: emitters, then rings.
local PARTS: { PartSpec } = {
    { position = "n", prototype = EMITTER, facing = "south", dx = 0, dy = -1 },
    { position = "e", prototype = EMITTER, facing = "west", dx = 1, dy = 0 },
    { position = "s", prototype = EMITTER, facing = "north", dx = 0, dy = 1 },
    { position = "w", prototype = EMITTER, facing = "east", dx = -1, dy = 0 },
    { position = "nw", prototype = RING, facing = "north", dx = -1, dy = -1 },
    { position = "ne", prototype = RING, facing = "east", dx = 1, dy = -1 },
    { position = "se", prototype = RING, facing = "south", dx = 1, dy = 1 },
    { position = "sw", prototype = RING, facing = "west", dx = -1, dy = 1 },
}

local MESSAGE = "lunatic/tfs:lib.grav_smes."

-- Every message key this module speaks, for the roster file to define.
function grav_smes.message_keys(): { string }
    local keys = {
        MESSAGE .. "torch_unlit",
        MESSAGE .. "torch_empty",
        MESSAGE .. "blocked",
        MESSAGE .. "weld_start",
        MESSAGE .. "weld_stopped",
        MESSAGE .. "weld_done",
        MESSAGE .. "welded_fast",
        MESSAGE .. "glass_wrong_cell",
        MESSAGE .. "glass_start",
        MESSAGE .. "stop_first",
        MESSAGE .. "glass_done",
        MESSAGE .. "ring_too_few",
        MESSAGE .. "ring_too_many",
        MESSAGE .. "ring_opposite",
        MESSAGE .. "ring_blocked",
        MESSAGE .. "ring_needs_wrench",
        MESSAGE .. "ring_start",
        MESSAGE .. "ring_stopped",
        MESSAGE .. "ring_done",
    }
    for _, part in PARTS do
        keys[#keys + 1] = MESSAGE .. "missing." .. part.position
        keys[#keys + 1] = MESSAGE .. "loose." .. part.position
        keys[#keys + 1] = MESSAGE .. "facing." .. part.position
    end
    return keys
end

local function send(actor: Handle, key: string): ()
    sim.message.send({ recipient = actor, message = sim.msg(key, {}) })
end

local function part_at(tile: TileAddress, prototype: string): Handle?
    -- A family query includes variants. The assembly requires the exact part.
    for _, candidate in sim.query.things({
        center = tile,
        shape = { circle = { radius = 0 } },
        filter = { prototype = prototype, placement = "placed" },
    }).rows do
        if candidate.alive and candidate.prototype == prototype then
            return candidate
        end
    end
    return nil
end

-- The center a standing part implies: the tile it would stand beside.
local function implied_center(part: Handle, proto: string?): TileAddress?
    local tile = part.tile
    if tile == nil then
        return nil
    end
    local facing = part.facing or "north"
    for _, spec in PARTS do
        if spec.prototype == proto and spec.facing == facing then
            return tile_steps.beside(tile, -spec.dx, -spec.dy)
        end
    end
    return nil
end

type Inspection = {
    center: TileAddress?,
    parts: { Handle },
    refusal: string?,
}

-- Walks the eight positions around a center and names the first thing wrong.
-- `found_parts` is present only when a direct action needs the handles to weld.
local function assembly_refusal(center: TileAddress, found_parts: { Handle }?): string?
    for _, spec in PARTS do
        local at = tile_steps.beside(center, spec.dx, spec.dy)
        local found = if at ~= nil then part_at(at, spec.prototype) else nil
        if found == nil and at ~= nil and spec.prototype == RING and part_at(at, PACKED_RING) ~= nil then
            return MESSAGE .. "loose." .. spec.position
        end
        if found == nil then
            return MESSAGE .. "missing." .. spec.position
        end
        if found.state ~= ANCHORED then
            return MESSAGE .. "loose." .. spec.position
        end
        if found.facing ~= spec.facing then
            return MESSAGE .. "facing." .. spec.position
        end
        if found_parts ~= nil then
            found_parts[#found_parts + 1] = found
        end
    end
    return nil
end

-- Walks the eight positions around the center `part` implies and names the
-- first thing wrong, in the player's words.
local function inspect(part: Handle): Inspection
    local result: Inspection = { center = implied_center(part, part.prototype), parts = {}, refusal = nil }
    local center = result.center
    if center == nil then
        result.refusal = MESSAGE .. "blocked"
        return result
    end
    result.refusal = assembly_refusal(center, result.parts)
    return result
end

type RingFit = {
    facing: string?,
    refusal: string?,
}

local function bolted_emitter_beside(tile: TileAddress, dx: number, dy: number): boolean
    local at = tile_steps.beside(tile, dx, dy)
    local emitter = if at ~= nil then part_at(at, EMITTER) else nil
    return emitter ~= nil and emitter.state == ANCHORED
end

-- Which corner arc a ring takes on `tile`: exactly two bolted emitters must
-- meet at it, and the arc bends round the side they stand on.
local function ring_fit(tile: TileAddress): RingFit
    local north = bolted_emitter_beside(tile, 0, -1)
    local east = bolted_emitter_beside(tile, 1, 0)
    local south = bolted_emitter_beside(tile, 0, 1)
    local west = bolted_emitter_beside(tile, -1, 0)
    local count = (if north then 1 else 0)
        + (if east then 1 else 0)
        + (if south then 1 else 0)
        + (if west then 1 else 0)
    if count < 2 then
        return { refusal = MESSAGE .. "ring_too_few" }
    end
    if count > 2 then
        return { refusal = MESSAGE .. "ring_too_many" }
    end
    if (north and south) or (east and west) then
        return { refusal = MESSAGE .. "ring_opposite" }
    end
    if south then
        return { facing = if east then "north" else "east" }
    end
    return { facing = if west then "south" else "west" }
end

local function ring_replacement(cart: Handle, tile: TileAddress, fit: RingFit): StructureReplaceCommand
    return {
        remove = { cart },
        spawn = { definition = RING, at = tile, state = ANCHORED, facing = fit.facing },
    }
end

-- The packed ring's fit where it stands, as a command, or the refusal said aloud.
local function set_ring_command(cart: Handle, actor: Handle): StructureReplaceCommand?
    local tile = cart.tile
    if tile == nil then
        send(actor, MESSAGE .. "ring_blocked")
        return nil
    end
    local fit = ring_fit(tile)
    if fit.refusal ~= nil then
        send(actor, fit.refusal)
        return nil
    end
    local command = ring_replacement(cart, tile, fit)
    if not sim.structure.can_replace(command).ok then
        send(actor, MESSAGE .. "ring_blocked")
        return nil
    end
    return command
end

-- A wrench on a packed ring: it unfolds into the corner arc between the two
-- emitters beside it, and refuses without them.
function grav_smes.set_ring(ev: InteractionUsePayload): boolean
    local cart, actor = ev.subject, ev.actor
    -- The `set_ring` row admits only a wrench.
    local wrench = assert(ev.implement)
    if set_ring_command(cart, actor) == nil then
        return true
    end
    send(actor, MESSAGE .. "ring_start")
    sim.sound.play({ sound = "ratchet", at = assert(cart.tile) })
    sim.spawn_task(actor, function()
        if sim.do_after(actor, RING_SECONDS, {}) ~= "ok" then
            if actor.alive then
                send(actor, MESSAGE .. "ring_stopped")
            end
            return
        end
        if not actor.alive or not cart.alive or not wrench.alive then
            return
        end
        -- A second look: the cart and the emitters are as free to move as
        -- the actor is.
        local command = set_ring_command(cart, actor)
        if command == nil then
            return
        end
        if sim.structure.replace(command) ~= nil then
            send(actor, MESSAGE .. "ring_blocked")
            return
        end
        sim.sound.play({ sound = "ratchet", at = assert(cart.tile) })
        send(actor, MESSAGE .. "ring_done")
    end)
    return true
end

-- The row every emitter and set ring shares. Both reasons are `hint_only`:
-- `weld` says exactly what is wrong when it is clicked.
function grav_smes.weld_row(): { [string]: any }
    return {
        id = "weld",
        gesture = "primary",
        route = "receiver",
        label = "lunatic/tfs:ui.affordance.weld_assembly",
        held = { fact = "held.proto", value = WELDER },
        uses_held = true,
        suggest_implement = { item = WELDER },
        refuse = {
            {
                when = { ["not"] = { fact = "target.flag", value = grav_smes.ASSEMBLY_READY } },
                label = ui_label.pack(MESSAGE .. "weld_incomplete"),
                hint_only = true,
            },
            {
                when = {
                    all = {
                        { fact = "held.proto", value = WELDER },
                        { ["not"] = { fact = "held.state", value = LIT } },
                    },
                },
                label = ui_label.pack(MESSAGE .. "torch_unlit"),
                hint_only = true,
            },
        },
    }
end

local function same_center(left: TileAddress, right: TileAddress): boolean
    return left.instance == right.instance
        and left.x == right.x
        and left.y == right.y
        and left.z == right.z
end

local function mark(
    part: Handle,
    previous_center: TileAddress?,
    previous_ready: boolean
): (TileAddress?, boolean)
    local proto = part.prototype
    if proto == EMITTER or proto == RING then
        local center = implied_center(part, proto)
        local ready = false
        if center ~= nil then
            if previous_center ~= nil and same_center(center, previous_center) then
                ready = previous_ready
            else
                ready = assembly_refusal(center, nil) == nil
                previous_center = center
                previous_ready = ready
            end
        end
        sim.hints.set_flag({
            entity = part,
            flag = grav_smes.ASSEMBLY_READY,
            on = ready,
        })
    elseif proto == PACKED_RING then
        local tile = part.tile
        sim.hints.set_flag({
            entity = part,
            flag = grav_smes.RING_FITS,
            on = tile ~= nil and ring_fit(tile).refusal == nil,
        })
    end
    return previous_center, previous_ready
end

local function refresh_around(part: Handle): ()
    local tile = if part.alive then part.tile else nil
    if tile == nil then
        return
    end
    local previous_center: TileAddress? = nil
    local previous_ready = false
    for _, near in sim.query.things({
        center = tile,
        shape = { circle = { radius = REFRESH_TILES } },
        filter = { placement = "placed" },
    }).rows do
        if near.alive then
            previous_center, previous_ready = mark(near, previous_center, previous_ready)
        end
    end
end

-- Keeps a part's hint flags, and those of the parts around it, in step
-- with anything that stands, moves or changes state.
function grav_smes.track(definition: any): ()
    definition:handle("entity.initialize.done", { kind = "react" }, function(ev)
        refresh_around(ev.entity)
    end)
    definition:handle("entity.location.changed", { kind = "react" }, function(ev)
        refresh_around(ev.entity)
    end)
    definition:handle("structure.changed", { kind = "react" }, function(ev)
        refresh_around(ev.structure)
    end)
end

local function fuel_moles(torch: Handle): number
    local read = sim.matter_read(torch)
    if read == nil then
        return 0
    end
    local fuel = read.contents[FUEL]
    return if fuel then (fuel.liquid or 0) + (fuel.gas or 0) + (fuel.solid or 0) else 0
end

-- A torch problem, as a message key.
local function torch_refusal(torch: Handle): string?
    if torch.state ~= LIT then
        return MESSAGE .. "torch_unlit"
    end
    if fuel_moles(torch) < WELD_FUEL_MOLES then
        return MESSAGE .. "torch_empty"
    end
    return nil
end

local function replacement(center: TileAddress): StructureReplaceSpawn
    return { definition = BODY, at = center, state = WELDED }
end

-- A lit welder on any anchored emitter or set ring: fuses the eight parts
-- standing around the implied center into the machine.
function grav_smes.weld(ev: InteractionUsePayload): boolean | { replaced: boolean }
    local part, actor, torch = ev.subject, ev.actor, ev.implement
    if torch == nil or not torch.alive or torch.prototype ~= WELDER then
        return { replaced = false }
    end
    local torch_key = torch_refusal(torch)
    if torch_key ~= nil then
        send(actor, torch_key)
        return true
    end
    local inspection = inspect(part)
    if inspection.refusal ~= nil then
        send(actor, inspection.refusal)
        return true
    end
    local center = assert(inspection.center)
    local request: StructureReplaceRequest = { remove = inspection.parts, spawn = replacement(center) }
    if not sim.structure.can_replace(request).ok then
        send(actor, MESSAGE .. "blocked")
        return true
    end
    send(actor, MESSAGE .. "weld_start")
    sim.spawn_task(actor, function()
        if sim.do_after(actor, WELD_SECONDS, {}) ~= "ok" then
            if actor.alive then
                send(actor, MESSAGE .. "weld_stopped")
            end
            return
        end
        if not actor.alive or not part.alive or not torch.alive then
            return
        end
        -- A second look: the work took time, and the torch and the parts
        -- are as free to change as the actor is.
        local torch_again = torch_refusal(torch)
        if torch_again ~= nil then
            send(actor, torch_again)
            return
        end
        local again = inspect(part)
        if again.refusal ~= nil then
            send(actor, again.refusal)
            return
        end
        local center_again = assert(again.center)
        local fresh: StructureReplaceCommand = { remove = again.parts, spawn = replacement(center_again) }
        if not sim.structure.can_replace(fresh).ok then
            send(actor, MESSAGE .. "blocked")
            return
        end
        if sim.structure.replace(fresh) ~= nil then
            send(actor, MESSAGE .. "blocked")
            return
        end
        sim.matter.extract({
            owner = torch,
            amount = WELD_FUEL_MOLES,
            phases = { "liquid", "gas", "solid" },
            substance = FUEL,
        })
        send(actor, MESSAGE .. "weld_done")
    end)
    return true
end

return grav_smes
