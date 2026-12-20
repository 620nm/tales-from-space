-- TempleOS GodBits.HC:Adam/God/HolySpirit.HC:42-73 uses a replenished bit FIFO.
export type BitSource = { read: (self: BitSource, count: number) -> number }

local bits = {}

local POW2: { [number]: number } = {}
do
	local p = 1
	for i = 0, 24 do
		POW2[i] = p
		p *= 2
	end
end
table.freeze(POW2)

function bits.new(draw: (count: number) -> number): BitSource
	local word = 0
	local remaining = 0
	local function take(self: BitSource, count: number): number
		assert(count >= 0 and count <= 24 and count % 1 == 0, "bit count out of range")
		local value = 0
		local needed = count
		while needed > 0 do
			if remaining == 0 then
				word = draw(24) % 16777216
				remaining = 24
			end
			local used = if needed < remaining then needed else remaining
			local shift = remaining - used
			local divisor = POW2[shift]
			local scale = POW2[used]
			local part = (word // divisor) % scale
			value = value * scale + part
			word %= divisor
			remaining -= used
			needed -= used
		end
		return value
	end
	return { read = take }
end

return bits
