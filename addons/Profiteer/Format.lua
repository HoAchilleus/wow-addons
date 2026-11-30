-- Text formatting for chat output. No game API.
local _, ns = ...

local Format = {}
ns.Format = Format

-- 123456 -> "12g 34s 56c"; drops empty parts and keeps the sign.
function Format.Money(copper)
	if copper == nil then return "?" end
	local sign = copper < 0 and "-" or ""
	copper = math.floor(math.abs(copper) + 0.5)
	local g, s, c = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
	local parts = {}
	if g > 0 then parts[#parts + 1] = g .. "g" end
	if s > 0 then parts[#parts + 1] = s .. "s" end
	if c > 0 or #parts == 0 then parts[#parts + 1] = c .. "c" end
	return sign .. table.concat(parts, " ")
end

-- 0.254 -> "25%"
function Format.Percent(ratio)
	if ratio == nil then return "?" end
	return string.format("%d%%", math.floor(ratio * 100 + 0.5))
end
