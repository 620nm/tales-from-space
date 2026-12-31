-- THE GESTURES A VESSEL HAS, written once.
--
-- A thing you can carry liquid in answers a click in one of four ways,
-- and which one is decided entirely by what the click named:
--
--   1. another vessel within reach -- POUR into it;
--   2. a fixture standing full of gas -- CHARGE off the line, if this
--      vessel is sealed, and a refusal in the dispenser's own words if
--      it is not (docs/BENCH.md 4);
--   3. your own tile -- a SWIG;
--   4. the deck or ground beside you -- TIP IT OUT, or SCOOP from it
--      where water stands deep.
--
-- All four are THE SAME CALL with a different far end
-- (docs/LUAU-API.md 8.2): `sim.matter.transfer({ from, to, amount,
-- phases })`, where the far end is another vessel, a body's blood, or
-- the room over a tile. The trim against what is there and what fits,
-- the reach check, the proportional draw, the energy that travels with
-- the matter and the ledger row are all the engine's; what a vessel
-- decides is which owner is named, how much, and what it says.
--
-- So the only thing that differs from vessel to vessel is a handful of
-- numbers and nouns, which is what `vessel.attach` takes. Six files
-- used to spell this handler out and they had already drifted apart
-- (two of them had lost the sealed-vessel refusal); one implementation
-- cannot drift from itself.
--
-- This module returns a table and declares nothing
-- (docs/SCRIPTING.md 1.6). The `sim.define` that binds a behavior to a
-- prototype happens in the roster file that calls `attach`, so "which
-- file declared this" still answers with a name off the shelf.
local action_rules = require("@lib/action_rules")
local blood_identity = require("@lib/blood_identity")
local catwalk_floor = require("@lib/catwalk_floor")
local radiation_decon = require("@lib/radiation/decon")
local tile_geometry = require("@lib/tile_geometry")

export type Spec = {
    id: string,
    noun: string,
    phases: { string }?,
    open_to_pour: boolean?,
    pour: { units: number | "all", message: string? }?,
    sip: { units: number, message: string? }?,
    spill: boolean | { message: string? }?,
    soak: SoakSpec?,
}
-- What a vessel that takes the deck up says and how it strokes. `seconds`
-- absent is an instant stroke. `pinned_solids` names substances whose solid
-- is fast to the deck: while one lies on the tile, solids stay put.
-- `ground` and `ground_dry` replace `message` and `dry` on natural ground.
export type SoakSpec = {
    message: string?,
    floating: string?,
    deposit: string?,
    dry: string?,
    ground: string?,
    ground_dry: string?,
    full: string?,
    seconds: number?,
    pinned_solids: { [string]: boolean }?,
}
type Line = { key: string, args: { [string]: string | number | boolean | Quantity } }
export type GestureResult = boolean | { replaced: boolean }

local vessel = {}

-- 1 u = 0.025 mol, the documented unit bridge (docs/CHEMISTRY.md 4).
-- Every dose below is written in tg's units and converted here, because
-- every number they came from is a tg number.
local U = 0.025

-- Below this a vessel is empty for the purposes of a gesture: a
-- millimole is under what any glassware shows and under what a mouthful
-- would notice.
local DREGS_MOL = 0.001

-- And above this it is full: a milliliter of room left is under what any
-- gesture could put in it and under what the fill layer would draw.
local HEADSPACE_L = 0.001

-- The gas constant, for the one sum a vessel does for itself: how many
-- moles it takes to stand a headspace up at the pressure the line is
-- holding (PV = nRT).
local R_J_PER_MOL_K = 8.314462618

-- ONE STROKE of the valve. Nothing on the station is anywhere near big
-- enough to want this much -- fifty milliliters at twenty atmospheres is
-- four hundredths of a mole -- so it is a bound on the GESTURE rather
-- than a dial anybody turns: whatever vessel gets authored next, one
-- click cannot walk off with a canister.
local STROKE_MOL = 2.0

-- When the two gauges are close enough to call level. One kilopascal is
-- a hundredth of an atmosphere and under the resolution of anything a
-- crewman reads.
local LEVEL_KPA = 1.0

