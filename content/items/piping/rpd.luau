local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local catwalk_floor = require("@lib/catwalk_floor")
local dial_panel = require("@lib/dial_panel")
local item_actions = require("@lib/item_actions")
local paints = require("@lib/colors/paints")
local rpd_shelf = require("@lib/rpd_shelf")
local deck_adapter = require("@lib/atmos/deck_adapter")

-- The rapid pipe dispenser: the whole atmospherics kit in one hand.
--
-- tg's `/obj/item/pipe_dispenser` (code/game/objects/items/rcd/RPD.dm).
-- It is the pipe dispenser's answer to walking back and forth: instead
-- of a fitting you carry and then wrench, the RPD conjures the fitting
-- and fastens it in the same motion (`do_pipe_build`, RPD.dm:552-572,
-- where the device hands ITSELF to the fitting's `wrench_act`). Free,
-- unlimited, 0.4 s a piece.
--
-- THE FOUR QUESTIONS a technician has to answer before any of that is
-- useful — which fitting, which piping layer, which facing, which paint —
-- are more than a cycling key can carry, so this device wears a window
-- (`lib/dial_panel.luau`) the way tg's does. Press the in-hand key
-- to open it; every dial below renders its options (with Facing as a 3x3
-- compass rose whose Auto aligns ordinary fixtures to nearby runs and
-- points a Deck Spine or Hatch toward the technician), and the caption on
-- each row is also a button that steps to the next position.
--
-- WHAT IS NOT HERE, and deliberately:
--
-- * tg's D-pad of connection restrictions for smart pipe (`p_init_dir`,
--   RPD.dm:232-253). We have no smart pipe, so there is nothing to
--   restrict.
-- * Flipped trinaries remain explicit recipes rather than a separate
--   handedness toggle on the compass.
-- * tg's multi-layer build, which lays ordinary runs on several layers
--   at once. Ordinary runs still use one layer; a Deck Spine or Hatch is
--   one shared vertical fitting and ignores the layer and paint dials.
-- * A color on a DEVICE. Only ordinary runs under the deck carry one today
--   (pipes/paint.rs). The LAYER dial reaches every layer-selectable item
--   this shelf dispenses: tg programs the fitting it is about to wrench
--   down (RPD.dm:569) and every `/obj/item/pipe` carries a
--   `piping_layer`, so the optional fitting mode on `sim.structure.fit` carries
--   the dial's position onto the part. Fixed-layer recipes ignore it.

-- tg's destroy mode accepts `/obj/item/pipe` and pipe meters, not an
-- arbitrary wrench or sandwich which happened to be on the same turf.
-- The RPD's own shelf is the authoritative roster of implemented pipe
-- construction items, so it cannot drift from the build recipes.
type Recipe = rpd_shelf.Recipe

local RECIPES = rpd_shelf.recipes
local BREAKDOWN = {}
for _, recipe in RECIPES do
    BREAKDOWN[recipe.item] = true
end

-- The painter and the map editor read the same content-owned roster.
local COLORS = paints.pipe.colors

-- The five pipe channels as bitmasks, the same list an ordinary length of
-- pipe carries (items/pipe.luau; PIPING_LAYER_MIN..MAX,
-- __DEFINES/atmospherics/atmos_piping.dm:78-80). Shared vertical fittings
-- always enter through l1; their conduit kind carries all eight lanes.
local CHANNELS = { "l1", "l2", "l3", "l4", "l5" }

-- Facing compass: index 0 (`Auto`) passes `nil`; ordinary fixtures align
-- to adjacent runs, while shared vertical fittings face the technician.
-- Indices 1..4 force a cardinal direction for either path.
local FACING_OPTIONS: { string } = { "Auto", "North", "East", "South", "West" }
table.freeze(FACING_OPTIONS)
local FACING_SLOTS: { dial_panel.CompassSlot } = { "center", "n", "e", "s", "w" }
table.freeze(FACING_SLOTS)
local FACING_SHORT: { string } = { "Auto", "N", "E", "S", "W" }
table.freeze(FACING_SHORT)
local FACING_WORDS: { string } = { "north", "east", "south", "west" }
table.freeze(FACING_WORDS)
local FACING_SPEC: dial_panel.DialDisplaySpec = {
    layout = "compass",
    slots = FACING_SLOTS,
    short_labels = FACING_SHORT,
}
table.freeze(FACING_SPEC)
local PANEL_DISPLAY: dial_panel.PanelDisplay = { facing = FACING_SPEC }
table.freeze(PANEL_DISPLAY)

