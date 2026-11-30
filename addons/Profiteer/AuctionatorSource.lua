-- Auction prices from Auctionator, which does the scanning.
--
-- Current prices use Auctionator's public API. Its daily history has no public
-- API, so that is read from its database object, carefully: if Auctionator
-- changes shape, history just stops coming in (and `/pf status` says so)
-- instead of raising errors.
local _, ns = ...

local AuctionatorSource = {}
ns.AuctionatorSource = AuctionatorSource

local CALLER = "Profiteer"

local function api()
	return Auctionator and Auctionator.API and Auctionator.API.v1
end

function AuctionatorSource.Available()
	return api() ~= nil and Auctionator.Database ~= nil
end

-- The latest minimum buyout for one of an item, or nil.
function AuctionatorSource.Price(item)
	local v1 = api()
	if not v1 or not v1.GetAuctionPriceByItemID then return nil end
	local ok, price = pcall(v1.GetAuctionPriceByItemID, CALLER, item)
	if ok and type(price) == "number" and price > 0 then return price end
	return nil
end

-- Days since Auctionator last saw the item listed, or nil.
function AuctionatorSource.Age(item)
	local v1 = api()
	if not v1 or not v1.GetAuctionAgeByItemID then return nil end
	local ok, age = pcall(v1.GetAuctionAgeByItemID, CALLER, item)
	return ok and age or nil
end

-- An item's daily history as { day, low, high, available }, or nil when
-- Auctionator's history can't be read.
function AuctionatorSource.History(item)
	local db = Auctionator and Auctionator.Database
	if not db or type(db.GetPriceHistory) ~= "function" then return nil end
	local ok, entries = pcall(db.GetPriceHistory, db, tostring(item))
	if not ok or type(entries) ~= "table" then return nil end
	local days = {}
	for _, e in ipairs(entries) do
		local day = tonumber(e.rawDay)
		if day and type(e.minSeen) == "number" and type(e.maxSeen) == "number" then
			days[#days + 1] = { day = day, low = e.minSeen, high = e.maxSeen, available = e.available }
		end
	end
	return days
end