-- The sentences every vessel shares, each taking the vessel's own noun
-- as its argument (`locale/en.json`). A file that says something else
-- names a key of its own, which is a finished sentence and takes
-- nothing (docs/LOCALIZATION.md 5).
local UNSEALED = "lunatic/tfs:lib.vessel.unsealed"
local LEVELED = "lunatic/tfs:lib.vessel.leveled"
local CHARGED = "lunatic/tfs:lib.vessel.charged"
local DREGS = "lunatic/tfs:lib.vessel.dregs"
local POUR = "lunatic/tfs:lib.vessel.pour"
local SIP = "lunatic/tfs:lib.vessel.sip"
local SPILL = "lunatic/tfs:lib.vessel.spill"
local SOAK = "lunatic/tfs:lib.vessel.soak"
local SOAK_DRY = "lunatic/tfs:lib.vessel.soak_dry"
local SOAK_FULL = "lunatic/tfs:lib.vessel.soak_full"
local SOAK_GROUND = "lunatic/tfs:lib.vessel.soak_ground"
local SOAK_DRY_GROUND = "lunatic/tfs:lib.vessel.soak_dry_ground"
local SPILL_GROUND = "lunatic/tfs:lib.vessel.spill_ground"
local SPILL_NO_FOOTING = "lunatic/tfs:lib.vessel.spill_no_footing"
local SCOOP = "lunatic/tfs:lib.vessel.scoop"
local SCOOP_SEALED = "lunatic/tfs:lib.vessel.open_before_scooping"
local DRAWN = "lunatic/tfs:lib.vessel.drawn"
local RESERVOIR_EMPTY = "lunatic/tfs:lib.vessel.reservoir_empty"
local RESERVOIR_BROKEN = "lunatic/tfs:lib.vessel.reservoir_broken"
local OPEN_BEFORE_DRAWING = "lunatic/tfs:lib.vessel.open_before_drawing"

-- Liquid reservoirs standing as machines answer a held vessel's primary click
-- by drawing liquid out rather than charging gas off a pressurized valve.
local LIQUID_RESERVOIRS: { [string]: boolean } = {
    dewar = true,
}
-- Sealed headgear holds trapped air internally and refuses pours.
local NON_POURABLE_PROTOS: { [string]: boolean } = {
    hea_helmet = true,
}

local function holds_liquid(spec: Spec): boolean
    return spec.phases == nil or table.find(spec.phases, "liquid") ~= nil
end

-- A SCOOP from standing water: tg's `rand(5, 10)` units into an open
-- container (code/datums/elements/reagent_scoopable_atom.dm:28-34), off any
-- tile standing at least SCOOP_DEPTH_L deep. tg marks scoopable turfs by
-- type (code/game/turfs/open/water.dm:43,52-53); here depth decides, so a
-- trench a sea filled scoops and a puddle on the deck tips out. Ten
-- centimeters over the tile: deep enough to dip a vessel under.
local SCOOP_UNITS_MIN = 5
local SCOOP_UNITS_MAX = 10
local SCOOP_DEPTH_L = 0.1 * tile_geometry.width_m * tile_geometry.depth_m * 1000

-- One line to say, as the key and the arguments its template asks for.
local function line(named: string?, shared: string, noun: string): Line
    if named ~= nil then
        return { key = named, args = {} }
    end
    return { key = shared, args = { noun = noun } }
end

local function said(spoken: Line): Message
    return sim.msg(spoken.key, spoken.args)
end

-- Plating or roofing, the deck a vessel works on.
local function plated(at: TileAddress): boolean
    return sim.has_component(at, "station_base") or sim.has_component(at, "roof_membrane")
end

-- Natural ground: a tile with a ground material and no plating over it,
-- which the sentences call the ground rather than the deck.
local function on_ground(at: TileAddress): boolean
    return not plated(at) and sim.turf.material_at(at) ~= nil
end

-- THE TWO READINGS every gesture asks for, off the one reading any body
-- of matter answers (docs/LUAU-API.md 7). Published as well as used
-- here, because a vessel with a gesture of its own -- the syringe --
-- asks the same two questions in the same words.
--
-- How much is in it, in moles: the reading's own total, which is the
-- same sum over the same mixture (sim/owner.rs, `reading`). `nil` for a
-- thing with no inside at all.
local function moles_of(obj: MatterOwner | Handle): number?
    local read = sim.matter_read(obj)
    return read and read.moles
