-- Finds flips on the auction house: every item Auctionator saw listed today,
-- judged by Model/Flips.lua against its normal price and how it trades.
--
-- That's thousands of items, so it's worked out a batch a frame in the
-- background after each price sync and full scan (like the sell-timing
-- patterns), and the Flips tab shows progress until it's done.
local _, ns = ...
local Flips, History, Store, Recipes, Timing, Events, AuctionatorSource, Ledger =
	ns.Flips, ns.History, ns.Store, ns.Recipes, ns.Timing, ns.Events, ns.AuctionatorSource, ns.Ledger

local Flipping = {}
ns.Flipping = Flipping

Flipping.BATCH = 50
Flipping.NORMAL_SPAN = 7
Flipping.SHOPPING_LIST = "Profiteer flips"

local deals, progress = nil, nil
local generation = 0

-- An item's name and quality, for items the recipe data doesn't know too.
function Flipping.ItemName(item)
	local info = Recipes.Item(item)
	if info then return info.name, info.quality end
	local name = C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(item)
	local quality = C_Item and C_Item.GetItemQualityByID and C_Item.GetItemQualityByID(item)
	return name or ("item " .. item), quality or 1
end

local function vendorSell(item)
	local info = Recipes.Item(item)
	if info then return info.vendorSell end
	if C_Item and C_Item.GetItemInfo then
		local price = select(11, C_Item.GetItemInfo(item))
		if price and price > 0 then return price end
	end
	return nil
end

-- When an item usually sells best, from the sell-timing patterns: "Thu",
-- "Fri evening", or nil.
local function sellWhen(item)
	local slot, _, level = Timing.Best(ns.MarketTiming.Patterns(item))
	return slot and Timing.WhenText(slot, level)
end

-- One item: a deal (with what the Flips tab shows) or nil.
function Flipping.Judge(item, today, history)
	local price = AuctionatorSource.Price(item)
	if not price or AuctionatorSource.Age(item) ~= 0 then return nil end   -- only listings seen today
	local normal, normalDays = History.Normal(history, item, today, Flipping.NORMAL_SPAN)
	local stats = History.Stats(history, item, today, Flips.SPAN)
	local deal = Flips.Judge({
		price = price, normal = normal, normalDays = normalDays, listedDays = stats.days,
		available = stats.available, vendorSell = vendorSell(item),
	})
	if not deal then return nil end
	deal.item = item
	deal.name, deal.quality = Flipping.ItemName(item)
	deal.normal, deal.days, deal.available = normal, stats.days, stats.available
	deal.when = deal.sellTo == "vendor" and "vendor" or ("AH" .. (sellWhen(item) and (", " .. sellWhen(item)) or ""))
	return deal
end

function Flipping.Forget()
	deals, progress = nil, nil
	generation = generation + 1
end

-- Works out the deals in the background. Safe to call again: one run at a time.
function Flipping.Prepare()
	if deals or progress then return end
	local mine = generation
	local items = AuctionatorSource.Items()
	local found, from, today, history = {}, 1, Store.Today(), Store.History()
	progress = { done = 0, total = #items }
	local function step()
		if generation ~= mine then return end   -- the data changed: a newer run takes over
		for i = from, math.min(from + Flipping.BATCH - 1, #items) do
			local deal = Flipping.Judge(items[i], today, history)
			if deal then found[#found + 1] = deal end
		end
		from = from + Flipping.BATCH
		progress.done = math.min(from - 1, #items)
		if from > #items then
			deals, progress = found, nil
			Events.Fire(Events.DEALS_UPDATED)
		else
			C_Timer.After(0, step)
		end
	end
	C_Timer.After(0, step)
end

-- The deals, or nil while they're being worked out (starting it if need be).
function Flipping.Deals()
	if not deals then Flipping.Prepare() end
	return deals
end

-- How far along working out the deals is: done, total; nil when not under way.
function Flipping.Progress()
	if not progress then return nil end
	return progress.done, progress.total
end

-- How your past flips of an item went: sales of ones you'd bought on the AH.
-- Returns sold, profit (cash), or 0, 0.
function Flipping.YourFlips(item)
	local sold, profit = 0, 0
	for _, e in ipairs(Ledger.DB().events) do
		if (e.kind == "sell_ah" or e.kind == "sell_vendor") and e.item == item and e.from and e.from.auction then
			local share = e.from.auction / e.n
			sold = sold + e.from.auction
			profit = profit + (Ledger.Profit(e)) * share
		end
	end
	return sold, profit
end

-- Sends deals to Auctionator as a shopping list, each with its "buy up to"
-- price. Returns how many were sent, or nil without Auctionator.
function Flipping.SendToAuctionator(list)
	local items, seen = {}, {}
	for _, deal in ipairs(list) do
		if not seen[deal.name] then
			seen[deal.name] = true
			items[#items + 1] = { name = deal.name, maxPrice = deal.buyUpTo }
		end
	end
	if not AuctionatorSource.CreateShoppingList(Flipping.SHOPPING_LIST, items) then return nil end
	return #items
end

Events.On(Events.PRICES_UPDATED, function()
	Flipping.Forget()
	Flipping.Prepare()
end)
