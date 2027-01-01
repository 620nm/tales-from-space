-- WHEN A ROUND STARTS, in one place.
--
-- A server run without `--playtest` installs no map: every round publishes
-- `round.bootstrap` once, before any install, and this pack answers it
-- (the engine's `docs/rounds/lifecycle.md`). The map the host was started
-- with arrives as `host_map`, its stem. The pack ships no default round
-- map, so a server started without one has nothing to instantiate:
-- it says so in the ledger and no round begins.
--
-- Both modes bind the two handlers below with `map_boot.install`. A map that
-- installs is stocked (`lib/cadaver_stock.luau`) before its round begins.

local areas = require("@lib/areas")
local cadaver_stock = require("@lib/cadaver_stock")

local map_boot = {}

-- Ledger kind declared in content/ledger.luau.
local FAILED = "lunatic/tfs:map_boot_failed"
local PREFIX = "lunatic/tfs:"

type SeamRoute = {
    read target_map: string,
    read landing_tag: string,
}

local SEAM_ROUTES: { read [string]: SeamRoute } = table.freeze({
    seam_east = table.freeze({
        target_map = "seam_east",
        landing_tag = "seam_landing_west",
    }),
    seam_west = table.freeze({
        target_map = "seam_west",
        landing_tag = "seam_landing_east",
    }),
} :: { read [string]: SeamRoute })

local function find_seam_landing(map_selector: string, wanted_tag: string): TileAddress?
    local extent = sim.map_extent(map_selector)
    if extent == nil or extent.width <= 0 or extent.height <= 0 or extent.depth <= 0 then
        return nil
    end
    local probe = sim.map_tile(map_selector, 0, 0, extent.lowest)
    if probe == nil then
        return nil
    end
    return areas.first_tile(probe.instance, wanted_tag)
end

local function route_for_area(area: AreaRead): (string?, string?)
    local fields = area.fields
    local target = fields.target
    local landing = fields.landing
    if type(target) == "string" and target ~= "" and type(landing) == "string" and landing ~= "" then
        return target, landing
    end
    for _, tag in area.tags do
        local route = SEAM_ROUTES[tag]
        if route ~= nil then
            return route.target_map, route.landing_tag
        end
    end
    return nil, nil
end

local function transfer_via_area(entity: Handle, area: AreaRead): boolean
    local target_map, landing_tag = route_for_area(area)
    if target_map == nil or landing_tag == nil then
        return false
    end
    local landing = find_seam_landing(PREFIX .. target_map, landing_tag)
        or find_seam_landing(target_map, landing_tag)
    if landing ~= nil then
        sim.entity.transfer({ entity = entity, to = landing })
    end
    return true
end

-- `area.enter.done` on `seam_east`/`seam_west` for bodies. Falls skip here
-- because mid-air transfers refuse `in_motion`; `motion.land.done` handles
-- touchdown.
local function on_seam_enter(ev: AreaEnterDonePayload): ()
    if ev.cause == "fall" then
        return
    end
    transfer_via_area(ev.entity, ev.area)
end

-- A body that came to stand on a seam's tagged area crosses to the other
-- instance's landing.
local function cross_seam(mover: Handle, at: TileAddress): ()
    for _, area in areas.at(at) do
        if transfer_via_area(mover, area) then
            return
        end
    end
end

-- Registers global `area.enter.done` seam crossing handlers at pack load.
function map_boot.register_seams(): ()
    sim.handle("area.enter.done", { kind = "react", area_tag = "seam_east", entity_kind = "body" }, on_seam_enter)
    sim.handle("area.enter.done", { kind = "react", area_tag = "seam_west", entity_kind = "body" }, on_seam_enter)
end

-- `motion.land.done` on a body plan: a fall onto a seam. Mid-air transfers
-- refuse `in_motion`, so the seam waits for the touchdown.
function map_boot.on_land_done(ev: MotionLandDonePayload): ()
    if ev.result ~= "done" or ev.actor.kind ~= "body" then
        return
    end
    cross_seam(ev.actor, ev.at)
end

local function record_failure(stage: string, source: string?, reason: string?)
    sim.ledger.record({
        kind = FAILED,
        fields = { stage = stage, source = source, reason = reason },
    })
end

-- The logical id of a host map stem: its tail is lowercased to the engine's
-- resource-tail rule (lowercase, digits, `_`, `.`, `/`, `-`). Nil when the
-- stem cannot be made valid, so the bootstrap refuses with a row.
local function logical_for_stem(stem: string): string?
    local tail = string.lower(stem)
    if string.match(tail, "^[a-z0-9_][a-z0-9_./-]*$") == nil then
        return nil
    end
    return PREFIX .. tail
end

-- Binds both handlers on `behavior`. The engine settles one install at a
-- time, so one pending request is the whole book.
function map_boot.install(behavior: Definition): ()
    local pending: RequestId? = nil

    behavior:handle("round.bootstrap", { kind = "react" }, function(ev: RoundBootstrapPayload)
        local stem = ev.host_map
        if stem == nil then
            record_failure("no_host_map", nil, nil)
            return
        end
        local logical = logical_for_stem(stem)
        if logical == nil then
            record_failure("invalid_logical", stem, "the stem has no valid resource tail")
            return
        end
        pending = sim.maps.instantiate({
            source = stem,
            logical = logical,
        })
    end)

    local function on_instantiated(ev: MapsInstantiateDonePayload)
        local expected = pending
        if expected == nil or expected ~= ev.request then
            return
        end
        pending = nil
        if ev.result ~= "done" then
            record_failure(ev.result, ev.source, ev.reason)
            return
        end
        if ev.map ~= nil then
            cadaver_stock.stock(ev.map.instance)
        end
        sim.round.begin({ map = ev.logical or ev.source })
    end
    behavior:handle("maps.instantiate.done", { kind = "react" }, on_instantiated)
end

return map_boot
