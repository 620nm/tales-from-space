-- The tray side of a closet that has one (a cadaver chamber): tg's
-- `open()` puts what it held on the turf it faces (`morgue.dm:134-147`) and
-- `close()` takes back what lies there (`:149-169`). Here what the open
-- released steps onto that tile through the ordinary movement rules, so a
-- wall or a dense thing there keeps it on the closet's own tile; `closing`
-- gathers from both tiles.

local data = require("@lib/closets/data")
local tile_steps = require("@lib/tile_steps")

local tray = {}

-- The direction `container`'s tray slides out, honoring its facing and
-- falling back to its family's canonical direction (`"south"`).
function tray.direction(container: Handle): string?
	local family = data.family_of(container.prototype)
	if family == nil or family.tray == nil then
		return nil
	end
	return container.facing or family.tray
end

-- The tile `container`'s tray slides out onto, or nil for a closet with no
-- tray or a facing tile off its map.
function tray.tile(container: Handle): TileAddress?
	local direction = tray.direction(container)
	local at = container.tile
	if direction == nil or at == nil then
		return nil
	end
	return tile_steps.toward(at, direction)
end

-- `container.open.done`: each item and body the open left on the closet's
-- tile steps one tile out the tray's way (tg's `forceMove(dump_turf)`,
-- `morgue.dm:141-144`). Other closets stay, as `closing` never takes them.
function tray.slide_out(ev: ContainerOpenDonePayload): ()
	local container = ev.subject
	if ev.result ~= "done" or container == nil then
		return
	end
	local direction = tray.direction(container)
	if direction == nil then
		return
	end
	local contents = sim.query.things({
		center = assert(container.tile),
		shape = { circle = { radius = 0 } },
		filter = { placement = "placed" },
	})
	for _, candidate in contents.rows do
		if candidate ~= container
			and data.family_of(candidate.prototype) == nil
			and (candidate.kind == "item" or sim.body.read(candidate) ~= nil)
		then
			sim.entity.step({ entity = candidate, direction = direction })
		end
	end
end

return tray