end
vessel.moles = moles_of

-- How much room is left, in liters: the shell minus what the condensed
-- phases actually take up, so "full" is a VOLUME fact and never a count
-- of moles -- capacity is geometry.
local function headspace_l_of(obj: MatterOwner | Handle): number?
    local read = sim.matter_read(obj)
    return read and read.headspace_l
end
vessel.headspace_l = headspace_l_of

local total = moles_of

-- THE FOUR TRANSFERS, each behind one call over `sim.matter.transfer`.
-- Each returns the command's refusal word, nil when accepted.
local function do_pour(self: Handle, target: Handle, amount: number | "all"): MatterRefusal?
    -- A pour's overflow is the deck under the far vessel.
    return sim.matter.transfer({
        from = self,
        to = target,
        amount = amount,
        overflow = "spill",
        reason = "pour",
    })
end

local function do_sip(self: Handle, drinker: Handle, amount: number): MatterRefusal?
    if sim.custody.holder(self) ~= drinker then
        return "out_of_reach"
    end
    return sim.matter.transfer({
        from = self,
        to = drinker,
        amount = amount,
        channel = "circulation",
        reason = "drink",
        token = blood_identity.transfer_token(self, drinker, nil),
    })
end

local function do_spill(self: Handle, at: TileAddress): MatterRefusal?
    return sim.matter.transfer({
        from = self,
        to = at.matter,
        amount = "all",
        reason = "spill",
    })
end

local function do_charge(self: Handle, source: Handle, amount: number): MatterRefusal?
    return sim.matter.transfer({
        from = source,
        to = self,
        amount = amount,
        phases = { "gas" },
        reason = "fill",
    })
end

local function can_spill_at(at: TileAddress): boolean
    if sim.has_component(at, "wall") or sim.has_component(at, "reinforced_wall") then
        return false
    end
    if plated(at) then
        return true
    end
    local state = sim.tile_state(at)
    return state ~= nil and state.walkable
end

-- CHARGING OFF THE LINE, which is a pour with the ends swapped and a
-- different phase named: gas out of the fixture and into the neck. A
-- canister is a body of matter like any other (docs/CHEMISTRY.md 1), so
-- there is no second code path here and no new kind of ledger row.
--
-- Nothing here names a canister. What tells a pour from a charge is the
-- click's own `kind`, which is the engine's word for what got pointed
-- at: an `item` is a vessel somebody is carrying and a `machine` is a
-- fixture bolted to the deck. Any stationary tank answers the same
-- click the same way, because the question this asks is "does that
-- thing hold gas at a pressure", never "is that the one I had in mind".
--
-- THE DEPARTURE FROM TG, stated: tg's canister has no gesture like
-- this. It takes a PORTABLE TANK into a holding slot and meters into it
-- through the release valve (`/obj/machinery/portable_atmospherics` and
-- its window, portable/canister.dm), and tg's chemistry never touches a
-- canister at all because tg's oxygen is a dispenser button. One id per
-- molecule takes that button away, so a vessel has to reach the gas
-- somewhere; holding it against the valve is the shortest honest way to
-- say so, with no slot, no window and no second machine to build.
--
-- WHICH VESSELS: every one of them, and the answer for most is no. A
-- mouth with no stopper in it lets the charge back out on the next
-- exchange, so an open vessel is refused in the same words the
-- dispenser uses over an open glass (docs/BENCH.md 4). The refusal
-- belongs here rather than in each file precisely because half the
-- files that needed it had not got it.
local function charge(
    spec: Spec,
    self: Handle,
    user: Handle,
    source: Handle,
    at: TileAddress,
    source_read: MatterRead?
): GestureResult
    local line = source_read or sim.matter_read(source)
    local mine = sim.matter_read(self)
    if line == nil or mine == nil then
        return { replaced = false }
    end
    if not mine.sealed then
        sim.message.send({
            recipient = user,
            message = sim.msg(UNSEALED, {}),
        })
        return true
    end
    -- A valve does not chase the last pascal. Level is level, and saying
    -- so is better than hissing a micromole across every time somebody
    -- clicks -- the two gauges never agree exactly, because the parcel
    -- arrives at the line's temperature and the vessel settles to its
    -- own.
    local head_kpa = line.pressure_kpa - mine.pressure_kpa
    if head_kpa <= LEVEL_KPA then
        sim.message.send({
            recipient = user,
            message = sim.msg(LEVELED, { noun = spec.noun }),
        })
        return true
    end
    local want = head_kpa * 1000.0 * (mine.headspace_l / 1000.0) / (R_J_PER_MOL_K * line.temp_k)
    if do_charge(self, source, math.min(want, STROKE_MOL)) ~= nil then
        return true
    end
    sim.sound.play({ sound = "spray", at = at })
    sim.message.send({
        recipient = user,
        message = sim.msg(CHARGED, { noun = spec.noun }),
    })
    return true
