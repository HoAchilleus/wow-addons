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
-- be read. Tens of thousands of records to look through, so the list is kept
-- until AuctionatorSource.Refresh (each sync): don't change it.
local itemList
function AuctionatorSource.Items()
	if itemList then return itemList end
	local db = Auctionator and Auctionator.Database and Auctionator.Database.db
	local items = {}
	if type(db) ~= "table" then return items end
	for key in pairs(db) do
		local item = tonumber(key)   -- nil for "gr:..." (suffixed gear) and the like
		if item and item > 0 and item % 1 == 0 then items[#items + 1] = item end
	end
	itemList = items
	return items
end

-- Looks for items Auctionator has newly seen, next time they're asked for.
function AuctionatorSource.Refresh()
	itemList = nil
end

-- Calls `callback` when Auctionator finishes a full scan of the auction
-- house. Partial searches don't count: they'd leave most prices stale. Falls
-- back to Auctionator's public update callback if its internals change.
function AuctionatorSource.OnFullScan(callback)
	local bus = Auctionator and Auctionator.EventBus
	local fullScan = Auctionator and Auctionator.FullScan and Auctionator.FullScan.Events
	if bus and bus.Register and fullScan and fullScan.ScanComplete then
		bus:Register({ ReceiveEvent = function()
			AuctionatorSource.Refresh()
			callback()
		end }, { fullScan.ScanComplete })
		return true
	end
	local v1 = api()
	if v1 and v1.RegisterForDBUpdate then
		v1.RegisterForDBUpdate(CALLER, function()
			AuctionatorSource.Refresh()
			callback()
		end)
		return true
	end
	return false
end

-- Calls `callback` shortly after Auctionator changes any price, which every
-- search and sale it looks up does: once for a burst of them. Returns false
-- if its database isn't there (yet). Asking again for the same database does
-- nothing, so it can be asked each time the AH opens.
local PRICE_DELAY = 0.5   -- seconds
local watched
function AuctionatorSource.OnPriceChange(callback)
	local db = Auctionator and Auctionator.Database
	if type(db) ~= "table" or type(db.SetPrice) ~= "function" then return false end
	if watched == db then return true end
	watched = db
	local waiting = false
	hooksecurefunc(db, "SetPrice", function()
		if waiting then return end
		waiting = true
		C_Timer.After(PRICE_DELAY, function()
			waiting = false
			callback()
		end)
	end)
	return true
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

-- Auctionator's own record of an item: { h = { [day] = highest low },
-- l = lowest low (only when below h), a = most listed }, keyed by the day
-- as text. Nil if it has none, false if its database isn't shaped like that.
local function record(item)
	local db = Auctionator and Auctionator.Database and Auctionator.Database.db
	if type(db) ~= "table" then return false end
	local entry = db[tostring(item)]
	if entry == nil then return nil end
	if type(entry) ~= "table" or type(entry.h) ~= "table" then return false end
	return entry
end

local function dayOf(entry, key)
	local high = entry.h[key]
	local day = tonumber(key)
	if type(high) ~= "number" or not day then return nil end
	local low = type(entry.l) == "table" and entry.l[key] or high
	return { day = day, low = low, high = high, available = type(entry.a) == "table" and entry.a[key] or nil }
end

-- An item's days from `fromDay` to `toDay` (all of them when `fromDay` is
-- nil) as { day, low, high, available }, or nil when they can't be read.
-- Read straight from Auctionator's record, which is cheap; through
-- AuctionatorSource.History if that isn't shaped as expected.
function AuctionatorSource.Days(item, fromDay, toDay)
	local entry = record(item)
	if entry == nil then return {} end
	if entry == false then
		local all = AuctionatorSource.History(item)
		if not all or not fromDay then return all end
		local days = {}
		for _, d in ipairs(all) do
			if d.day >= fromDay and d.day <= toDay then days[#days + 1] = d end
		end
		return days
	end
	local days = {}
	if fromDay then
		for day = fromDay, toDay do
			days[#days + 1] = dayOf(entry, tostring(day)) or dayOf(entry, day)
		end
	else
		for key in pairs(entry.h) do days[#days + 1] = dayOf(entry, key) end
	end
	return days
end

-- Whether Auctionator saw an item listed on `today`. A lookup in its record
-- (asking its API for the age sorts the item's whole history).
function AuctionatorSource.SeenOn(item, today)
	local entry = record(item)
	if entry == nil then return false end
	if entry == false then return AuctionatorSource.Age(item) == 0 end
	return entry.h[tostring(today)] ~= nil or entry.h[today] ~= nil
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
