local assembly = require("@lib/assembly")
local ignition = require("@lib/ignition")
local ui_label = require("@lib/ui_label")

-- The gas turbine's three sections and its console: what each section
-- declares, and the discrete verbs tg's turbine.dm runs at a click. A
-- compressor stands behind the core rotor and the outlet ahead of it,
-- along the rotor's facing; the rotor checks the line. Reaching the
-- console is the device network's business instead of a multitool's
-- (lib/power/gas_turbine_service.luau). Running is
-- lib/power/gas_turbine_run.luau and gas_turbine_turns.luau.
local gas_turbine = {}

gas_turbine.COMPRESSOR = "inlet_compressor"
gas_turbine.CORE = "core_rotor"
gas_turbine.OUTLET = "turbine_outlet"
gas_turbine.STEAM_INLET = "steam_inlet"
gas_turbine.STEAM_CORE = "steam_core"
gas_turbine.STEAM_OUTLET = "steam_exhaust"
gas_turbine.CONSOLE = "turbine_computer"
gas_turbine.SECTIONS = { gas_turbine.COMPRESSOR, gas_turbine.CORE, gas_turbine.OUTLET }
gas_turbine.STEAM_SECTIONS = {
    gas_turbine.STEAM_INLET,
    gas_turbine.STEAM_CORE,
    gas_turbine.STEAM_OUTLET,
}
gas_turbine.ALL_SECTIONS = {
    gas_turbine.COMPRESSOR,
    gas_turbine.CORE,
    gas_turbine.OUTLET,
    gas_turbine.STEAM_INLET,
    gas_turbine.STEAM_CORE,
    gas_turbine.STEAM_OUTLET,
}

type Family = { read compressor: string, read core: string, read outlet: string }
local GAS_FAMILY: Family = table.freeze({
    compressor = gas_turbine.COMPRESSOR,
    core = gas_turbine.CORE,
    outlet = gas_turbine.OUTLET,
})
local STEAM_FAMILY: Family = table.freeze({
    compressor = gas_turbine.STEAM_INLET,
    core = gas_turbine.STEAM_CORE,
    outlet = gas_turbine.STEAM_OUTLET,
})
local FAMILY_BY_PROTO: { read [string]: Family } = table.freeze({
    [gas_turbine.COMPRESSOR] = GAS_FAMILY,
    [gas_turbine.CORE] = GAS_FAMILY,
    [gas_turbine.OUTLET] = GAS_FAMILY,
    [gas_turbine.STEAM_INLET] = STEAM_FAMILY,
    [gas_turbine.STEAM_CORE] = STEAM_FAMILY,
    [gas_turbine.STEAM_OUTLET] = STEAM_FAMILY,
})

local CLOSED = "closed"
local OPEN = "open"
local RUNNING = "running"

