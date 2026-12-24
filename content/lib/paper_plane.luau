-- A sheet of paper folded into a plane: what it does over an open hole.
--
-- Folding follows tg's alt-click (tgstation/code/modules/paperwork/paper.dm:
-- 393-416, `make_plane`) and the plane's own sprites and unfolding
-- (paperplane.dm:4-6, :53, :71-81); the glide and the updraft below are
-- this pack's own design, not a tg rule. A plane is the same sheet in a
-- different appearance state, so it keeps its writing.
local ignition = require("@lib/ignition")
local quarter_turns = require("@lib/quarter_turns")
local residue_kinds = require("@lib/residue_kinds")
local tile_key = require("@lib/tile_key")

local paper_plane = {}

export type TileStep = { x: number, y: number }
export type Updraft = { below_k: number, here_k: number }
-- The facts a heading is read from, shared by the ask and its completion.
export type FallFacts = {
    entity: Handle,
    cause: MotionCause,
    direction_x: number?,
    direction_y: number?,
}

paper_plane.PAPER_ID = "paper"
paper_plane.FLAT_STATE = "flat"
paper_plane.FOLDED_STATE = "folded"
paper_plane.ONFIRE_STATE = "onfire"
-- Entity fields holding the heading a plane surfed off with (0, 0 = none).
paper_plane.HEADING_X_VAR = "lunatic/tfs:plane_heading_x"
paper_plane.HEADING_Y_VAR = "lunatic/tfs:plane_heading_y"
-- Entity field listing the holes (`tile_key`) this plane has
-- surfed since it last rested from a throw, drop or support loss.
paper_plane.SURFED_VAR = "lunatic/tfs:plane_surfed"