local BUILD, DESTROY, COPY = 0, 1, 2

local function recipe_of(self: Handle): Recipe
    return RECIPES[assert(sim.dial.read(self, "recipe")).index + 1]
end

local function channel_of(self: Handle): string
    return CHANNELS[assert(sim.dial.read(self, "layer")).index + 1]
end

local function facing_of(self: Handle): string?
    local index = assert(sim.dial.read(self, "facing")).index
    if index == 0 then
        return nil
    end
    return FACING_WORDS[index]
end

local function paint_of(self: Handle)
    return COLORS[assert(sim.dial.read(self, "paint")).index + 1]
end

-- Pipe is subfloor infrastructure: you lay it where the deck is open
-- and put the floor back over it. The engine refuses a covered deck
-- silently, so this says why first — a refusal with no explanation
-- reads as a dropped click. A Deck Spine or Hatch goes through the shared
-- fitting helper because its one placement carries all eight lanes.
local function lay_run(
    self: Handle,
    recipe: Recipe,
    user: Handle,
    at: TileAddress
)
    local kind = recipe.conduit_kind
    if kind == nil then
        return
    end
    local shared_vertical = kind == "spine" or kind == "hatch"
    local channel = if shared_vertical then "l1" else channel_of(self)
    local installable = if shared_vertical
        then deck_adapter.installable(at, kind)
        else sim.conduit_installable(at, "pipe", channel, kind)
    if not installable then
        sim.message.send({
            recipient = user,
            message = sim.msg("lunatic/tfs:lib.pipe.install_refused", {}),
        })
        return
    end
    -- tg's `atmos_build_speed` (RPD.dm:53). Half of what the same
    -- length costs by hand, which is the whole reason to carry one.
    sim.spawn_task(user, function()
        if sim.do_after(user, 0.4, {}) == "interrupted" then
            return
        end
        channel = if shared_vertical then "l1" else channel_of(self)
        installable = if shared_vertical
            then deck_adapter.installable(at, kind)
            else sim.conduit_installable(at, "pipe", channel, kind)
        if not installable then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:lib.pipe.install_refused", {}),
            })
            return
        end
        if shared_vertical then
            deck_adapter.place(at, kind, deck_adapter.facing(user, at, facing_of(self)), nil)
        else
            local paint = if recipe.paints ~= false then paint_of(self).id else nil
            sim.conduit.place({
                at = at,
                conduit = "pipe",
                channel = channel,
                kind = kind,
                facing = 15,
                paint = paint,
            })
        end
        sim.sound.play({ sound = "ratchet", at = at })
    end)
end

-- A loose fitting the dispenser is breaking down: who aimed it, what it
-- was called, and the clicked tile. The fitting is gone once it lands.
type Breakdown = { user: Handle, thing: string, at: TileAddress }

