-- The box on the wall between open and shut. An area control board makes
-- one open box, and what it closes into is decided by what is fitted in it
-- then: a network card, a battery, or both. Prying a finished box open
-- turns it back into the open one, parts and all, so changing a part and
-- closing the cover again asks the same table.
--
-- The steps are tg's (code/modules/power/apc/apc_tool_act.dm): a crowbar
-- opens the cover and closes it (:226-243), the cell goes in by hand
-- (:34-50) and comes out into one (apc_attack.dm:86-93). A cover opens only
-- while the box is unlocked (:227, "cover is locked!").
--
-- Every exchange is one `sim.structure.replace`. Closing names the parts in
-- `fit`, so the new box holds those very things: the card keeps its
-- address, the battery its charge. The files go with `store_from`, and so does
-- each program both forms have a slot for. Every form shares `area_box.files`,
-- and an access point declares the `power` slot it never runs: closed on a card
-- alone, it still holds the program it will run when a battery goes back in.
local device_link = require("@lib/device_link")
local media_drive = require("@lib/media_drive")

local area_box = {}

export type UseResult = boolean | { replaced: boolean } | { refused: string }
type Kept = { [string]: string | boolean }
type Seat = { seat: string, tags: { string } }
-- A queued exchange's actor and, for an opening, the parts and settings that
-- follow it.
type Ticket = { actor: Handle, parts: { Handle }?, kept: Kept? }

local OPEN = "area_box"
local CROWBAR = "crowbar"
local MESSAGE = "lunatic/tfs:lib.area_box."
area_box.OPEN = OPEN
area_box.COVER_LOCKED = MESSAGE .. "cover_locked"
area_box.DISK_BLOCKED = MESSAGE .. "disk_blocked"
area_box.CARD_SEAT = "card"
area_box.CELL_SEAT = "cell"
-- The box's own words that outlive an opening: its name, its lock's key and
-- how its cable lines were set, each a field of its own so that a map can
-- say them and a saved map keeps them (structures/power/area_box.luau).
local KEPT = "lunatic/tfs:kept_"
-- The access word that unlocks a box with no network lock; empty: anyone.
area_box.LOCK_KEY = "lunatic/tfs:lock_access"

-- What each fitted tag goes into.
local SEATS: { Seat } = table.freeze({
    { seat = area_box.CARD_SEAT, tags = { "network_card" } },
    { seat = area_box.CELL_SEAT, tags = { "power_cell", "battery" } },
})

-- The table: which box a card and a battery make. Neither makes none.
type Product = { card: boolean, cell: boolean, box: string, name: string }
local PRODUCTS: { Product } = table.freeze({
    { card = true, cell = false, box = "access_point", name = "access point" },
    { card = false, cell = true, box = "apc", name = "area power control" },
    { card = true, cell = true, box = "apn", name = "area power and network" },
})

-- What can stop a store from taking the stock program of a slot new to it.
local DISK_REFUSALS: { [string]: boolean } = {
    ["engine.structure.replace.store_full"] = true,
    ["engine.structure.replace.store_clash"] = true,
}
table.freeze(DISK_REFUSALS)

-- The `files` block of every form of the box, so that whatever one form holds
-- the next one takes.
function area_box.files(seed: { { reference: string } }?): { [string]: any }
    return { capacity = 65536, files = 16, seed = seed }
end

-- The open box's `seats` block.
function area_box.seats(): { [string]: { [string]: any } }
    local seats = {}
    for _, slot in SEATS do
        seats[slot.seat] = {
            accepts = { tags = slot.tags },
            placed = true,
            label = "lunatic/tfs:editor.area_box." .. slot.seat,
        }
    end
    return seats
end

local LINES = table.freeze({ "l1", "l2", "l3" })
-- A new power box's lines: fed from L2, feeding L1 and L3.
area_box.LINE_DEFAULTS = table.freeze({ l1 = "output", l2 = "input", l3 = "output" }) :: { [string]: string }

-- The kept words that are text; each line keeps a reserve flag beside them.
local KEPT_WORDS = table.freeze({ "name", "key", "l1", "l2", "l3" })

-- The open box's `placement` knobs: what it kept, for a map to say.
function area_box.placement(lock_words: { string }, line_modes: { string }): { [string]: { [string]: any } }
    local function knob(word: string, kind: string, default: string | boolean, options: { string }?): { [string]: any }
        return {
            field = KEPT .. word,
            kind = kind,
            default = default,
            options = options,
            label = "lunatic/tfs:editor.area_box.kept_" .. word,
        }
    end
    local knobs = {
        kept_name = knob("name", "text", ""),
        kept_key = knob("key", "choice", "", lock_words),
    }
    for _, line in LINES do
        knobs["kept_" .. line] = knob(line, "choice", "", line_modes)
        knobs["kept_" .. line .. "_reserve"] = knob(line .. "_reserve", "flag", false)
    end
    return knobs
