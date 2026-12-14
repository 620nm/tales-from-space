-- A free side applies only inside an authorized hand interaction.
-- tg code/game/machinery/doors/door.dm:331-368 and windowdoor.dm:51-61,463-466.
local sides = {}

local FREE = "lunatic/tfs:windoor_free_"
local HAND = "lunatic/tfs:windoor_hand"
local REVERSE: { [string]: string } = { north = "south", south = "north", east = "west", west = "east" }

type Knob = { kind: "flag", field: string, label: string, default: boolean }
type Hand = { actor: EntityRef, tick: number, closing: boolean }

function sides.placement(): { [string]: Knob }
    local placement: { [string]: Knob } = {}
    for _, dir in { "north", "south", "east", "west" } do
        placement["free_" .. dir] = {
            kind = "flag",
            field = FREE .. dir,
            label = "lunatic/tfs:editor.windoor.free_" .. dir,
            default = false,
        }
    end
    return placement
end

function sides.register(): ()
    for _, knob in sides.placement() do
        sim.define("entity_field", knob.field, { schema = "bool", replicate = "server" })
    end
    sim.define("entity_field", HAND, {
        schema = { kind = "record", fields = { actor = "entity", tick = "int", closing = "bool" } },
        replicate = "server",
    })
end

-- Whether the leaf's `free_<dir>` knob is set, on its axis or not.
function sides.is_free(leaf: Handle, dir: string): boolean
    return sim.field.get(leaf, FREE .. dir) == true
end

-- Keep all four settings. Only the component along the installed axis counts.
function sides.free(leaf: Handle, actor: Handle): boolean
    local at, from, dir = leaf.tile, actor.tile, leaf.facing
    if at == nil or from == nil or at.instance ~= from.instance or at.z ~= from.z or dir == nil then
        return false
    end
    local side: string?
    if at.x == from.x and at.y == from.y then
        side = REVERSE[dir]
    elseif dir == "north" or dir == "south" then
        side = if at.y == from.y then nil elseif from.y < at.y then "north" else "south"
    elseif dir == "east" or dir == "west" then
        side = if at.x == from.x then nil elseif from.x < at.x then "west" else "east"
    end
    return side ~= nil and sides.is_free(leaf, side)
end

function sides.authorizes(ev: AccessPermissionPayload): boolean
    local hand: Hand? = sim.field.get(ev.subject, HAND)
    return hand ~= nil and ev.actor ~= nil and hand.tick == sim.tick()
        and ev.operation == (if hand.closing then "close" else "open")
        and sim.resolve(hand.actor) == ev.actor
end

-- Door authorization runs synchronously between the ordered set and clear.
-- Distinct effects keep the grant confined to this order, including on refusal.
function sides.click(leaf: Handle, actor: Handle, closing: boolean, grant: boolean, id: string): ()
    if grant then
        sim.field.set({ entity = leaf, key = HAND, value = { actor = actor, tick = sim.tick(), closing = closing } })
    end
    if closing then
        sim.door.close({ subject = leaf, actor = actor, request_id = id })
    else
        sim.door.open({ subject = leaf, actor = actor, request_id = id })
    end
    if grant then
        sim.field.clear({ entity = leaf, key = HAND })
    end
end

return sides