local content = {
    interaction_labels = {
        self = { label = "lunatic/tfs:ui.affordance.view_interface" },
    },
    id = "rpd",
    category = "atmos/tools",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.rpd.name",
    name = "rapid pipe dispenser",
    -- tg's own art off the tool sheet (`icon_state = "rpd"`, RPD.dm:26).
    sprite = "rpd",
    inhand_sprite = { "held_pipe_l", "held_pipe_r" },
    -- tg RPD.dm:39-40.
    pickup_sound = "rpd_pickup",
    drop_sound = "rpd_drop",
    -- Loose-pipe breakdown is aimed at the fitting lying on the deck,
    -- and a click that names one would otherwise pocket it
    -- (interact/click.rs step 8). tg's `interact_with_atom` reaches the
    -- same atom.
    acts_on_items = true,
    dials = {
        {
            key = "mode",
            label = "Mode",
            -- tg carries BUILD, WRENCH, DESTROY and REPROGRAM as
            -- independent flags (RPD.dm:7-10) and defaults to all of
            -- them at once, so its build mode always wrenches. Ours are
            -- exclusive positions because "dispense but do not connect"
            -- is not a thing anyone wants; Copy is tg's right-click
            -- eyedropper (RPD.dm:481-491) given a position of its own,
            -- since we have no secondary-click channel.
            options = { "Build", "Destroy", "Copy" },
        },
        {
            key = "recipe",
            label = "Fitting",
            options = (function()
                local names = {}
                for i, r in RECIPES do
                    names[i] = r.label
                end
                return names
            end)(),
            icons = (function()
                local icons = {}
                for i, r in RECIPES do
                    icons[i] = r.icon
                end
                return icons
            end)(),
            groups = (function()
                local groups = {}
                for i, r in RECIPES do
                    groups[i] = r.group
                end
                return groups
            end)(),
        },
        {
            key = "layer",
            label = "Piping layer",
            options = { "1", "2", "3", "4", "5" },
            -- PIPING_LAYER_DEFAULT, the distribution run
            -- (atmos_piping.dm:80, and tg's own `PIPE_LAYER(3)`,
            -- RPD.dm:61).
            start = 2,
        },
        {
            key = "facing",
            label = "Facing",
            options = FACING_OPTIONS,
            -- Default to Auto (center compass button): align to neighboring
            -- runs while preferring the technician's facing on ties/open deck.
            start = 0,
        },
        {
            key = "paint",
            label = "Paint",
            options = (function()
                local names = {}
                for i, c in COLORS do
                    names[i] = c.id
                end
                return names
            end)(),
            colors = (function()
                local colors = {}
                for i, c in COLORS do
                    colors[i] = c.hex
                end
                return colors
            end)(),
            -- tg ships `paint_color = "green"` (RPD.dm:51).
            start = 1,
        },
    },
    -- tg's `attack_self` is `ui_interact(user)` (RPD.dm:124-125): the
    -- in-hand key or tg-style pickup double-click opens its window.
}

content.properties = dial_panel.properties(content.dials)