end

-- A specialized pressurized tool can keep this same valve stroke while
-- owning a different primary gesture. The source remains a machine and
-- the vessel remains sealed; only the caller's target behavior changes.
function vessel.charge(
    spec: Spec,
    self: Handle,
    user: Handle,
    source: Handle,
    at: TileAddress
): GestureResult
    return charge(spec, self, user, source, at, nil)
end

local function draw_reservoir(
    spec: Spec,
    self: Handle,
    user: Handle,
    source: Handle,
    pour_amount: number | "all",
    at: TileAddress,
    source_read: MatterRead
): GestureResult
    if source.state == "broken" then
        sim.message.send({
            recipient = user,
            message = sim.msg(RESERVOIR_BROKEN, {}),
        })
        return true
    end
    local mine = sim.matter_read(self)
    if mine == nil then
        return { replaced = false }
    end
    if mine.sealed then
        sim.message.send({
            recipient = user,
            message = sim.msg(OPEN_BEFORE_DRAWING, { noun = spec.noun }),
        })
        return true
    end
    local source_liquid = 0
    for _, entry in source_read.contents do
        source_liquid = source_liquid + (entry.liquid or 0)
    end
    if source_liquid < DREGS_MOL then
        sim.message.send({
            recipient = user,
            message = sim.msg(RESERVOIR_EMPTY, {}),
        })
        return true
    end
    if mine.headspace_l <= HEADSPACE_L then
        sim.message.send({
            recipient = user,
            message = sim.msg(SOAK_FULL, { noun = spec.noun }),
        })
        return true
    end
    if
        sim.matter.transfer({
            from = source,
            to = self,
            amount = pour_amount,
            phases = { "liquid" },
        }) ~= nil
    then
        return true
    end
    sim.sound.play({ sound = "slosh", at = at })
    sim.message.send({
        recipient = user,
        message = sim.msg(DRAWN, { noun = spec.noun }),
    })
    return true
end

-- Nothing left worth pouring. One sentence for all four gestures,
-- because a vessel is empty or it is not.
local function dregs(spec: Spec, user: Handle, moles: number?): boolean
    if (moles or 0) >= DREGS_MOL then
        return false
    end
    sim.message.send({ recipient = user, message = sim.msg(DREGS, { noun = spec.noun }) })
    return true
end

-- What a stroke finds on one tile, in moles, read before anything moves: an
-- effect lands at the end of the transaction, so a gesture cannot measure
-- itself by re-reading its own vessel.
-- `liquid_l` is its depth in liters and `deepest` the name of the liquid
-- standing most, for the sentence a scoop says.
type DeckReading = { liquid: number, liquid_l: number, deepest: string?, solid: number, pinned: boolean }

local function read_deck(at: TileAddress, pinned_solids: { [string]: boolean }?): DeckReading
    local found: DeckReading = { liquid = 0, liquid_l = 0, deepest = nil, solid = 0, pinned = false }
    local deck = sim.matter_read(at.matter)
    if deck == nil then
        return found
    end
    local most_ml = 0
    for substance, entry in deck.contents do
        found.liquid = found.liquid + (entry.liquid or 0)
        local ml = entry.liquid_ml or 0
        found.liquid_l = found.liquid_l + ml / 1000
        if ml > most_ml or (ml == most_ml and ml > 0 and (found.deepest == nil or entry.name < found.deepest)) then
            most_ml = ml
            found.deepest = entry.name
        end
        local solid = entry.solid or 0
        if solid >= DREGS_MOL then
            found.solid = found.solid + solid
            found.pinned = found.pinned or (pinned_solids ~= nil and pinned_solids[substance] == true)
        end
    end
    return found