end

local function read_kept(box: Handle): Kept
    local keys: { string } = {}
    for _, word in KEPT_WORDS do
        keys[#keys + 1] = KEPT .. word
    end
    for _, line in LINES do
        keys[#keys + 1] = KEPT .. line .. "_reserve"
    end
    local kept: Kept = {}
    for key, value in sim.field.read(box, keys) do
        if value ~= "" then
            kept[string.sub(key, #KEPT + 1)] = value
        end
    end
    return kept
end

local tickets: { [number]: Ticket } = {}
local next_ticket = 0

local function product_of(box: string?): Product?
    for _, product in PRODUCTS do
        if product.box == box then
            return product
        end
    end
    return nil
end

local function product_for(card: boolean, cell: boolean): Product?
    for _, product in PRODUCTS do
        if product.card == card and product.cell == cell then
            return product
        end
    end
    return nil
end

local function send(actor: Handle, key: string): ()
    if actor.alive then
        sim.message.send({ recipient = actor, message = sim.msg(key, {}) })
    end
end

local function seated(box: Handle, seat: string): Handle?
    return sim.seat.contents(box, seat)[1]
end

local function queue(command: StructureReplaceCommand, ticket: Ticket): boolean
    next_ticket += 1
    tickets[next_ticket] = ticket
    command.token = next_ticket
    if sim.structure.replace(command) ~= nil then
        tickets[next_ticket] = nil
        return false
    end
    return true
end

-- What a finished box carries through an opening.
local function kept_of(box: Handle, product: Product): Kept
    local kept: Kept = {}
    if box.name ~= nil and box.name ~= product.name then
        kept.name = box.name
    end
    local requirement = sim.access.requirement_of(box)
    local word = if requirement ~= nil and requirement.lock ~= nil then requirement.lock:word() else nil
    local key = word or sim.field.get(box, area_box.LOCK_KEY)
    if type(key) == "string" and key ~= "" then
        kept.key = key
    end
    if product.cell then
        local rows = sim.property.read(box) :: { [string]: { value: any } }?
        for index, line in LINES do
            local slot = "ports.0." .. (index - 1)
            local mode = if rows ~= nil then rows[slot .. ".mode"] else nil
            local reserve = if rows ~= nil then rows[slot .. ".reserve"] else nil
            if mode ~= nil then
                kept[line] = mode.value
            end
            if reserve ~= nil then
                kept[line .. "_reserve"] = reserve.value == true
            end
        end
    end
    return kept
end

-- The placement bag a closing box stands up with. A power box always says
-- its lines: a replacement given no bag stands without its entry's defaults.
local function props_of(box: Handle, product: Product): { [string]: boolean | number | string }?
    local kept = read_kept(box)
    local props: { [string]: boolean | number | string } = {}
    if kept.name ~= nil then
        props.name = kept.name
    end
    if kept.key ~= nil then
        props[if product.card then "access" else "lock_access"] = kept.key
    end
    if product.cell then
        for _, line in LINES do
            props[line] = kept[line] or area_box.LINE_DEFAULTS[line]
            if kept[line .. "_reserve"] == true then
                props[line .. "_reserve"] = true
            end
        end
    end
    return if next(props) ~= nil then props else nil
end

-- A crowbar on a finished box: the cover comes open and the parts stay in
-- it, unless its own lock is shut.
function area_box.open(ev: InteractionUsePayload): UseResult
    local box, crowbar = ev.subject, ev.implement
    if crowbar == nil or crowbar.prototype ~= CROWBAR or ev.gesture ~= "primary" then
        return { replaced = false }
    end
    local product, at = product_of(box.prototype), box.tile
    if product == nil or at == nil then
        return { replaced = false }
    end
    if device_link.locked(box) then
        return { refused = area_box.COVER_LOCKED }
    end
    local command: StructureReplaceCommand = {
        remove = { box },
        spawn = { definition = OPEN, at = at, store_from = box },
    }
    if not sim.structure.can_replace(command).ok then
        return { refused = MESSAGE .. "stuck" }
    end
    local ticket: Ticket = {
        actor = ev.actor,
        parts = sim.seat.contents(box, "parts"),
        kept = kept_of(box, product),
    }
    -- The parts land on the tile as the box comes down; `replaced` puts
    -- them back in.
    if not queue(command, ticket) then
        return { refused = MESSAGE .. "stuck" }
    end
    sim.sound.play({ sound = "crowbar", at = at })
    return true
end

local function close(ev: InteractionUsePayload): UseResult
    local box, at = ev.subject, ev.subject.tile
    local card, cell = seated(box, area_box.CARD_SEAT), seated(box, area_box.CELL_SEAT)
    local product = product_for(card ~= nil, cell ~= nil)
    if product == nil then
        return { refused = MESSAGE .. "nothing_fitted" }
    end
    if at == nil then
        return true
    end
    local parts: { Handle } = {}
    if card ~= nil then
        parts[#parts + 1] = card
    end
    if cell ~= nil then
        parts[#parts + 1] = cell
    end
    local command: StructureReplaceCommand = {
        remove = { box },
        spawn = {
            definition = product.box,
            at = at,
            props = props_of(box, product),
            fit = parts,
            store_from = box,
        },
    }
    local verdict = sim.structure.can_replace(command)
    if not verdict.ok and DISK_REFUSALS[verdict.reason or ""] then
        return { refused = area_box.DISK_BLOCKED }
    end
    if not verdict.ok or not queue(command, { actor = ev.actor }) then
        return { refused = MESSAGE .. "stuck" }
    end
    sim.sound.play({ sound = "crowbar", at = at })
    return true
end

local function put_in(ev: InteractionUsePayload, item: Handle): UseResult
    local box = ev.subject
    for _, slot in SEATS do
        if box:item_slot_accepts(slot.seat, item) then
            if seated(box, slot.seat) ~= nil then
                return { refused = MESSAGE .. slot.seat .. "_occupied" }
            end
            sim.entity.transfer({
                entity = item,
                to = { holder = box, seat = slot.seat },
                reason = "area_box_fit",
            })
            sim.sound.play({ sound = "click", at = ev.at })
            send(ev.actor, MESSAGE .. slot.seat .. "_in")
            return true
        end
    end
    return { replaced = false }
end

-- The battery comes out first, tg's order (apc_attack.dm:86-93).
local function take(ev: InteractionUsePayload): UseResult
    for index = #SEATS, 1, -1 do
        local seat = SEATS[index].seat
        if media_drive.eject(ev.subject, seat, ev.actor, ev.at, nil, "area_box_take") then
            sim.sound.play({ sound = "click", at = ev.at })
            send(ev.actor, MESSAGE .. seat .. "_out")
            return true
        end
    end
    return { refused = MESSAGE .. "empty" }
end

-- `interaction.use` on the open box.
function area_box.use(ev: InteractionUsePayload): UseResult
    local held = ev.implement
    if ev.gesture ~= "primary" then
        return { replaced = false }
    elseif held == nil then
        return take(ev)
    elseif held.prototype == CROWBAR then
        return close(ev)
    end
    return put_in(ev, held)
end

-- The open box shows whether a cell sits in it (tg's `apc2` and `apc1`).
function area_box.sync(box: Handle?): ()
    if box == nil or not box.alive or box.prototype ~= OPEN then
        return
    end
    local state = if seated(box, area_box.CELL_SEAT) ~= nil then "powered" else "open"
    if box.state ~= state then
        sim.appearance.set_state({ entity = box, state = state })
    end
end

-- `structure.replace.done` on any of the four boxes: an opened box takes
-- its parts back in and remembers its settings.
function area_box.replaced(ev: StructureReplaceDonePayload): ()
    local id = ev.token
    local ticket = if type(id) == "number" then tickets[id] else nil
    if ticket == nil then
        return
    end
    tickets[id] = nil
    local box = ev.entity
    if ev.result ~= "done" or box == nil then
        send(ticket.actor, MESSAGE .. "stuck")
        return
    end
    if box.prototype ~= OPEN then
        send(ticket.actor, MESSAGE .. "closed")
        return
    end
    for word, value in ticket.kept or {} do
        sim.field.set({ entity = box, key = KEPT .. word, value = value })
    end
    for _, part in ticket.parts or {} do
        for _, slot in SEATS do
            if part.alive and box:item_slot_accepts(slot.seat, part) then
                sim.entity.transfer({
                    entity = part,
                    to = { holder = box, seat = slot.seat },
                    reason = "area_box_open",
                })
            end
        end
    end
    send(ticket.actor, MESSAGE .. "opened")
end

function area_box.transferred(ev: EntityTransferDonePayload): ()
    if ev.result == "done" then
        area_box.sync(ev.holder)
        area_box.sync(ev.from_holder)
    end
end

function area_box.register(): ()
    for _, word in KEPT_WORDS do
        sim.define("entity_field", KEPT .. word, {
            schema = { kind = "str", max_bytes = 1024 },
            replicate = "server",
        })
    end
    for _, line in LINES do
        sim.define("entity_field", KEPT .. line .. "_reserve", { schema = "bool", replicate = "server" })
    end
end

-- The hint a finished box adds for its crowbar.
function area_box.open_action(): { [string]: any }
    return {
        id = "open_cover",
        gesture = "primary",
        route = "receiver",
        label = "lunatic/tfs:ui.affordance.open_cover",
        held = { fact = "held.proto", value = CROWBAR },
        uses_held = true,
        suggest_implement = { item = CROWBAR },
    }
end

return area_box
