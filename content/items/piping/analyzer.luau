-- The analyzer: tg's `/obj/item/analyzer`
-- (code/game/objects/items/devices/scanners/gas_analyzer.dm), pure
-- observation that changes nothing. Point it at a vessel/machine, a
-- pipe run, or a tile's air to open the analyzer modal and record a
-- structured substance inspection receipt in the viewer's history.
local physical_profiles = require("@lib/physical_profiles")
local action_rules = require("@lib/action_rules")
local ui_label = require("@lib/ui_label")

type AnalyzerMatterRow = {
    key: string,
    name: string,
    color: string?,
    moles: number,
    measure: number,
    mass_g: number,
}

type AnalyzerMatterState = {
    phase: "solid" | "liquid" | "gas" | "suspended",
    moles: number,
    measure: number,
    mass_g: number,
    rows: { AnalyzerMatterRow }?,
}

type AnalyzerMatter = {
    volume_l: number,
    headspace_l: number,
    temperature_k: number,
    sealed: boolean?,
    states: { AnalyzerMatterState }?,
}

type TargetLabelArg = {
    name: string,
    value: { plain: string },
}

type KeyedTargetLabel = {
    keyed: {
        reference: { pack: string },
        args: { TargetLabelArg },
    },
}

type TargetName = string | ui_label.PackLabel | KeyedTargetLabel

local CHANNEL = "analyzer"
local PRESENTATION = "atmos/analyzer"
local empty_actions_table: { [string]: number } = {}
local EMPTY_ACTIONS: { [string]: number } = table.freeze(empty_actions_table)

local known_vessel_sprites_table: { [string]: string } = {
    canister = "canister",
    dewar = "dewar",
    stationary_tank = "stationary_tank",
}
local KNOWN_VESSEL_SPRITES: { [string]: string } = table.freeze(known_vessel_sprites_table)

local pipe_layer_title_keys_table: { [string]: string } = {
    ["1"] = "lunatic/tfs:ui.analyzer.target.pipe_l1",
    ["2"] = "lunatic/tfs:ui.analyzer.target.pipe_l2",
    ["3"] = "lunatic/tfs:ui.analyzer.target.pipe_l3",
    ["4"] = "lunatic/tfs:ui.analyzer.target.pipe_l4",
    ["5"] = "lunatic/tfs:ui.analyzer.target.pipe_l5",
}
local PIPE_LAYER_TITLE_KEYS: { [string]: string } = table.freeze(pipe_layer_title_keys_table)

local TARGET_AIR_KEY = "lunatic/tfs:ui.analyzer.target.air"
local TARGET_CANISTER_KEY = "lunatic/tfs:ui.analyzer.target.canister"
local TARGET_PIPE_KEY = "lunatic/tfs:ui.analyzer.target.pipe"
local TARGET_PIPE_LAYER_KEY = "lunatic/tfs:ui.analyzer.target.pipe_layer"
local TARGET_VESSEL_KEY = "lunatic/tfs:ui.analyzer.target.vessel"

-- Copy a `MatterBlock` for JSON transport, omitting empty `states`/`rows`
-- arrays so the JSON encoder never turns an empty Luau table into `{}`.
local function serialize_matter(block: MatterBlock, exact_temp_k: number?): AnalyzerMatter
    local states: { AnalyzerMatterState }? = nil
    if #block.states > 0 then
        local out_states: { AnalyzerMatterState } = {}
        for _, state in block.states do
            local rows: { AnalyzerMatterRow }? = nil
            if #state.rows > 0 then
                local out_rows: { AnalyzerMatterRow } = {}
                for _, row in state.rows do
                    out_rows[#out_rows + 1] = {
                        key = row.key,
                        name = row.name,
                        color = row.color,
                        moles = row.moles,
                        measure = row.measure,
                        mass_g = row.mass_g,
                    }
                end
                rows = out_rows
            end
            out_states[#out_states + 1] = {
                phase = state.phase,
                moles = state.moles,
                measure = state.measure,
                mass_g = state.mass_g,
                rows = rows,
            }
        end
        states = out_states
    end
    local temp_k = if exact_temp_k ~= nil and exact_temp_k > 0
        then math.floor(exact_temp_k * 100 + 0.5) / 100
        else block.temperature_k
    return {
        volume_l = block.volume_l,
        headspace_l = block.headspace_l,
        temperature_k = temp_k,
        sealed = block.sealed,
        states = states,
    }
end

local function pipe_sprite(kind: string): string
    if kind == "radiator_pipe" then
        return "radiator_pipe"
    elseif kind == "spine" then
        return "deck_spine"
    elseif kind == "hatch" then
        return "deck_hatch"
    end
    return "pipe"
end

