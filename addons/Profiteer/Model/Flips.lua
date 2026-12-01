-- Is an item a flip: listed cheap enough to buy now and sell later for a
-- profit? Pure maths on its price, normal price and how it trades; no game API.
--
--   AH flip       the cheapest listing is at least MIN_DISCOUNT under normal,
--                 and selling at normal, after the AH cut, still profits
--   vendor flip   the cheapest listing is under what a vendor pays: a sure
--                 profit, no cut
--
-- Only items that trade reliably count: listed most days, more than a couple
-- up, and with a normal price from enough days. Otherwise "normal" can't be
-- trusted, and buying is a gamble.
local _, ns = ...

local Flips = {}
ns.Flips = Flips

Flips.AH_CUT = 0.05
Flips.MIN_DISCOUNT = 0.20     -- under normal by at least this much
Flips.MIN_RETURN = 0.15       -- "buy up to": the most to pay and still make this
Flips.MIN_LISTED_DAYS = 10    -- of the last SPAN days
Flips.SPAN = 14
Flips.MIN_AVAILABLE = 3       -- listed on average
Flips.MIN_NORMAL_DAYS = 5     -- days the normal price comes from

-- Judges an item. `m` = { price (cheapest listing now), normal, normalDays,
-- listedDays (of the last SPAN), available (average listed), vendorSell }.
-- Returns a deal or nil:
--   { sellTo = "auction" | "vendor", price, sellFor (each, after any cut),
--     profit, roi, discount, buyUpTo, confidence = "high" | "medium" }
function Flips.Judge(m)
	local price = m.price
	if not price or price <= 0 then return nil end

	if m.vendorSell and m.vendorSell > price then
		local profit = m.vendorSell - price
		return { sellTo = "vendor", price = price, sellFor = m.vendorSell, profit = profit, roi = profit / price,
			discount = m.normal and 1 - price / m.normal or nil, buyUpTo = m.vendorSell - 1, confidence = "high" }
	end

	local normal = m.normal
	if not normal or normal <= 0 or (m.normalDays or 0) < Flips.MIN_NORMAL_DAYS then return nil end
	if (m.listedDays or 0) < Flips.MIN_LISTED_DAYS or (m.available or 0) < Flips.MIN_AVAILABLE then return nil end
	local discount = 1 - price / normal
	if discount < Flips.MIN_DISCOUNT then return nil end
	local sellFor = normal * (1 - Flips.AH_CUT)
	local profit = sellFor - price
	if profit <= 0 then return nil end
	local trades = m.listedDays >= Flips.SPAN - 2 and m.available >= 10
	return {
		sellTo = "auction", price = price, sellFor = sellFor, profit = profit, roi = profit / price,
		discount = discount, buyUpTo = math.floor(sellFor / (1 + Flips.MIN_RETURN)),
		confidence = trades and "high" or "medium",
	}
end
