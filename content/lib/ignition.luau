-- A hot source sets `alight` when a cell has oxidizer and an available
-- fuel inside its reaction window (tg LINDA_fire.dm:23-58 `hotspot_expose`).
-- Fire onsets, including self-igniting plasma, tend the cell and spread
-- to its neighbors. Tending clears spent latches and those that never
-- catch, and keeps established fires latched through temperature pauses.
-- Tending rows are transient (the engine's docs/scripting/execution-model.md §1.4).
--
-- A fuel gas also lights itself at its autoignition temperature. `spark_rule`
-- and `self_lit_rule` write a fuel's two burn rules from one record
-- (lib/fuel_burns.luau), and no mix ever satisfies both.
local ignition = {}

type TemperatureWindow = { read lo: number, read hi: number }
type BurnCheck = "exposure" | "tending"

-- A fuel is available when this phase holds more than nothing and at
-- least `min_mol`. Exposure also needs the rule's temperature window.
type Fuel = {
    id: string,
    phase: "gas" | "liquid" | "solid",
    min_mol: number,
    temp_window: TemperatureWindow,
}

-- How a fuel gas burns, per mole of it (lib/fuel_burns.luau).
export type FuelBurn = {
    fuel: string,
    oxygen: number,
    products: { [string]: number },
    energy: number,
    divisor: number,
    -- Where a spark lights it, and what it needs to light by itself.
    window: TemperatureWindow,
    autoignition_k: number,
}
type BurnGate = {
    min: { string | number }?,
    column: { string | number }?,
    column_below: { string | number }?,
    partial_pressure_at_least: { substance: string, kpa: number }?,
}
-- A reaction file (the engine's docs/chemistry/reactions.md).
export type BurnRule = {
    id: string,
    priority: "fire",
    requires: { BurnGate },
    temp_window: TemperatureWindow,
    reactants: { [string]: number },
    products: { [string]: number },
    rate: { burn: { limiting: string, divisor: number, ramp: { floor_k: number, ceiling_k: number } } },
    energy: number,
    volatile: boolean?,
}

-- Source heat floor in kelvin (tg __DEFINES/atmospherics/atmos_core.dm:130).
local IGNITE_K = 373.15
-- tg effects_sparks.dm:94 (a spark exposes at 1000 K).
local SPARK_K = 1000
-- tg items.dm:958 (`open_flame(700)` for held and worn flames).
local FLAME_K = 700
-- tg LINDA_fire.dm:32 (no fire under half a mole of oxygen).
local MIN_O2_MOL = 0.5
-- The burn rules' `requires` and `column_below` (reactions/*_fire.luau).
local MIN_FUEL_MOL = 0.01
-- A plant coat thinner than this carries no flame (reactions/grass_fire.luau).
local MIN_PLANT_MOL = 0.1
local RESIN_FLOOR = 0.1
-- What a self-lit burn needs of fuel and of oxygen: `MIN_O2_MOL` as the
-- pressure it has in a 3 m3 tile at room temperature. A pressure asks the
-- same of a 50 mL bottle, where half a mole would be 240 atmospheres.
local MIN_SELF_LIT_KPA = 0.4

-- Inclusive cell temperature windows in kelvin, shared with the rules
-- in `reactions/` that explain their tuning.
local WINDOWS = table.freeze({
    ethanol_fire = table.freeze({ lo = 250, hi = 312 }),
    grass_fire = table.freeze({ lo = 250, hi = math.huge }),
    moss_fire = table.freeze({ lo = 250, hi = math.huge }),
    methane_fire = table.freeze({ lo = 85.15, hi = math.huge }),
    ethane_fire = table.freeze({ lo = 138.15, hi = math.huge }),
    hcn_fire = table.freeze({ lo = 255.15, hi = math.huge }),
    hydrogen_fire = table.freeze({ lo = 20.28, hi = math.huge }),
    lox_detonation = table.freeze({ lo = 54.33, hi = math.huge }),
})

-- Liquids burn as vapor over their pool; plants burn where they stand.
-- Acetone and naphtha are unmodeled.
local FUELS: { Fuel } = {
    { id = "ethanol", phase = "gas", min_mol = MIN_FUEL_MOL, temp_window = WINDOWS.ethanol_fire },
    { id = "ethanol", phase = "liquid", min_mol = 0, temp_window = WINDOWS.ethanol_fire },
    { id = "methane", phase = "gas", min_mol = MIN_FUEL_MOL, temp_window = WINDOWS.methane_fire },
    { id = "methane", phase = "liquid", min_mol = 0, temp_window = WINDOWS.methane_fire },
    { id = "ethane", phase = "gas", min_mol = MIN_FUEL_MOL, temp_window = WINDOWS.ethane_fire },
    { id = "ethane", phase = "liquid", min_mol = 0, temp_window = WINDOWS.ethane_fire },
    { id = "hcn", phase = "gas", min_mol = MIN_FUEL_MOL, temp_window = WINDOWS.hcn_fire },
    { id = "hcn", phase = "liquid", min_mol = 0, temp_window = WINDOWS.hcn_fire },
    { id = "hydrogen", phase = "gas", min_mol = MIN_FUEL_MOL, temp_window = WINDOWS.hydrogen_fire },
    { id = "grass", phase = "solid", min_mol = MIN_PLANT_MOL, temp_window = WINDOWS.grass_fire },
    { id = "moss", phase = "solid", min_mol = MIN_PLANT_MOL, temp_window = WINDOWS.moss_fire },
}
-- What the latch lights against liquid oxygen with no air at all: the
-- `requires` of reactions/organics/lox_detonation.luau.
local MIN_LOX_MOL = MIN_FUEL_MOL
local LOX_FUELS: { Fuel } = {
    { id = "methane", phase = "liquid", min_mol = MIN_FUEL_MOL, temp_window = WINDOWS.lox_detonation },
}
-- Rules whose firing lights the neighbors; other reactions also raise
-- `matter.ignition.done` (the engine's docs/reactions/fire.md).
local FIRES = {
    ["lunatic/reaction:ethanol_fire"] = true,
    ["lunatic/reaction:grass_fire"] = true,
    ["lunatic/reaction:moss_fire"] = true,
    ["lunatic/reaction:plasma_fire"] = true,
    ["lunatic/reaction:plasma_fire_supersaturated"] = true,
    ["lunatic/reaction:methane_fire"] = true,
    ["lunatic/reaction:ethane_fire"] = true,
    ["lunatic/reaction:hcn_fire"] = true,
    ["lunatic/reaction:hydrogen_fire"] = true,
    ["lunatic/reaction:lox_detonation"] = true,
}
-- Rules that light with no spark (reactions/autoignition/). Their cell takes
-- the latch, so the flame outlives the heat that began it.
local SELF_LIT = {
    ["lunatic/reaction:hydrogen_autoignition"] = true,
    ["lunatic/reaction:methane_autoignition"] = true,
    ["lunatic/reaction:ethane_autoignition"] = true,
    ["lunatic/reaction:hcn_autoignition"] = true,
    ["lunatic/reaction:ethanol_autoignition"] = true,
    ["lunatic/reaction:tholin_slurry_autoignition"] = true,
}
-- Rules whose onset is a blast as well as a fire (content/main.luau).
local DETONATIONS = {
    ["lunatic/reaction:lox_detonation"] = true,
}
-- Pack feel; tg spreads and tends once per process.
local SPREAD_SECONDS = 2
local TEND_SECONDS = 1
-- A tending entry older than this many spreads is stale.
local STALE_SPREADS = 3
-- A latched cell that has not lit within this many spreads loses the latch.
local QUIET_SPREADS = 3
-- Declared in `content/visual_effects.luau` (tg effects_sparks.dm:8-13,20-21,44).
local IGNITION_EFFECT = "lunatic/tfs:ignition"

local LATCH_COLUMN = "alight"
local LATCH_ON = 0.5
local LIT_STATE = "lit"

ignition.FLAME_TIMER = "lunatic/tfs:flame_tend"

ignition.IGNITE_K = IGNITE_K
ignition.SPARK_K = SPARK_K
ignition.FLAME_K = FLAME_K
ignition.MIN_O2_MOL = MIN_O2_MOL
ignition.MIN_FUEL_MOL = MIN_FUEL_MOL
ignition.RESIN_FLOOR = RESIN_FLOOR
for _, fuel in FUELS do
    table.freeze(fuel)
end
ignition.FUELS = table.freeze(FUELS)
ignition.WINDOWS = WINDOWS
ignition.SPREAD_SECONDS = SPREAD_SECONDS
ignition.TEND_SECONDS = TEND_SECONDS

-- What a fuel's two rules share, so a lit mix and a hot one burn alike.
local function burn_rule(
    id: string,
    burn: FuelBurn,
    window: TemperatureWindow,
    requires: { BurnGate },
    volatile: boolean?
): BurnRule
    local limiting = burn.fuel .. ":gas"
    requires[#requires + 1] = { column_below = { "atmos_resin", RESIN_FLOOR } }
    return {
        id = id,
        priority = "fire",
        requires = requires,
        temp_window = window,
        reactants = { [limiting] = 1.0, ["o2:gas"] = burn.oxygen },
        products = table.clone(burn.products),
        rate = {
            burn = {
                limiting = limiting,
                divisor = burn.divisor,
                ramp = { floor_k = burn.window.lo, ceiling_k = burn.autoignition_k },
            },
        },
        energy = burn.energy,
        volatile = volatile,
    }
end

-- The fire a spark starts: only a tile holds the latch.
function ignition.spark_rule(id: string, burn: FuelBurn): BurnRule
    return burn_rule(id, burn, burn.window, {
        { min = { burn.fuel .. ":gas", MIN_FUEL_MOL } },
        { min = { "o2:gas", MIN_FUEL_MOL } },
        { column = { LATCH_COLUMN, LATCH_ON } },
    })
end

-- The fire heat alone starts, in a tile, a pipe or a vessel. Where the spark
-- rule reaches this hot, the latch says which of the two burns. A holder
-- that is no tile carries no latch and passes. `volatile` puts a vessel's
-- first firing on the record, since it raises no ignition edge.
function ignition.self_lit_rule(id: string, burn: FuelBurn): BurnRule
    local requires: { BurnGate } = {
        { partial_pressure_at_least = { substance = burn.fuel, kpa = MIN_SELF_LIT_KPA } },
        { partial_pressure_at_least = { substance = "o2", kpa = MIN_SELF_LIT_KPA } },
    }
    if burn.window.hi >= burn.autoignition_k then
        requires[#requires + 1] = { column_below = { LATCH_COLUMN, LATCH_ON } }
    end
    return burn_rule(id, burn, { lo = burn.autoignition_k, hi = math.huge }, requires, true)
end

type Tending = {
    at: TileAddress,
    key: string,
    -- The tick of the task's last visit.
    visited: number,
    -- Whether the cell has burned since it latched.
    lit: boolean,
    -- The tick the row began.
    latched: number,
    -- Whether the task began in this cell's own ignition edge. A task
    -- carries its spawner's reach, and only that anchor reaches every
    -- neighbor a spread may latch.
    anchored: boolean,
}

-- Cells whose tending task is running, by "x:y:z" on their own map; maps share
-- those, so a key holds a row per map.
local tending: { [string]: { Tending } } = {}

local CARDINALS = {
    { dx = 1, dy = 0 },
    { dx = -1, dy = 0 },
    { dx = 0, dy = 1 },
    { dx = 0, dy = -1 },
}

local function holds_any(reading: MatterRead, fuels: { Fuel }, check: BurnCheck): boolean
    local temp_k = reading.temp_k
    for _, fuel in fuels do
        local held = reading.contents[fuel.id]
        if held == nil then
            continue
        end
        local window = fuel.temp_window
        if check == "exposure" and not (temp_k >= window.lo and temp_k <= window.hi) then
            continue
        end
        local moles = if fuel.phase == "gas" then held.gas
            elseif fuel.phase == "liquid" then held.liquid
            else held.solid
        if moles ~= nil and moles > 0 and moles >= fuel.min_mol then
            return true
        end
    end
    return false
end

-- Exposure checks the temperature. Tending uses the supply and resin
-- gates so a fire keeps its latch through a temperature pause.
local function burnable(reading: MatterRead, check: BurnCheck): boolean
    if (reading.columns.atmos_resin or 0) >= RESIN_FLOOR then
        return false
    end
    local oxygen = reading.contents.o2
    if oxygen == nil then
        return false
    end
    if (oxygen.gas or 0) >= MIN_O2_MOL and holds_any(reading, FUELS, check) then
        return true
    end
    return (oxygen.liquid or 0) >= MIN_LOX_MOL and holds_any(reading, LOX_FUELS, check)
end

-- Nil past the map's edge.
local function tile_beside(center: TileAddress, dx: number, dy: number): TileAddress?
    return sim.map_tile(center, center.x + dx, center.y + dy, center.z)
end
ignition.tile_beside = tile_beside

local function cell_key(at: TileAddress): string
    return at.x .. ":" .. at.y .. ":" .. at.z
end

local function tending_row(key: string, at: TileAddress): Tending?
    local rows = tending[key]
    if rows == nil then
        return nil
    end
    for _, row in rows do
        if row.at == at then
            return row
        end
    end
    return nil
end

local function stop_tending(row: Tending): ()
    local rows = tending[row.key]
    local index = if rows ~= nil then table.find(rows, row) else nil
    if rows == nil or index == nil then
        return
    end
    table.remove(rows, index)
    if #rows == 0 then
        tending[row.key] = nil
    end
end

local expose: (at: TileAddress, heat_k: number) -> boolean

local function spread(at: TileAddress): ()
    local at_x, at_y, at_z = at.x, at.y, at.z
    for _, step in CARDINALS do
        local beside = sim.map_tile(at, at_x + step.dx, at_y + step.dy, at_z)
        if beside ~= nil then
            expose(beside, FLAME_K)
        end
    end
end

local function clear_latch(at: TileAddress, reading: MatterRead): ()
    if (reading.columns[LATCH_COLUMN] or 0) >= LATCH_ON then
        sim.matter.set_column({ owner = at.matter, column = LATCH_COLUMN, value = 0 })
    end
end

-- The cell's tending row, its task started unless a live one holds it.
-- A later task on the same row key ends an older, delayed one, and an
-- `anchored` call replaces a row a tool or a neighbor began.
local function ensure_tending(at: TileAddress, anchored: boolean): Tending
    local spread_ticks = sim.ticks(SPREAD_SECONDS)
    local key = cell_key(at)
    local held = tending_row(key, at)
    local now = sim.tick()
    local latched = now
    if held ~= nil then
        local live = now - held.visited <= spread_ticks * STALE_SPREADS
        if live and (held.anchored or not anchored) then
            return held
        end
        if live then
            latched = held.latched
        end
        stop_tending(held)
    end
    local row: Tending = {
        at = at,
        key = key,
        visited = now,
        lit = false,
        latched = latched,
        anchored = anchored,
    }
    local bucket = tending[key]
    if bucket == nil then
        bucket = {}
        tending[key] = bucket
    end
    bucket[#bucket + 1] = row
    sim.spawn_task("round", function()
        while true do
            sim.sleep(SPREAD_SECONDS)
            local rows = tending[row.key]
            if rows == nil or table.find(rows, row) == nil then
                return
            end
            -- The cell may have moved with its deck (`ignition.carry`).
            local cell = row.at
            if not cell.instance.alive then
                stop_tending(row)
                return
            end
            local reading = sim.matter_read(cell.matter)
            if reading == nil then
                stop_tending(row)
                return
            end
            local current_tick = sim.tick()
            local quiet = not row.lit and current_tick - row.latched >= spread_ticks * QUIET_SPREADS
            if quiet or not burnable(reading, "tending") then
                clear_latch(cell, reading)
                stop_tending(row)
                return
            end
            row.visited = current_tick
            if row.lit then
                spread(cell)
            end
        end
    end)
    return row
end

-- A hot-enough source can expose an eligible tile. Returns true when
-- the tile is eligible and holds the latch or accepts the write.
expose = function(at: TileAddress, heat_k: number): boolean
    if heat_k < IGNITE_K then
        return false
    end
    local owner = at.matter
    local reading = sim.matter_read(owner)
    if reading == nil or not burnable(reading, "exposure") then
        return false
    end
    if (reading.columns[LATCH_COLUMN] or 0) < LATCH_ON then
        if sim.matter.set_column({ owner = owner, column = LATCH_COLUMN, value = 1 }) ~= nil then
            return false
        end
    end
    ensure_tending(at, false)
    return true
end
ignition.expose = expose

-- Fires on a floor that has moved burn on where `moved` says their cells are
-- now; it answers nil for a cell that stayed.
function ignition.carry(moved: (at: TileAddress) -> TileAddress?): ()
    local rows: { Tending } = {}
    for _, bucket in tending do
        for _, row in bucket do
            rows[#rows + 1] = row
        end
    end
    for _, row in rows do
        local to = moved(row.at)
        if to ~= nil then
            stop_tending(row)
            row.at = to
            row.key = cell_key(to)
            local bucket = tending[row.key]
            if bucket == nil then
                tending[row.key] = { row }
            else
                bucket[#bucket + 1] = row
            end
        end
    end
end

function ignition.spark(at: TileAddress): ()
    sim.visual.emit({ effect = IGNITION_EFFECT, at = at })
    expose(at, SPARK_K)
end

-- A lit tool clicked on a tile: lights it when it burns, else declines.
function ignition.act(self: Handle, user: Handle, ev: InteractionUsePayload): { replaced: boolean }
    if self.state ~= LIT_STATE or not expose(ev.at, FLAME_K) then
        return { replaced = false }
    end
    sim.message.send({
        recipient = user,
        message = sim.msg("lunatic/tfs:ui.message.ignite", {}),
    })
    return { replaced = true }
end

-- `matter.ignition.done`: a fire keeps its cell tended and spreads at once.
-- A ceiling flap re-fires the edge; the row absorbs it.
function ignition.on_ignited(ev: MatterIgnitionDonePayload): ()
    local self_lit = SELF_LIT[ev.rule] == true
    if not self_lit and not FIRES[ev.rule] then
        return
    end
    local row = ensure_tending(ev.at, true)
    if self_lit then
        expose(ev.at, SPARK_K)
    end
    if not row.lit then
        row.lit = true
        spread(ev.at)
    end
end

-- Whether a `matter.ignition.done` rule is a blast as well as a fire.
-- The cell's first firing names its biggest-energy rule, so a cell that
-- was already burning raises no edge (the engine's docs/reactions/fire.md).
function ignition.detonates(rule: string): boolean
    return DETONATIONS[rule] == true
end

-- A lit item tends the tile it is at once a second while it burns. Call
-- beside each `sim.flame.set({ entity = self, on = true })`; the entity-scoped
-- timer stops rescheduling once the flame goes out and cancels on despawn.
function ignition.tend_flame(self: Handle): ()
    if not self.alive then
        return
    end
    if sim.timer.remaining({ scope = self, id = ignition.FLAME_TIMER }) ~= nil then
        return
    end
    sim.timer.schedule({
        id = ignition.FLAME_TIMER,
        scope = self,
        delay_seconds = TEND_SECONDS,
    })
end

function ignition.on_timer_fire(ev: TimerFirePayload): ()
    if ev.timer ~= ignition.FLAME_TIMER then
        return
    end
    local self = ev.scope_entity
    if self == nil or not self.alive or self.state ~= LIT_STATE then
        return
    end
    local site = self.site
    if site ~= nil then
        expose(site, FLAME_K)
    end
    sim.timer.schedule({
        id = ignition.FLAME_TIMER,
        scope = self,
        delay_seconds = TEND_SECONDS,
    })
end

return ignition
