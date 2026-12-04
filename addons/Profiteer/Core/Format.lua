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

-- The other way: "1g 50s", "1g50s", "75c" -> copper. A plain number is
-- silver ("10" -> 1000). Nil if it can't be read.
function Format.ParseMoney(text)
	text = (text or ""):lower():gsub("%s+", "")
	if text == "" then return nil end
	if text:match("^%d+$") then return tonumber(text) * 100 end
	local copper = 0
	local rest = text:gsub("(%d+)([gsc])", function(n, unit)
		copper = copper + tonumber(n) * ({ g = 10000, s = 100, c = 1 })[unit]
		return ""
	end)
	if rest ~= "" then return nil end
	return copper
end

-- 169200 -> "1d 23h"; 3600 -> "1h"; 600 -> "10m"
function Format.Duration(seconds)
	local days, hours = math.floor(seconds / 86400), math.floor(seconds / 3600) % 24
	local minutes = math.floor(seconds / 60) % 60
	local parts = {}
	if days > 0 then parts[#parts + 1] = days .. "d" end
	if hours > 0 then parts[#parts + 1] = hours .. "h" end
	if minutes > 0 and days == 0 then parts[#parts + 1] = minutes .. "m" end
	-- Never "30s": it would read as 30 silver.
	return #parts > 0 and table.concat(parts, " ") or (seconds > 0 and "<1m" or "0m")
end

-- 0.254 -> "25%"
function Format.Percent(ratio)
	if ratio == nil then return "?" end
	return string.format("%d%%", math.floor(ratio * 100 + 0.5))
end

-- Coin icons, as the game draws money: "4s 77c" -> 4 [silver] 77 [copper].
local COIN_ICONS = {
	g = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t",
	s = "|TInterface\\MoneyFrame\\UI-SilverIcon:0:0:2:0|t",
	c = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t",
}
local COIN_LETTERS = { Gold = "g", Silver = "s", Copper = "c" }

-- Every amount of money in a piece of text (as Format.Money writes it), with
-- coin icons for the g, s and c. Other text is left alone.
function Format.Coins(text)
	if type(text) ~= "string" then return text end
	return (text:gsub("(%d)([gsc])%f[^%w]", function(digit, unit) return digit .. COIN_ICONS[unit] end))
end

-- The other way: coin icons back to g, s and c (for tests and plain text).
function Format.Plain(text)
	if type(text) ~= "string" then return text end
	return (text:gsub("|TInterface\\MoneyFrame\\UI%-(%a+)Icon[^|]*|t", COIN_LETTERS))
end

-- Colours, as hex for |cff...|r codes.
Format.QUALITY_COLORS = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000" }
Format.TONE_COLORS = { good = "33dd33", bad = "ee4444", gold = "ffd100", muted = "808080" }

function Format.Color(hex, text)
	return "|cff" .. hex .. text .. "|r"
end

-- Text in a tone's colour ("good", "bad", "gold", "muted"), or unchanged.
function Format.Tone(tone, text)
	local hex = tone and Format.TONE_COLORS[tone]
	return hex and Format.Color(hex, text) or text
end
