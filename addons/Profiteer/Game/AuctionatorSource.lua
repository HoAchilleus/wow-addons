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

-- Every plain item Auctionator has prices for (not gear with random suffixes,
-- which it keeps per suffix), from its database object; {} when that can't
-- be read.
function AuctionatorSource.Items()
	local db = Auctionator and Auctionator.Database and Auctionator.Database.db
	local items = {}
	if type(db) ~= "table" then return items end
	for key in pairs(db) do
		local item = type(key) == "string" and key:match("^(%d+)$")
		if item then items[#items + 1] = tonumber(item) end
	end
	return items
end

-- Calls `callback` when Auctionator finishes a full scan of the auction
-- house. Partial searches don't count: they'd leave most prices stale. Falls
-- back to Auctionator's public update callback if its internals change.
function AuctionatorSource.OnFullScan(callback)
	local bus = Auctionator and Auctionator.EventBus
	local fullScan = Auctionator and Auctionator.FullScan and Auctionator.FullScan.Events
	if bus and bus.Register and fullScan and fullScan.ScanComplete then
		bus:Register({ ReceiveEvent = function() callback() end }, { fullScan.ScanComplete })
		return true
	end
	local v1 = api()
	if v1 and v1.RegisterForDBUpdate then
		v1.RegisterForDBUpdate(CALLER, callback)
		return true
	end
	return false
end

-- Makes (or replaces) an Auctionator shopping list of exact item names, each
-- with a most to pay: `items` = { { name, maxPrice (copper) }, ... }. At the
-- AH, Auctionator starts searching it. Returns false without Auctionator.
function AuctionatorSource.CreateShoppingList(listName, items)
	local v1 = api()
	if not (v1 and v1.CreateShoppingList and v1.ConvertToSearchString) then return false end
	local searches = {}
	for _, entry in ipairs(items) do
		searches[#searches + 1] = v1.ConvertToSearchString(CALLER, {
			searchString = entry.name, isExact = true, maxPrice = entry.maxPrice,
		})
	end
	v1.CreateShoppingList(CALLER, listName, searches)
	return true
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