end

type SoakLines = {
    soak: Line,
    floating: Line,
    deposit: Line,
    dry: Line,
    soak_ground: Line,
    dry_ground: Line,
    full: Line,
}

-- TAKING THE DECK UP, which is the tile's own matter drawn into a vessel:
-- the room over a tile is a body of matter like any other
-- (docs/luau-api/matter.md, `ev.at.matter`), so a mop is the transfer with
-- the ends swapped. Floating beads and a settled puddle are one liquid to
-- the transfer; `sim.matter.liquid_settling` only chooses the sentence. What
-- fits is the engine's, so the refusals here are the states a stroke can
-- find: a vessel with no room in it, and a deck with nothing to lift.
local function soak(
    spec: SoakSpec,
    phases: { string },
    self: Handle,
    user: Handle,
    at: TileAddress,
    lines: SoakLines
)
    -- A stroke sweeps settled dust whether or not it lifts anything:
    -- dust rests on the deck, not in the head.
    sim.residue.clear({ at = at })
    if (headspace_l_of(self) or 0) <= HEADSPACE_L then
        sim.message.send({ recipient = user, message = said(lines.full) })
        return
    end
    local takes_solid = table.find(phases, "solid") ~= nil
    local deck = read_deck(at, spec.pinned_solids)
    local solid_free = takes_solid and not deck.pinned and deck.solid >= DREGS_MOL
    local ground = on_ground(at)
    if deck.liquid < DREGS_MOL and not solid_free then
        sim.message.send({ recipient = user, message = said(if ground then lines.dry_ground else lines.dry) })
        return
    end
    local refused = sim.matter.transfer({
        from = at.matter,
        to = self,
        amount = "all",
        phases = if solid_free then { "solid", "liquid" } else { "liquid" },
    })
    if refused ~= nil then
        return
    end
    local spoken = if ground then lines.soak_ground else lines.soak
    if deck.liquid < DREGS_MOL then
        spoken = lines.deposit
    elseif sim.matter.liquid_settling(at) == "floating" then
        spoken = lines.floating
    end
    sim.message.send({ recipient = user, message = said(spoken) })
end

-- DIPPING INTO STANDING WATER: a dose of the tile's own liquid, whatever it
-- holds, through the same transfer. A sea's ideal puts it back; a lake
-- stays that much lower. tg's open-container test and "is full" refusal
-- (reagent_scoopable_atom.dm:28,34-35).
local function scoop(spec: Spec, self: Handle, user: Handle, at: TileAddress, deck: DeckReading)
    local mine = assert(sim.matter_read(self))
    if mine.sealed then
        sim.message.send({ recipient = user, message = sim.msg(SCOOP_SEALED, { noun = spec.noun }) })
        return
    end
    if mine.headspace_l <= HEADSPACE_L then
        sim.message.send({ recipient = user, message = sim.msg(SOAK_FULL, { noun = spec.noun }) })
        return
    end
    local refused = sim.matter.transfer({
        from = at.matter,
        to = self,
        amount = math.random(SCOOP_UNITS_MIN, SCOOP_UNITS_MAX) * U,
        phases = { "liquid" },
    })
    if refused ~= nil then
        return
    end
    sim.message.send({
        recipient = user,
        message = sim.msg(SCOOP, { noun = spec.noun, liquid = deck.deepest or "" }),
    })
end