-- Raw conduits need exposed pipe access on any tile; underfloor piping
-- fixtures additionally require station base or catwalk support; over-tile
-- atmospherics fixtures install on any station deck or catwalk, tiled and
-- reinforced floors included.
local conduit_matches: { action_rules.Selector } = {}
local seen_conduit: { [string]: boolean } = {}
local underfloor_matches: { action_rules.Selector } = {}
local seen_underfloor: { [string]: boolean } = {}
for _, recipe in RECIPES do
    if recipe.conduit_kind ~= nil and not seen_conduit[recipe.label] then
        seen_conduit[recipe.label] = true
        conduit_matches[#conduit_matches + 1] =
            action_rules.fact("held.dial", "recipe=" .. recipe.label)
    elseif recipe.underfloor and not seen_underfloor[recipe.label] then
        seen_underfloor[recipe.label] = true
        underfloor_matches[#underfloor_matches + 1] =
            action_rules.fact("held.dial", "recipe=" .. recipe.label)
    end
end
local conduit_recipe: action_rules.Selector = { any = conduit_matches }
local underfloor_fixture_recipe: action_rules.Selector = { any = underfloor_matches }

local build_conduit = action_rules.primary(
    "build_pipe",
    action_rules.exposed_deck("pipe"),
    action_rules.fact("held.dial", "mode=Build")
)
build_conduit.visible = conduit_recipe

local build_underfloor_fixture = action_rules.primary(
    "build_pipe",
    {
        all = {
            { any = { action_rules.kind("turf"), action_rules.kind("component") } },
            action_rules.fact("target.conduit_installable", "pipe"),
            {
                any = {
                    action_rules.fact("target.has_component", "station_base"),
                    action_rules.fact("target.has_component", "catwalk"),
                },
            },
        },
    },
    action_rules.fact("held.dial", "mode=Build")
)
build_underfloor_fixture.visible = underfloor_fixture_recipe

local build_over_tile = action_rules.primary(
    "build_pipe",
    action_rules.deck("station_base", "floor_tiles", "reinforcement", "catwalk"),
    action_rules.fact("held.dial", "mode=Build")
)

local build_over_catwalk = action_rules.primary(
    "build_on_catwalk_floor",
    { any = { catwalk_floor.closed_selector(), catwalk_floor.open_selector() } },
    action_rules.fact("held.dial", "mode=Build")
)
build_over_catwalk.label = "lunatic/tfs:ui.affordance.build_pipe"

-- Clicking an exposed pipe sprite while building (e.g. placing a device or
-- crossing pipe on another layer over an existing run) still enters Build.
-- Uses its own action id so `build_over_tile`'s unconditional `visible` does
-- not shadow it in `ActionDefinition::stands_for_id`.
local build_on_pipe = action_rules.primary(
    "build_on_pipe",
    action_rules.conduit("pipe"),
    action_rules.fact("held.dial", "mode=Build")
)
build_on_pipe.label = "lunatic/tfs:ui.affordance.build_pipe"

-- Clicking an existing channel-local inline pipe device while building (e.g.
-- stacking another inline device on a different layer on the same tile) enters
-- Build instead of opening the standing device's control panel.
local build_on_inline_device = action_rules.primary(
    "build_on_inline_device",
    action_rules.fact("target.tag", "inline_pipe"),
    action_rules.fact("held.dial", "mode=Build")
)
build_on_inline_device.label = "lunatic/tfs:ui.affordance.build_pipe"

-- tg's breakdown is typed: loose atmos construction, which every recipe's
-- item declares with this hint tag.
content.actions = {
    action_rules.primary("disassemble", action_rules.fact("target.tag", "pipe_part"), {
        any = {
            action_rules.fact("held.dial", "mode=Build"),
            action_rules.fact("held.dial", "mode=Destroy"),
        },
    }),
    action_rules.primary(
        "copy_pipe",
        action_rules.conduit("pipe"),
        action_rules.fact("held.dial", "mode=Copy")
    ),
    build_conduit,
    build_underfloor_fixture,
    build_over_tile,
    build_over_catwalk,
    build_on_pipe,
    build_on_inline_device,
    action_rules.self_use("view_interface"),
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    -- A breakdown smashes and says so once the fitting is spent.
    -- `issued_by_me = true` routes our own consumes back to this
    -- dispenser's behavior, correlated by the token id.
    local next_breakdown_id = 0
    local breakdowns: { [number]: Breakdown } = {}
    script_definition:handle(
        "item.consume.done",
        { kind = "react", issued_by_me = true },
        function(ev: ItemConsumeDonePayload)
            local id = ev.token
            if type(id) ~= "number" then
                return
            end
            local broken = breakdowns[id]
            breakdowns[id] = nil
            if broken == nil or ev.result ~= "done" then
                return
            end
            sim.sound.play({ sound = "smash", at = broken.at })
            sim.message.send({
                recipient = broken.user,
                message = sim.msg("lunatic/tfs:items.rpd.broke_down", {
                    thing = broken.thing,
                }),
            })
        end
    )
    local panel = dial_panel.setup(content.dials, PANEL_DISPLAY)
    script_definition:handle(
        "interaction.use",
        { kind = "replace", route = "self" },
        panel.open
    )
    item_actions.attach(script_definition, {
        id = content.id,
        sprite = content.sprite,
        label = "lunatic/tfs:ui.actions.rpd",
    }, panel.open, panel.act)
    script_definition:handle("interaction.use", { kind = "replace", route = "use" }, function(ev)
        local self, user, at, x, y, choice = ev.subject, ev.actor, ev.at, ev.at.x, ev.at.y, ev.choice
        local target = ev.claim
        local _x, _y, _choice = x, y, choice
        local mode = assert(sim.dial.read(self, "mode")).index
        local loose_item = nil
        if target and target.kind == "item" then
            loose_item = target.entity.prototype
        end
        local can_break_down = loose_item and BREAKDOWN[loose_item]

        -- tg ships with BUILD_MODE and DESTROY_MODE enabled together,
        -- and tests the exact loose pipe branch before do_pipe_build.
        -- Our dial exposes the modes separately, but Build keeps that
        -- ordering: clicking a pipe construction item breaks down that
        -- named item instead of constructing another one over it.
        if mode == DESTROY or (mode == BUILD and can_break_down) then
            -- Loose things only, and only the one the click named. tg
            -- deletes the `/obj/item/pipe` or `/obj/item/pipe_meter` it
            -- was aimed at and nothing else (RPD.dm:324-340) — an
            -- anchored machine is unwrenched, never dissolved, and the
            -- engine agrees by construction: a structure is not an item
            -- and `Handle:consume` has nothing to spend of one.
            if not can_break_down then
                sim.message.send({
                    recipient = user,
                    message = sim.msg("lunatic/tfs:items.rpd.there_is_nothing_loose_there", {}),
                })
                return true
            end
            next_breakdown_id += 1
            local token = next_breakdown_id
            target.entity:consume(token)
            breakdowns[token] = { user = user, thing = target.entity.name, at = ev.at }
            return true
        end

        if mode == COPY then
            if target == nil or target.kind ~= "conduit" then
                return { replaced = false }
            end
            local conduit = sim.conduit.read(x, y, target.instance)
            if conduit == nil or conduit.conduit ~= "pipe" then
                return { replaced = false }
            end
            for index, channel in CHANNELS do
                if channel == conduit.channel then
                    sim.dial.set({ entity = self, key = "layer", index = index - 1 })
                    for c, color in COLORS do
                        if color.id == conduit.paint then
                            sim.dial.set({ entity = self, key = "paint", index = c - 1 })
                            sim.message.send({
                                recipient = user,
                                message = sim.msg("lunatic/tfs:items.rpd.copied", {
                                    layer = index,
                                    color = color.id,
                                }),
                            })
                            return true
                        end
                    end
                    sim.message.send({
                        recipient = user,
                        message = sim.msg("lunatic/tfs:items.rpd.copied_unnamed", { layer = index }),
                    })
                    return true
                end
            end
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:lib.pipe.none_here", {}),
            })
            return true
        end

        -- A named ordinary item is not the turf beneath it. It neither
        -- becomes a fitting nor disappears under the machine Build
        -- would otherwise create.
        if target and target.kind == "item" then
            sim.message.send({
                recipient = user,
                message = sim.msg("lunatic/tfs:items.rpd.that_loose_item_is_not", {}),
            })
            return true
        end

        local recipe = recipe_of(self)
        local structure = recipe.structure
        if not structure then
            lay_run(self, recipe, user, ev.at)
            return true
        end
        -- Dispense and connect, tg's two defaults in one motion. Every
        -- refusal a pair of hands would meet is the engine's to give
        -- (reach, the tile rules, one fitting per turf, "there is no
        -- pipe under the floor here"), so there is nothing to re-check
        -- here — and nothing content could weaken if it tried.
        sim.spawn_task(user, function()
            if sim.do_after(user, 0.4, {}) == "interrupted" then
                return
            end
            -- The layer dial travels with the part. tg programs the
            -- fitting it is about to wrench down (`set_piping_layer`
            -- from the RPD's own `p_layer`, RPD.dm:569) and every
            -- `/obj/item/pipe` carries one, so this is not a special
            -- case for the gauge: it is what the dial has always been
            -- for.
            --
            -- Multi-layer structures (layer adapter, bidirectional vent) span
            -- fixed channels and wear no layer dial on their fitting.
            local fitting_mode: number? = nil
            if not recipe.fixed_layer then
                fitting_mode = assert(sim.dial.read(self, "layer")).index
            end
            sim.structure.fit({
                at = at,
                structure = structure,
                mode = fitting_mode,
                facing = facing_of(self),
            })
            sim.sound.play({ sound = "ratchet", at = at })
        end)
        return true
    end)
end

return content
