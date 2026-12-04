local strange_disk = require("@lib/strange_disk/init")

export type Presentation = {
	bitmap: {
		width: number,
		height: number,
		palette: { string },
		pixels: string,
	},
}

local COLORS = { "#000000", "#AA0000", "#AAAAAA", "#555555", "#FFFFFF" }
local reader = {}

function reader.read(body: string): Presentation?
	local decoded = strange_disk.parse(body)
	if decoded == nil then return nil end
	return {
		bitmap = {
			width = decoded.width,
			height = decoded.height,
			palette = COLORS,
			pixels = decoded.pixels,
		},
	}
end

function reader.register()
	sim.documents.reader.register("strange_disk", reader.read)
end

return reader