-- The mops mid-stroke: a second click on a busy mop is not a second stroke
-- (tg's TRAIT_CURRENTLY_CLEANING, cleaner.dm:96). An entry past its `ends`
-- is stale, so a stroke that faulted cannot hold its mop busy for the round.
local stroking: { { mop: Handle, ends: number } } = {}

function vessel.reset(): ()
    table.clear(stroking)
end

local function stroke_index(mop: Handle): number?
    for index, stroke in stroking do
        if stroke.mop == mop then
            return index
        end
    end
    return nil
end

local function begin_soak(
    spec: SoakSpec,
    phases: { string },
    self: Handle,
    user: Handle,
    at: TileAddress,
    lines: SoakLines
): boolean
    if spec.seconds == nil then
        soak(spec, phases, self, user, at, lines)
        return true
    end
    local ticks = sim.ticks(spec.seconds)
    local busy = stroke_index(self)
    if busy ~= nil then
        if sim.tick() <= stroking[busy].ends then
            return true
        end
        table.remove(stroking, busy)
    end
    stroking[#stroking + 1] = { mop = self, ends = sim.tick() + ticks }
    sim.spawn_task(user, function()
        local outcome = sim.do_after(user, spec.seconds, { stationary = true })
        local index = stroke_index(self)
        if index ~= nil then
            table.remove(stroking, index)
        end
        if outcome == "ok" and self.alive and user.alive and sim.custody.holder(self) == user then
            soak(spec, phases, self, user, at, lines)
        end
    end)
    return true
end

-- Attaches the gestures to one prototype and declares the behavior that
-- carries them. `spec`:
--
--   id      the prototype id, which is also the behavior's own name
--   noun    what the sentences call it ("beaker", "tube", "can")
--   phases  which phases a gesture moves; a dropper draws no solids
--   pour    { units, message? }  -- absent: clicks at things are not
--           this vessel's business, and neither is a charge; `units =
--           "all"` is a vessel that empties itself in one gesture
--   sip     { units, message? }
--   spill   { message? } or true -- absent: no tipping it out, and no
--           scooping from standing water either
--   soak    SoakSpec -- the deck the OTHER way round: take what is on
--           that tile up into this vessel instead of tipping this vessel
--           onto it, in `phases`. Declaring it beside `spill` is
--           a LOAD ERROR by the name of the prototype, because the deck
--           is one branch and a thing cannot both put down and pick up:
--           a file that asked for both would silently get this one.
--
-- Every `message` is a catalog KEY, and every default is the shared
-- sentence that takes this vessel's noun as its argument; a file names
-- one only where it says something else.
function vessel.actions(spec: Spec): { action_rules.Action }
    local actions: { action_rules.Action } = {}
    if spec.pour ~= nil then
        if holds_liquid(spec) then
            actions[#actions + 1] = action_rules.primary("draw", {
                all = {
                    action_rules.kind("machine"),
                    action_rules.fact("target.proto", "dewar"),
                },
            })
        end
        actions[#actions + 1] = action_rules.primary("charge_vessel", {
            all = {
                action_rules.kind("machine"),
                { ["not"] = action_rules.fact("target.proto", "dewar") },
                action_rules.fact("target.has_matter", true),
            },
        })
        actions[#actions + 1] = action_rules.primary("pour", {
            all = {
                { ["not"] = action_rules.kind("machine") },
                { ["not"] = action_rules.kind("player") },
                { ["not"] = action_rules.fact("target.tag", "sealed_helmet") },
                action_rules.fact("target.has_matter", true),
            },
        })
    end
    if spec.sip ~= nil then
        actions[#actions + 1] = action_rules.primary("drink", {
            all = {
                { any = { action_rules.kind("turf"), action_rules.kind("component") } },
                action_rules.fact("target.is_actor_tile", true),
            },
        })
    end
    if spec.soak ~= nil then
        local wipe_clauses: { action_rules.Selector } = {
            { ["not"] = action_rules.kind("turf") },
            { ["not"] = action_rules.kind("component") },
            { ["not"] = action_rules.kind("conduit") },
            { ["not"] = action_rules.kind("player") },
            { ["not"] = action_rules.fact("target.has_matter", true) },
        }
        actions[#actions + 1] = action_rules.primary("wipe", { all = wipe_clauses })
        actions[#actions + 1] = action_rules.attack("wipe_body", nil, "wipe")
    end
    if spec.spill ~= nil or spec.soak ~= nil then
        actions[#actions + 1] = action_rules.primary(
            if spec.soak then "soak" else "spill",
            if spec.soak
                then action_rules.underfoot_tile()
                else {
                    any = {
                        action_rules.sealed_deck(),
                        action_rules.ground(),
                    },
                }
        )
        if spec.spill ~= nil then
            local spill_catwalk = action_rules.primary("spill_catwalk", {
                any = { catwalk_floor.closed_selector(), catwalk_floor.open_selector() },
            })
            spill_catwalk.label = "lunatic/tfs:ui.affordance.spill"
            actions[#actions + 1] = spill_catwalk
        end
    end
    return actions
end

function vessel.attach(spec: Spec): Definition
    if spec.spill ~= nil and spec.soak ~= nil then
        error(
            "vessel.attach: "
                .. tostring(spec.id)
                .. " declares both spill and soak -- a vessel tips the deck out or takes it up, never both"
        )
    end
    local definition = sim.define("behavior", "lunatic/tfs:" .. spec.id, { prototype = spec.id })
    local pour_line = spec.pour and line(spec.pour.message, POUR, spec.noun)
    -- A dose in tg's units, or the lot: a mop wrung into a bucket has no
    -- measured stroke, it has a head that comes out.
    local pour_amount: (number | "all")? = nil
    if spec.pour then
        local units = spec.pour.units
        pour_amount = if units == "all" then "all" else units * U
    end
    local sip_line = spec.sip and line(spec.sip.message, SIP, spec.noun)
    local named = type(spec.spill) == "table" and spec.spill.message or nil
    local spill_line = line(named, SPILL, spec.noun)
    local spill_ground_line = line(named, SPILL_GROUND, spec.noun)
    local soak_lines: SoakLines? = nil
    local soak_phases: { string } = spec.phases or { "liquid" }
    if spec.soak ~= nil then
        local soaked = line(spec.soak.message, SOAK, spec.noun)
        soak_lines = {
            soak = soaked,
            floating = if spec.soak.floating then line(spec.soak.floating, SOAK, spec.noun) else soaked,
            deposit = if spec.soak.deposit then line(spec.soak.deposit, SOAK, spec.noun) else soaked,
            dry = line(spec.soak.dry, SOAK_DRY, spec.noun),
            soak_ground = line(spec.soak.ground, SOAK_GROUND, spec.noun),
            dry_ground = line(spec.soak.ground_dry, SOAK_DRY_GROUND, spec.noun),
            full = line(spec.soak.full, SOAK_FULL, spec.noun),
        }
    end

    definition:handle(
        "interaction.use",
        { kind = "replace", route = "use" },
        function(ev: InteractionUsePayload)
            local self, user, at = ev.subject, ev.actor, ev.at
            local clicked = ev.claim

            -- 1 and 2. Something you pointed at.
            if spec.pour ~= nil and clicked ~= nil and clicked.entity ~= nil then
                if spec.soak ~= nil and clicked.kind == "player" then
                    if radiation_decon.try_mop_wash(user, self, clicked.entity, at) then
                        return true
                    end
                    return { replaced = false }
                end
                local clicked_read = sim.matter_read(clicked.entity)
                if clicked_read == nil then
                    if spec.soak ~= nil and radiation_decon.try_mop_wash(user, self, clicked.entity, at) then
                        return true
                    end
                    return { replaced = false } -- not something that holds anything
                end
                -- A FIXTURE with an inside is a charge and not a pour: you
                -- do not tip a vessel into the station's plumbing. A liquid
                -- reservoir draws liquid out instead.
                if clicked.kind == "machine" then
                    local target_proto = clicked.entity.prototype
                    if target_proto ~= nil and LIQUID_RESERVOIRS[target_proto] == true then
                        if not holds_liquid(spec) then
                            return { replaced = false }
                        end
                        return draw_reservoir(
                            spec,
                            self,
                            user,
                            clicked.entity,
                            assert(pour_amount),
                            at,
                            clicked_read
                        )
                    end
                    return charge(spec, self, user, clicked.entity, at, clicked_read)
                end
                if clicked.entity.prototype ~= nil and NON_POURABLE_PROTOS[clicked.entity.prototype] == true then
                    return { replaced = false }
                end
                local pour_moles: number?
                if spec.open_to_pour then
                    local self_read = assert(sim.matter_read(self))
                    if self_read.sealed then
                        sim.message.send({
                            recipient = user,
                            message = sim.msg("lunatic/tfs:lib.vessel.open_before_pouring", {}),
                        })
                        return true
                    end
                    pour_moles = self_read.moles
                else
                    pour_moles = total(self)
                end
                if dregs(spec, user, pour_moles) then
                    return true
                end
                if do_pour(self, clicked.entity, assert(pour_amount)) == nil then
                    sim.message.send({ recipient = user, message = said(assert(pour_line)) })
                end
                return true
            end

            -- 3. Your own tile: a swig.
            local own = user.tile
            if
                spec.sip ~= nil
                and own ~= nil
                and at.instance == own.instance
                and at.z == own.z
                and at.x == own.x
                and at.y == own.y
            then
                if dregs(spec, user, total(self)) then
                    return true
                end
                if do_sip(self, user, spec.sip.units * U) == nil then
                    sim.sound.play({ sound = "drink", at = at })
                    sim.message.send({ recipient = user, message = said(assert(sip_line)) })
                end
                return true
            end

            -- 4. The deck beside you, in whichever direction this vessel
            -- goes: a mop takes the puddle up, everything else tips out.
            -- Never both -- `attach` refused that at declaration time.
            if spec.spill == nil and spec.soak == nil then
                return { replaced = false }
            end
            local walled = sim.has_component(at, "wall")
                or sim.has_component(at, "reinforced_wall")
            if spec.soak ~= nil then
                if walled then
                    return { replaced = false }
                end
                return begin_soak(spec.soak, soak_phases, self, user, at, assert(soak_lines))
            end
            if walled then
                return { replaced = false }
            end
            -- Standing water under gravity is dipped into, not tipped onto.
            local deck = read_deck(at, nil)
            if deck.liquid_l >= SCOOP_DEPTH_L and sim.matter.liquid_settling(at) == "settled" then
                scoop(spec, self, user, at, deck)
                return true
            end
            -- Plating, or the ground: a tile with a ground material.
            local ground = on_ground(at)
            if not ground and not plated(at) then
                return { replaced = false }
            end
            -- Ground a body cannot stand on (a face that blocks) holds no
            -- spill: the engine refuses it, so the sentence must too.
            if ground then
                local state = sim.tile_state(at)
                if state == nil or not state.walkable then
                    sim.message.send({ recipient = user, message = sim.msg(SPILL_NO_FOOTING, { noun = spec.noun }) })
                    return true
                end
            end
            if dregs(spec, user, total(self)) then
                return true
            end
            if do_spill(self, at) == nil then
                sim.message.send({ recipient = user, message = said(if ground then spill_ground_line else spill_line) })
            end
            return true
        end
    )

    -- A thrown open vessel tips itself out wherever it comes to rest, and
    -- one that falls down a hole tips out where it lands. The transfer
    -- moves all and only condensed phases, conserves energy with them,
    -- and lands on a standable tile. Every landing is an impact for this
    -- purpose; sealing is the content-visible way to prevent it.
    if spec.sip ~= nil then
        definition:handle(
            "matter.transfer.done",
            { kind = "react", issued_by_me = true },
            function(ev: MatterTransferDonePayload): ()
                if ev.result ~= "done" or ev.token == nil then
                    return
                end
                blood_identity.settle_transfusion(ev.to, ev.moved, ev.token)
            end
        )
    end

    if spec.soak ~= nil then
        definition:handle(
            "attack.swing",
            { kind = "replace", route = "attack" },
            function(ev: AttackSwingPayload): boolean | { replaced: boolean }
                local mop = ev.implement
                if mop == nil or not mop.alive then
                    return { replaced = false }
                end
                if not sim.entity.in_reach(ev.actor, ev.target, ev.actor) then
                    return { replaced = false }
                end
                if radiation_decon.try_mop_wash(ev.actor, mop, ev.target, ev.at) then
                    return true
                end
                return { replaced = false }
            end
        )
    end

    if spec.spill ~= nil then
        local function tip_out(entity: Handle, at: TileAddress): ()
            local reading = sim.matter_read(entity)
            if reading ~= nil and not reading.sealed and can_spill_at(at) then
                sim.matter.transfer({
                    from = entity,
                    to = at.matter,
                    amount = "all",
                    reason = "spill",
                })
            end
        end
        definition:handle(
            "throw.land.done",
            { kind = "react", route = "land" },
            function(ev: ThrowLandDonePayload)
                tip_out(ev.entity, ev.at)
            end
        )
        definition:handle(
            "motion.fall.done",
            { kind = "react", route = "land" },
            function(ev: MotionFallDonePayload)
                if ev.fell then
                    tip_out(ev.entity, ev.at)
                end
            end
        )
    end

    return definition
end

return vessel