-- Panel shut, panel open (tg's `panel_open`), then shut and turning (tg's
-- `<prefix>_on` overlay while the rotor is active, turbine.dm:117-128).
gas_turbine.STATES = { CLOSED, OPEN, RUNNING }
gas_turbine.CLOSED = CLOSED
gas_turbine.OPEN = OPEN
gas_turbine.RUNNING = RUNNING
-- The states the running loop moves a section between; the panel steps
-- own the rest (the engine's docs/content-schema/structures.md).
gas_turbine.SCRIPTED_STATES = { CLOSED, RUNNING }
-- tg's machines default to SOUTH.
gas_turbine.FACINGS = { "south", "west", "north", "east" }

-- Whether the rotor last found its line whole (tg `all_parts_connected`).
-- A reader asks `connected`, which checks the line again.
gas_turbine.LINKED = "lunatic/tfs:turbine_linked"
-- The rotor's map knob: a placement that sets it starts the rotor's first
-- run once its line links at stand-up (lib/power/gas_turbine_run.luau).
gas_turbine.STARTS_RUNNING = "lunatic/tfs:turbine_starts_running"
gas_turbine.STEAM_STATE = "lunatic/tfs:steam_turbine_state"

-- Every line is the pack's own sentence for one of tg's: the refusals for
-- the balloons of turbine.dm:519-558, `linked` for :466.
local MESSAGE = "lunatic/tfs:lib.gas_turbine."
local REFUSALS = {
    "wrong_way",
    "missing_compressor",
    "compressor_misaligned",
    "compressor_panel_open",
    "missing_turbine",
    "turbine_misaligned",
    "turbine_panel_open",
    "not_facing_away",
}
-- A running section's panel stays shut (`screwdriver_act`, turbine.dm:169-171).
local STOP_FIRST = MESSAGE .. "stop_first"
-- The rotor's examine hint while its line is not linked (turbine.dm:438-439).
local UNLINKED = MESSAGE .. "unlinked"

-- Every key this module sends, for the roster file to define.
function gas_turbine.message_keys(): { string }
    local keys = {
        MESSAGE .. "linked",
        STOP_FIRST,
        UNLINKED,
    }
    for _, refusal in REFUSALS do
        keys[#keys + 1] = MESSAGE .. refusal
    end
    return keys
end

local SUFFIX: { [string]: string } = { north = "n", south = "s", east = "e", west = "w" }
local STEP: { [string]: { number } } = {
    north = { 0, -1 },
    south = { 0, 1 },
    east = { 1, 0 },
    west = { -1, 0 },
}
local REVERSE: { [string]: string } =
    { north = "south", south = "north", east = "west", west = "east" }

-- The three pictures both families wear, one per section.
export type SectionArt = "inlet" | "core" | "exhaust"

-- Which side of the core its terminal stands on, looking along the flow:
-- "right" or "left". Every core wears this one side.
local TERMINAL_SIDE: "right" | "left" = "right"
local RIGHT_OF: { [string]: string } =
    { north = "east", east = "south", south = "west", west = "north" }

-- The compass side the terminal of a core facing `facing` looks to.
local function terminal_face(facing: string): string
    local right = RIGHT_OF[facing]
    return if TERMINAL_SIDE == "right" then right else REVERSE[right]
end

-- The letter a section's picture and layers end in. The core's are named by
-- its terminal's side, the other two by the way the gas flows.
function gas_turbine.art_suffix(art: SectionArt, facing: string): string
    return SUFFIX[if art == "core" then terminal_face(facing) else facing]
end

-- The picture of `art` in `state` (assets/sprites/63-gas-turbine.ron). A
-- running inlet or core is its shut picture under layers; a running exhaust
-- has an empty bay for the turning rotor (lib/power/turbine_look.luau).
local function picture(art: SectionArt, state: string, facing: string): string
    local drawn = if state == RUNNING and art ~= "exhaust" then CLOSED else state
    return "turbine_" .. art .. "_" .. drawn .. "_" .. gas_turbine.art_suffix(art, facing)
end

function gas_turbine.facing_sprites(art: SectionArt): { [string]: { [string]: string } }
    local pictures: { [string]: { [string]: string } } = {}
    for _, state in gas_turbine.STATES do
        local row: { [string]: string } = {}
        for _, facing in gas_turbine.FACINGS do
            row[facing] = picture(art, state, facing)
        end
        pictures[state] = row
    end
    return pictures
end

-- Each state's picture facing south, the way a section stands by default.
function gas_turbine.state_sprites(art: SectionArt): { [string]: string }
    local pictures: { [string]: string } = {}
    for _, state in gas_turbine.STATES do
        pictures[state] = picture(art, state, "south")
    end
    return pictures
end

-- A section's panel and teardown. The screwdriver toggles the panel at no
-- delay (`screwdriver_act`, turbine.dm:167-184), and is refused while the
-- turbine runs (:169-171); the crowbar takes an
-- open section apart at no delay (`default_deconstruction_crowbar`,
-- _machinery.dm:912-923), leaving the frame it came from with the board,
-- the board's ten units and the frame's five lengths of cable.
function gas_turbine.section_transitions(prototype: string): { { [string]: any } }
    local words = "lunatic/tfs:entity." .. prototype .. "."
    return {
        {
            sound = "smash",
            at = CLOSED,
            tool = "screwdriver",
            to = OPEN,
            hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.open_panel") },
            done = "lunatic/tfs:lib.gas_turbine.panel_opened",
        },
        {
            sound = "smash",
            at = OPEN,
            tool = "screwdriver",
            to = CLOSED,
            hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.close_panel") },
            done = "lunatic/tfs:lib.gas_turbine.panel_closed",
        },
        {
            at = RUNNING,
            tool = "screwdriver",
            hint = { label = ui_label.pack("lunatic/tfs:ui.affordance.open_panel") },
            refuse = { { when = true, label = ui_label.pack(STOP_FIRST) } },
        },
        {
            sound = "crowbar",
            at = OPEN,
            tool = "crowbar",
            hint = assembly.back(ui_label.pack("lunatic/tfs:ui.affordance.deconstruct")),
            gone = true,
            leaves = "machine_frame",
            yields = {
                ["machine_board." .. prototype] = 1,
                cable_coil = 10,
                metal = 5,
            },
            done = words .. "deconstructed",
        },
    }
end

-- The bare-hand row on the core rotor: check the line, the pack's words
-- for tg's "Link/Log parts" screentip (turbine.dm:427-432), offered with
-- the panel shut. tg wants its multitool here; this pack's line is a
-- physical thing a hand at the rotor can prove, and the console finds
-- the rotor on the device network (lib/power/gas_turbine_service.luau).
function gas_turbine.check_line_row(): { [string]: any }
    return {
        id = "check_line",
        gesture = "primary",
        route = "receiver",
        label = "lunatic/tfs:ui.affordance.check_line",
        target = { fact = "target.state", value = CLOSED },
        held = { fact = "held.present", value = "false" },
    }
end

local function send(actor: Handle, key: string): ()
    sim.message.send({ recipient = actor, message = sim.msg(MESSAGE .. key, {}) })
end

local function prototype_of(thing: Handle): string?
    return thing.base or thing.prototype
end

local function family_of(section: Handle): Family?
    local kind = prototype_of(section)
    return if kind ~= nil then FAMILY_BY_PROTO[kind] else nil
end

function gas_turbine.is_core(section: Handle): boolean
    local kind = prototype_of(section)
    return kind == gas_turbine.CORE or kind == gas_turbine.STEAM_CORE
end

function gas_turbine.is_inlet(section: Handle): boolean
    local kind = prototype_of(section)
    return kind == gas_turbine.COMPRESSOR or kind == gas_turbine.STEAM_INLET
end

function gas_turbine.is_steam(section: Handle): boolean
    return family_of(section) == STEAM_FAMILY
end

local function beside(tile: TileAddress?, facing: string, sign: number): TileAddress?
    if tile == nil then
        return nil
    end
    local step = STEP[facing]
    return ignition.tile_beside(tile, step[1] * sign, step[2] * sign)
end

local function section_at(tile: TileAddress?, prototype: string): Handle?
    if tile == nil then
        return nil
    end
    for _, candidate in sim.query.range(tile, 0, { prototype = prototype }) do
        if candidate.alive and prototype_of(candidate) == prototype then
            return candidate
        end
    end
    return nil
end

-- Every section declares `facings`, so its handle always reads one.
local function facing_of(section: Handle): string
    local facing = section.facing
    if facing == nil then
        error("gas_turbine: " .. tostring(prototype_of(section)) .. " reads no facing")
    end
    return facing
end

local function aligned_facing(own: string, facing: string): boolean
    return own == facing or own == REVERSE[facing]
end

-- The tile one step along a section's own facing (`get_step(loc, dir)`), or
-- one step behind it with `sign = -1`; nil past the map edge.
local function along(section: Handle, sign: number): TileAddress?
    return beside(section.tile, facing_of(section), sign)
end
gas_turbine.along = along

-- The compressor behind a rotor and the outlet ahead of it, either nil
-- where none stands; `inspect` says whether they make a line.
function gas_turbine.ends(core: Handle): (Handle?, Handle?)
    local fam = family_of(core)
    if fam == nil then
        return nil, nil
    end
    local tile = core.tile
    local facing = facing_of(core)
    return section_at(beside(tile, facing, -1), fam.compressor),
        section_at(beside(tile, facing, 1), fam.outlet)
end

-- The rotor a section turns with: itself, the one ahead of a compressor, or
-- the one behind an outlet; nil where none stands.
function gas_turbine.core_of(section: Handle): Handle?
    local fam = family_of(section)
    if fam == nil then
        return nil
    end
    local kind = prototype_of(section)
    if kind == fam.core then
        return section
    end
    local sign = if kind == fam.compressor
        then 1
        elseif kind == fam.outlet then -1
        else 0
    if sign == 0 then
        return nil
    end
    return section_at(along(section, sign), fam.core)
end

-- tg's `core_rotor/activate_parts` (turbine.dm:497-572), its checks in its
-- order: nil when the line is whole, else the refusal it names. The part
-- checks fall away: a section's socket cannot stand empty here.
local function inspect(core: Handle): string?
    local fam = family_of(core)
    if fam == nil then
        return "missing_compressor"
    end
    local tile = core.tile
    local facing = facing_of(core)
    local behind, ahead = beside(tile, facing, -1), beside(tile, facing, 1)
    local compressor = section_at(behind, fam.compressor)
    local turbine = section_at(ahead, fam.outlet)
    if compressor == nil and turbine == nil then
        local reversed = section_at(ahead, fam.compressor) ~= nil
            or section_at(behind, fam.outlet) ~= nil
        if reversed then
            return "wrong_way"
        end
    end
    if compressor == nil then
        return "missing_compressor"
    end
    local comp_facing = facing_of(compressor)
    if not aligned_facing(comp_facing, facing) then
        return "compressor_misaligned"
    end
    if compressor.state == OPEN then
        return "compressor_panel_open"
    end
    if turbine == nil then
        return "missing_turbine"
    end
    local turb_facing = facing_of(turbine)
    if not aligned_facing(turb_facing, facing) then
        return "turbine_misaligned"
    end
    if turbine.state == OPEN then
        return "turbine_panel_open"
    end
    -- tg: all three face the same way, which reads as the ends facing apart
    -- (:556-559); two reversed ends are not a valid line either.
    if comp_facing ~= facing or turb_facing ~= facing then
        return "not_facing_away"
    end
    return nil
end
gas_turbine.inspect = inspect

-- Checks the line and remembers the answer; an actor hears a refusal.
local function link(core: Handle, actor: Handle?): boolean
    local refusal = inspect(core)
    if refusal == nil then
        sim.field.set({ entity = core, key = gas_turbine.LINKED, value = true })
    else
        sim.field.clear({ entity = core, key = gas_turbine.LINKED })
    end
    if refusal ~= nil and actor ~= nil then
        send(actor, refusal)
    end
    return refusal == nil
end

-- Whether the rotor's line is linked and still whole: tg's `check_only`
-- pass (turbine.dm:626). A section gone without its panel opening first (a
-- blast, a staff delete) leaves the flag stale, which this read clears.
local function connected(core: Handle): boolean
    return sim.field.get(core, gas_turbine.LINKED) == true and link(core, nil)
end
gas_turbine.connected = connected

-- The rotors a section can belong to: itself, or one a step away in its family.
local function cores_around(section: Handle): { Handle }
    local fam = family_of(section)
    if fam == nil then
        return {}
    end
    if prototype_of(section) == fam.core then
        return { section }
    end
    local tile = section.tile
    if tile == nil then
        return {}
    end
    local cores: { Handle } = {}
    for _, facing in gas_turbine.FACINGS do
        local core = section_at(beside(tile, facing, 1), fam.core)
        if core ~= nil then
            cores[#cores + 1] = core
        end
    end
    return cores
end

-- An opened panel breaks the line (tg `deactivate_parts`, turbine.dm:229-234,
-- :302-307, :355-360, :575-586): every linked rotor beside a section asks again.
local function recheck_around(section: Handle): ()
    if gas_turbine.is_core(section) then
        sim.field.clear({ entity = section, key = gas_turbine.LINKED })
        return
    end
    for _, core in cores_around(section) do
        connected(core)
    end
end

-- `entity.initialize.done` on every section, mapped or built: the line links
-- silently, as tg's `post_machine_initialize` -> `activate_parts` does
-- (turbine.dm:39-42). tg runs it from the rotor; here whichever section
-- stands up last completes the line, so each asks the rotors beside it.
function gas_turbine.on_section_initialized(ev: EntityInitializeDonePayload): ()
    local section = ev.entity
    if not section.alive then
        return
    end
    for _, core in cores_around(section) do
        link(core, nil)
    end
end

-- `structure.changed` on every section. Shutting the rotor's own panel
-- links the line or says why not (`screwdriver_act` -> `activate_parts`,
-- turbine.dm:178-181).
function gas_turbine.on_section_changed(ev: StructureChangedPayload): ()
    local section = ev.structure
    if ev.previous == ev.state or not section.alive then
        return
    end
    if ev.state == OPEN then
        recheck_around(section)
    elseif ev.state == CLOSED and ev.previous == OPEN and gas_turbine.is_core(section) then
        link(section, ev.actor)
    end
end

-- A bare hand on the rotor, panel shut: check the line and say the
-- answer (tg's `multitool_act` -> `activate_parts`, turbine.dm:456-466,
-- without its buffer). A held tool keeps its own step here, so anything
-- in hand declines.
function gas_turbine.check_line(ev: InteractionUsePayload): boolean | { replaced: boolean }
    local core, actor = ev.subject, ev.actor
    if ev.implement ~= nil or core.state ~= CLOSED then
        return { replaced = false }
    end
    if link(core, actor) then
        send(actor, "linked")
    end
    return true
end

-- `examine.lines` on the core rotor: the unlinked hint, read from the
-- remembered flag as tg's `examine` reads `all_parts_connected`. A read,
-- never an effect.
function gas_turbine.examine_lines(ev: ExamineLinesPayload): { lines: { ExamineLineRow } }
    local lines = table.clone(ev.lines)
    local subject = ev.subject
    if subject == nil then
        return { lines = lines }
    end
    if sim.field.get(subject, gas_turbine.LINKED) ~= true then
        lines[#lines + 1] = { key = "turbine_unlinked", message = sim.msg(UNLINKED, {}) }
    end
    return { lines = lines }
end

return gas_turbine