-- Tiles a falling plane glides per level it would drop.
local GLIDE_PER_LEVEL = 2
-- Warmer air below the hole than at the plane lifts it (kelvin).
local THERMAL_RISE_K = 40
-- Air this hot below the hole sets the plane alight (kelvin).
local IGNITION_K = 600
-- The updraft's shove along the heading: impulse in N*s on a 1 kg sheet,
-- for this long, carries it a few tiles (the engine's docs/luau-api/forces.md).
local PUSH_STRENGTH = 4
local PUSH_SECONDS = 1
-- How long a burning plane lasts, and the ash it leaves (moles).
local BURN_SECONDS = 3
local ASH_MOLES = 0.05
-- tg's view radius (mod.toml `[view]`): what a crewman sees.
local VISIBLE_RADIUS = 7

local HEADING_FIELDS = { paper_plane.HEADING_X_VAR, paper_plane.HEADING_Y_VAR }
local NO_GLIDE: TileStep = { x = 0, y = 0 }

local function sign(n: number): number
    if n > 0 then
        return 1
    elseif n < 0 then
        return -1
    end
    return 0
end

-- The 8-way step a delta mostly points along; nil for no delta.
local function dominant_step(dx: number, dy: number): TileStep?
    local ax, ay = math.abs(dx), math.abs(dy)
    if ax == 0 and ay == 0 then
        return nil
    elseif ay * 2 <= ax then
        return { x = sign(dx), y = 0 }
    elseif ax * 2 <= ay then
        return { x = 0, y = sign(dy) }
    end
    return { x = sign(dx), y = sign(dy) }
end

-- A throw carries its own direction; a slide has none, so it reads the
-- heading the plane stored when it last surfed.
local function heading(facts: FallFacts): TileStep?
    if facts.cause == "throw_land" then
        local dx, dy = facts.direction_x, facts.direction_y
        if dx == nil or dy == nil then
            return nil
        end
        return dominant_step(dx, dy)
    elseif facts.cause == "slide" then
        local fields = sim.field.read(facts.entity, HEADING_FIELDS)
        local dx = fields[paper_plane.HEADING_X_VAR]
        local dy = fields[paper_plane.HEADING_Y_VAR]
        if type(dx) ~= "number" or type(dy) ~= "number" then
            return nil
        end
        return dominant_step(dx, dy)
    end
    return nil
end

local function is_folded(item: Handle): boolean
    return (item.base or item.prototype) == paper_plane.PAPER_ID
        and item.state == paper_plane.FOLDED_STATE
end
paper_plane.is_folded = is_folded

-- How far a folded plane carries along its heading: twice the levels it
-- would drop. Anything else, or a plane with no heading, drops straight.
function paper_plane.glide(ev: MotionFallPayload): TileStep
    if not is_folded(ev.entity) then
        return NO_GLIDE
    end
    local step = heading(ev)
    if step == nil then
        return NO_GLIDE
    end
    local reach = GLIDE_PER_LEVEL * ev.levels
    return { x = step.x * reach, y = step.y * reach }
end

-- The air where the fall would land (`landing`) against the air at the
-- plane (`at`). Air at ignition heat counts whatever the air at the plane,
-- so a plane over an already-hot hole still catches fire: tg's plane burns
-- whenever it is set alight (paperplane.dm:38, `burn_on_item_ignition`),
-- with no difference test. No landing (a pack with no level height): none.
local function updraft(at: TileAddress, landing: TileAddress?): Updraft?
    if landing == nil then
        return nil
    end
    local below = sim.matter_read(landing.matter)
    local here = sim.matter_read(at.matter)
    if below == nil or here == nil then
        return nil
    end
    local rises = below.temp_k - here.temp_k > THERMAL_RISE_K
    if not rises and below.temp_k < IGNITION_K then
        return nil
    end
    return { below_k = below.temp_k, here_k = here.temp_k }
end
paper_plane.updraft = updraft

local function has_surfed(item: Handle, at: TileAddress): boolean
    local surfed = sim.field.get(item, paper_plane.SURFED_VAR)
    if type(surfed) ~= "table" then
        return false
    end
    local key = tile_key.of(at)
    for _, held in surfed do
        if held == key then
            return true
        end
    end
    return false
end

-- A throw, drop or support loss starts a fresh surf; a slide extends it.
local function mark_surfed(item: Handle, at: TileAddress, cause: MotionCause): ()
    local held = sim.field.get(item, paper_plane.SURFED_VAR)
    local surfed: { string } = {}
    if cause == "slide" and type(held) == "table" then
        for _, key in held do
            if type(key) == "string" then
                surfed[#surfed + 1] = key
            end
        end
    end
    surfed[#surfed + 1] = tile_key.of(at)
    sim.field.set({ entity = item, key = paper_plane.SURFED_VAR, value = surfed })
end

-- A folded plane over rising warm air stays aloft instead of falling, but a
-- slide that settles it on a hole it already surfed (a wall or a bounce
-- brought it back) ends the surf: it falls, so heat cannot loop it.
function paper_plane.rides_thermal(ev: MotionFallPayload): boolean
    if not is_folded(ev.entity) or updraft(ev.at, ev.landing) == nil then
        return false
    end
    return not (ev.cause == "slide" and has_surfed(ev.entity, ev.at))
end

local function say(at: TileAddress, key: string): ()
    sim.message.broadcast({
        at = at,
        radius = VISIBLE_RADIUS,
        message = sim.msg(key, {}),
    })
end

local function set_heading(item: Handle, x: number, y: number): ()
    local fields = sim.field.read(item, HEADING_FIELDS)
    if fields[paper_plane.HEADING_X_VAR] ~= x or fields[paper_plane.HEADING_Y_VAR] ~= y then
        sim.field.set({ entity = item, key = paper_plane.HEADING_X_VAR, value = x })
        sim.field.set({ entity = item, key = paper_plane.HEADING_Y_VAR, value = y })
    end
end

-- Forget the heading and the holes surfed: a plane picked up starts over.
local function forget(item: Handle): ()
    set_heading(item, 0, 0)
    if sim.field.has(item, paper_plane.SURFED_VAR) then
        sim.field.clear({ entity = item, key = paper_plane.SURFED_VAR })
    end
end
paper_plane.forget = forget

-- The deck under the plane has moved: its heading turns along, and the holes it
-- surfed are other tiles now, so it may ride each once more.
function paper_plane.carry(item: Handle, quarters: number): ()
    local fields = sim.field.read(item, HEADING_FIELDS)
    local x, y = fields[paper_plane.HEADING_X_VAR], fields[paper_plane.HEADING_Y_VAR]
    if type(x) == "number" and type(y) == "number" then
        set_heading(item, quarter_turns.step(x, y, quarters))
    end
    if sim.field.has(item, paper_plane.SURFED_VAR) then
        sim.field.clear({ entity = item, key = paper_plane.SURFED_VAR })
    end
end

-- Alight: the flame picture, then ash on the tile it burns out over.
local function ignite(item: Handle, at: TileAddress): ()
    set_heading(item, 0, 0)
    sim.appearance.set_state({ entity = item, state = paper_plane.ONFIRE_STATE })
    say(at, "lunatic/tfs:lib.paper_plane.ignites")
    ignition.expose(at, ignition.FLAME_K)
    sim.spawn_task(item, function()
        sim.sleep(BURN_SECONDS)
        local rest = if item.alive then item.tile else nil
        -- Picked up or stowed meanwhile: there is no tile to burn out over.
        if rest == nil then
            return
        end
        sim.matter.deposit({
            owner = rest.matter,
            substance = "ash",
            moles = ASH_MOLES,
            temp_k = residue_kinds.ash_temp_k,
        })
        sim.entity.despawn({ entity = item })
        say(rest, "lunatic/tfs:lib.paper_plane.burns_out")
    end)
end

-- `motion.fall.done` on the paper definition: a plane that stayed on an
-- updraft is shoved on along its heading (and keeps it for the next ask),
-- or burns when the air below is hot enough. Every other outcome forgets
-- the heading; a fall with no landing changes nothing. The shove and its
-- broadcast happen once per hole surfed.
function paper_plane.on_fall_done(ev: MotionFallDonePayload): ()
    if ev.landing == nil then
        return
    end
    local item = ev.entity
    local lift = if not ev.fell and is_folded(item)
        then updraft(ev.at, ev.landing)
        else nil
    if lift == nil then
        forget(item)
        return
    end
    if lift.below_k >= IGNITION_K then
        ignite(item, ev.at)
        return
    end
    -- A refused fall also stays: it is not a surf, so no second shove.
    local step = heading(ev)
    if step == nil or (ev.cause == "slide" and has_surfed(item, ev.at)) then
        return
    end
    set_heading(item, step.x, step.y)
    mark_surfed(item, ev.at, ev.cause)
    say(ev.at, "lunatic/tfs:lib.paper_plane.rides")
    sim.force.directed({
        target = item,
        direction_x = step.x,
        direction_y = step.y,
        strength = PUSH_STRENGTH,
        duration_seconds = PUSH_SECONDS,
    })
end

return paper_plane
