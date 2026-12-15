-- Copies Auctionator's daily prices into Profiteer's own history, and notes
-- recipes whose recipe item has been on the auction house: shortly after
-- login, and after you close the auction house (and with /pf sync).
--
-- Thousands of items, so it runs in the background (Core/Batches.lua), and
-- only copies what's new: a past day in Auctionator's history doesn't change,
-- so after an item's first full copy, a sync reads only the days since the
-- last one. Days older than the history setting go once a day.
--
-- ProfiteerDB.realms[auction house].synced = { day, pruned }
local _, ns = ...
local Store, History, Seen, AuctionatorSource, Events, Batches =
	ns.Store, ns.History, ns.Seen, ns.AuctionatorSource, ns.Events, ns.Batches

local Sync = {}
ns.Sync = Sync

local DELAY_LOGIN = 10       -- seconds: give Auctionator time to load its database
local DELAY_AH_CLOSED = 3    -- seconds: Auctionator finishes processing a scan

local function state()
	local realm = ProfiteerDB.realms[Store.RealmKey()] or {}
	ProfiteerDB.realms[Store.RealmKey()] = realm
	realm.synced = realm.synced or {}
	return realm.synced
end

-- Every item worth a price history: everything Auctionator has prices for
-- (for sell timing and flipping), and the recipe data's items.
function Sync.TrackedItems()
	local seen, list = {}, {}
	for item in pairs(ns.Data.Items) do seen[item] = true end
	for _, item in ipairs(AuctionatorSource.Items()) do seen[item] = true end
	for item in pairs(seen) do list[#list + 1] = item end
	return list
end

-- Starts a sync in the background. `done(copied, newRecipes)` is called when
-- it finishes, with the item-days copied and recipes newly seen. Returns
-- false without Auctionator. A sync started while one runs replaces it.
function Sync.Run(done)
	if not AuctionatorSource.Available() then return false end
	Store.MoveBlankRealmKeys()
	AuctionatorSource.Refresh()
	local today, history, synced = Store.Today(), Store.History(), state()
	-- Re-read the day of the last sync: Auctionator may have scanned since.
	local from = synced.day and math.min(synced.day, today)
	local prune = synced.pruned ~= today
	local firstDay = today - Store.Setting("historyDays")

	local items = Sync.TrackedItems()
	if prune then
		local tracked = {}
		for _, item in ipairs(items) do tracked[item] = true end
		for item in pairs(history) do
			if not tracked[item] then items[#items + 1] = item end
		end
	end

	local copied = 0
	Batches.Run("sync", items, function(item)
		-- An item new to the history gets everything Auctionator has.
		local since = history[item] and from or nil
		copied = copied + History.MergeItem(history, item, AuctionatorSource.Days(item, since, today + 1))
		if prune then History.PruneItem(history, item, firstDay) end
	end, function()
		synced.day = today
		if prune then synced.pruned = today end
		local newRecipes = Seen.FromRecipeItems("auction", today, function(item)
			return AuctionatorSource.Price(item) ~= nil
		end)
		Events.Fire(Events.PRICES_UPDATED)
		if done then done(copied, newRecipes) end
	end)
	return true
end

Events.On("PLAYER_LOGIN", function() C_Timer.After(DELAY_LOGIN, function() Sync.Run() end) end)
-- Prices change as you search: advice keeps up without waiting for the sync.
Events.On("AUCTION_HOUSE_SHOW", function()
	AuctionatorSource.OnPriceChange(function() Events.Fire(Events.AH_PRICE_CHANGED) end)
end)
Events.On("AUCTION_HOUSE_CLOSED", function() C_Timer.After(DELAY_AH_CLOSED, function() Sync.Run() end) end)