local function open_reading(
    user: Handle,
    analyzer: Handle,
    at: TileAddress,
    matter_target: MatterOwner | Handle,
    target_name: TargetName,
    receipt_title: string,
    target_kind: "room" | "pipe" | "vessel" | "canister",
    target_sprite: string,
    target_layer: string?,
    sample: MatterRead,
    block: MatterBlock
): ()
    sim.sound.play({ sound = "click", at = at })
    local view: JsonObjectInput = {
        kind = "analyzer",
        target_name = target_name,
        target_kind = target_kind,
        target_sprite = target_sprite,
        target_layer = target_layer,
        pressure_kpa = sample.pressure_kpa,
        empty = #block.states == 0,
        matter = serialize_matter(block, sample.temp_k),
    }
    ui.open({
        viewer = user,
        owner = analyzer,
        channel = CHANNEL,
        presentation_key = PRESENTATION,
        possession = true,
        view = view,
        actions = EMPTY_ACTIONS,
    })
    sim.examine.record({
        viewer = user,
        title = receipt_title,
        sprite = target_sprite,
        matter_of = matter_target,
    })
end

local function handle_use(ev: InteractionUsePayload): boolean
    local user = ev.actor
    local analyzer = ev.subject
    local at = ev.at
    local target = ev.claim
    -- The thing you pointed at, if it holds matter of its own (tg's
    -- `return_analyzable_air()`). A machine without one (vent, pump)
    -- falls through to the run or air below.
    if target ~= nil and target.kind == "machine" and target.entity ~= nil then
        local entity = target.entity
        local sample = sim.matter_read(entity)
        if sample ~= nil then
            local block = sim.matter_block(entity)
            if block ~= nil then
                local entity_proto = entity.base or entity.prototype
                local kind: "canister" | "vessel" = if entity_proto == "canister"
                    then "canister"
                    else "vessel"
                local sprite = if entity_proto ~= nil
                    then KNOWN_VESSEL_SPRITES[entity_proto] or "analyzer"
                    else "analyzer"
                local fallback_key = if kind == "canister"
                    then TARGET_CANISTER_KEY
                    else TARGET_VESSEL_KEY
                local entity_name = entity.name
                local target_name: TargetName = if entity_name ~= nil and entity_name ~= ""
                    then entity_name
                    else ui_label.pack(fallback_key)
                local receipt_title = if entity_name ~= nil and entity_name ~= ""
                    then entity_name
                    else fallback_key
                open_reading(
                    user,
                    analyzer,
                    at,
                    entity,
                    target_name,
                    receipt_title,
                    kind,
                    sprite,
                    nil,
                    sample,
                    block
                )
                return true
            end
        end
    end
    -- The conduit target under an open deck; grouped fittings use pipe/l1.
    if target ~= nil and target.kind == "conduit" and target.instance ~= nil then
        local conduit = sim.conduit.read(at, target.instance)
        if conduit ~= nil and conduit.conduit == "pipe" then
            local pipe_owner = at:conduit(target.instance)
            local sample = sim.matter_read(pipe_owner)
            if sample ~= nil then
                local block = sim.matter_block(pipe_owner)
                if block ~= nil then
                    local layer = string.sub(conduit.channel, 2)
                    local target_name: TargetName = {
                        keyed = {
                            reference = { pack = TARGET_PIPE_LAYER_KEY },
                            args = { { name = "layer", value = { plain = layer } } },
                        },
                    }
                    local receipt_title = PIPE_LAYER_TITLE_KEYS[layer] or TARGET_PIPE_KEY
                    open_reading(
                        user,
                        analyzer,
                        at,
                        pipe_owner,
                        target_name,
                        receipt_title,
                        "pipe",
                        pipe_sprite(conduit.kind),
                        layer,
                        sample,
                        block
                    )
                    return true
                end
            end
        end
    end
    -- Any click that touched no container reads the tile's own air.
    local room_owner = at.matter
    local room = sim.matter_read(room_owner)
    local block = if room ~= nil then sim.matter_block(room_owner) else nil
    if room == nil or block == nil then
        sim.message.send({
            recipient = user,
            message = sim.msg("lunatic/tfs:items.analyzer.the_analyzer_has_nothing_to", {}),
        })
        return true
    end
    open_reading(
        user,
        analyzer,
        at,
        room_owner,
        ui_label.pack(TARGET_AIR_KEY),
        TARGET_AIR_KEY,
        "room",
        "analyzer",
        nil,
        room,
        block
    )
    return true
end

local content = {
    id = "analyzer",
    category = "atmos/tools",
    entity_class = "carried",
    visual_layer = "item",
    motion_response = physical_profiles.loose_item1kg,
    name_label = "lunatic/tfs:entity.analyzer.name",
    name = "analyzer",
    sprite = "analyzer",
    -- tg gas_analyzer.dm:20-21.
    pickup_sound = "analyzer_pickup",
    drop_sound = "analyzer_drop",
}

content.actions = {
    action_rules.primary("analyze", {
        any = {
            action_rules.kind("turf"),
            action_rules.kind("conduit"),
            action_rules.kind("machine"),
            action_rules.deck_components(
                "glass_floor",
                "reinforced_glass_floor",
                "lead_glass_floor",
                "reinforced_lead_glass_floor"
            ),
        },
    }),
}

if sim ~= nil then
    local script_definition =
        sim.define("behavior", "lunatic/tfs:" .. content.id, { prototype = content.id })
    script_definition:handle("interaction.use", { kind = "replace", route = "use" }, handle_use)
end

return content
