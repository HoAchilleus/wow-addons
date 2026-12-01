-- Copies Auctionator's daily prices into Profiteer's own history, and notes
-- recipes whose recipe item has been on the auction house: shortly after
-- login, and after you close the auction house (and with /pf sync).
local _, ns = ...
local Store, History, Seen, AuctionatorSource, Events =
	ns.Store, ns.History, ns.Seen, ns.AuctionatorSource, ns.Events

local Sync = {}
ns.Sync = Sync

local DELAY_LOGIN = 10       -- seconds: give Auctionator time to load its database
local DELAY_AH_CLOSED = 3    -- seconds: Auctionator finishes processing a scan

-- Every item worth a price history: everything Auctionator has prices for
-- (for sell timing and flipping), and the recipe data's items.
function Sync.TrackedItems()
	local seen, list = {}, {}
	for item in pairs(ns.Data.Items) do seen[item] = true end
	for _, item in ipairs(AuctionatorSource.Items()) do seen[item] = true end
	for item in pairs(seen) do list[#list + 1] = item end
	table.sort(list)
	return list
end

-- Returns the item-days copied and recipes newly seen, or nil without Auctionator.
function Sync.Run()
	if not AuctionatorSource.Available() then return nil end
	Store.MoveBlankRealmKeys()
	local today = Store.Today()
	local history = Store.History()
	local changed = History.Merge(history, Sync.TrackedItems(), AuctionatorSource.History)
	History.Prune(history, today - Store.Setting("historyDays"))
	local newRecipes = Seen.FromRecipeItems("auction", today, function(item)
		return AuctionatorSource.Price(item) ~= nil
	end)
	Events.Fire(Events.PRICES_UPDATED)
	return changed, newRecipes
end

Events.On("PLAYER_LOGIN", function() C_Timer.After(DELAY_LOGIN, Sync.Run) end)
Events.On("AUCTION_HOUSE_CLOSED", function() C_Timer.After(DELAY_AH_CLOSED, Sync.Run) end)
