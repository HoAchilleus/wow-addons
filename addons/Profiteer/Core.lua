-- Entry point: saved variables, game events and the /pf command.
local ADDON, ns = ...
local Store, History, Vendor, Seen, Prices, Recipes, Format, AuctionatorSource =
	ns.Store, ns.History, ns.Vendor, ns.Seen, ns.Prices, ns.Recipes, ns.Format, ns.AuctionatorSource

local Core = {}
ns.Core = Core

local SYNC_DELAY_LOGIN = 10      -- seconds: give Auctionator time to load its database
local SYNC_DELAY_AH_CLOSED = 3   -- seconds: Auctionator finishes processing a scan
local NORMAL_SPAN = 7            -- days the "normal" price is taken over

local function say(msg)
	print("|cff33cc99Profiteer|r: " .. msg)
end

-- Every item worth tracking: recipe outputs, reagents and recipe items.
local function trackedItems()
	local list = {}
	for item in pairs(ns.Data.Items) do list[#list + 1] = item end
	table.sort(list)
	return list
end

-- Copies Auctionator's daily prices into our history, and notes recipes
-- whose recipe item has been on the auction house.
function Core.Sync()
	if not AuctionatorSource.Available() then return nil end
	Store.MoveBlankRealmKeys()
	local today = Store.Today()
	local history = Store.History()
	local changed = History.Merge(history, trackedItems(), AuctionatorSource.History)
	History.Prune(history, today - Store.Setting("historyDays"))
	local newRecipes = Seen.FromRecipeItems("auction", today, function(item)
		return AuctionatorSource.Price(item) ~= nil
	end)
	ns.Browser.DataChanged()
	return changed, newRecipes
end

local function onMerchant()
	local items = Vendor.ScanMerchant(ProfiteerDB.vendor, time())
	local today = Store.Today()
	for _, item in ipairs(items) do
		local recipe = Recipes.ByRecipeItem(item)
		if recipe then Seen.Mark(recipe.spell, "vendor", today) end
	end
end

-- Profession windows fire several updates in a row, and which recipes are
-- learned only arrives with a later one, so read once the updates stop: each
-- update starts a short wait, and only the last wait reads.
local PROFESSION_SETTLE = 0.3   -- seconds
local professionUpdates = 0
local function onProfession()
	professionUpdates = professionUpdates + 1
	local update = professionUpdates
	C_Timer.After(PROFESSION_SETTLE, function()
		if update == professionUpdates then Seen.ScanProfession(Store.Today()) end
	end)
end

---------------------------------------------------------------------------
-- /pf
---------------------------------------------------------------------------

local function countSeen()
	local total, by = 0, {}
	for spell, recipe in pairs(ProfiteerDB.recipes) do
		if Seen.IsSeen(spell) then
			total = total + 1
			for how in pairs(recipe.seen) do by[how] = (by[how] or 0) + 1 end
		end
	end
	return total, by
end

function Core.Status()
	local recipes = #Recipes.All()
	say(string.format("%d recipes in the data (build %s).", recipes, ns.Data.BUILD))
	if not AuctionatorSource.Available() then
		say("Auctionator isn't loaded, so there are no auction prices.")
	else
		local priced = 0
		for item in pairs(ns.Data.Items) do
			if AuctionatorSource.Price(item) then priced = priced + 1 end
		end
		say(string.format("Auctionator prices %d of the %d tracked items.", priced, #trackedItems()))
	end
	local items, days, first = 0, 0, nil
	for _, itemDays in pairs(Store.History()) do
		items = items + 1
		for day in pairs(itemDays) do
			days = days + 1
			first = (not first or day < first) and day or first
		end
	end
	say(string.format("History: %d items, %d item-days%s.", items, days,
		first and string.format(", the oldest %d days ago", Store.Today() - first) or ""))
	local vendor = 0
	for _ in pairs(ProfiteerDB.vendor) do vendor = vendor + 1 end
	say(string.format("Vendor prices learned from merchants: %d.", vendor))
	local seen, by = countSeen()
	local parts = {}
	for _, how in ipairs({ "profession", "trainer", "auction", "vendor" }) do
		if by[how] then parts[#parts + 1] = how .. " " .. by[how] end
	end
	say(string.format("Recipes seen in the game: %d%s.", seen,
		#parts > 0 and " (" .. table.concat(parts, ", ") .. ")" or ""))
	local known = 0
	for _ in pairs(Store.Character().known) do known = known + 1 end
	say(string.format("Recipes this character knows: %d.", known))
end

local function professionMatching(text)
	if not text then return nil end
	for id, name in pairs(ns.Data.Professions) do
		if name:lower():find(text, 1, true) then return id, name end
	end
	return false
end

-- /pf top [n] [all|seen|known] [profession]
function Core.Top(args)
	local n, scope, prof = 10, "seen", nil
	for word in args:gmatch("%S+") do
		if tonumber(word) then n = tonumber(word)
		elseif word == "all" or word == "seen" or word == "known" then scope = word
		else prof = word:lower() end
	end
	local profession, profName = professionMatching(prof)
	if profession == false then
		say("No profession matches \"" .. prof .. "\".")
		return
	end
	if not AuctionatorSource.Available() then
		say("Auctionator isn't loaded, so there are no auction prices to rank by.")
		return
	end
	local calc = Prices.NewCalculator({ reagentRecipes = scope == "all" and "all" or scope })
	local results = Prices.Rank(calc, function(recipe)
		if profession and recipe.profession ~= profession then return false end
		if scope == "seen" then return Seen.IsSeen(recipe.spell) end
		if scope == "known" then return Seen.KnownByAnyone(recipe.spell) end
		return true
	end)
	if #results == 0 then
		if scope == "seen" then
			say("No recipes seen in the game yet. Open your professions, a trainer or the auction house, "
				.. "or use /pf top all.")
		else
			say("No recipes match.")
		end
		return
	end
	say(string.format("Top %d by profit per craft (%s recipes%s):", math.min(n, #results), scope,
		profName and ", " .. profName or ""))
	for i = 1, math.min(n, #results) do
		local r = results[i]
		if not r.profit then break end
		local item = Recipes.Item(r.recipe.item)
		say(string.format("%d. %s (%s): %s, %s margin. Costs %s, sells for %s%s.", i,
			item and item.name or ("item " .. r.recipe.item), Recipes.ProfessionName(r.recipe.profession) or "?",
			Format.Money(r.profit), Format.Percent(r.margin), Format.Money(r.cost), Format.Money(r.value),
			r.sellTo == "vendor" and " at a vendor" or ""))
	end
end

-- /pf history <item ID>
function Core.ShowHistory(args)
	local item = tonumber(args:match("item:(%d+)") or args:match("(%d+)"))
	if not item then
		say("Usage: /pf history <item ID or link>")
		return
	end
	local days = History.Get(Store.History(), item)
	if #days == 0 then
		say("No history for item " .. item .. ".")
		return
	end
	local today = Store.Today()
	for i = math.max(1, #days - 13), #days do
		local d = days[i]
		say(string.format("%d days ago: low %s, high %s%s", today - d.day, Format.Money(d.low), Format.Money(d.high),
			d.available and (", " .. d.available .. " listed") or ""))
	end
	local normal, count = History.Normal(Store.History(), item, today, NORMAL_SPAN)
	if normal then say(string.format("Normal (median of %d days): %s", count, Format.Money(normal))) end
end

-- /pf ledger [days]: what your trading made over the last few days.
function Core.LedgerSummary(args)
	local days = tonumber(args:match("(%d+)")) or 7
	local s = ns.Ledger.Summary(time() - days * 86400)
	say(string.format("The last %d days: %d sales for %s, %d crafts, %s spent buying, farmed mats worth %s.",
		days, s.sales, Format.Money(s.sold), s.crafts, Format.Money(s.bought), Format.Money(s.farmed)))
	if s.sales == 0 then
		say("No sales recorded yet. Sales are recorded as you collect their gold from the mailbox.")
		return
	end
	say(string.format("Cash profit %s (farmed mats free); craft profit %s (farmed mats at their AH value).",
		Format.Money(s.cashProfit), Format.Money(s.craftProfit)))
	if s.estimated > 0 then
		say(string.format("%d sales include items from before Profiteer was recording, costed at today's AH price.",
			s.estimated))
	end
	local items = {}
	for item, totals in pairs(s.byItem) do items[#items + 1] = { item = item, totals = totals } end
	table.sort(items, function(a, b) return a.totals.cashProfit > b.totals.cashProfit end)
	for i = 1, math.min(5, #items) do
		local entry, info = items[i], Recipes.Item(items[i].item)
		say(string.format("  %s: %d sold for %s, cash profit %s, craft profit %s",
			info and info.name or ("item " .. entry.item), entry.totals.n, Format.Money(entry.totals.sold),
			Format.Money(entry.totals.cashProfit), Format.Money(entry.totals.craftProfit)))
	end
end

local function onSlash(msg)
	local command, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	command = command:lower()
	if command == "" or command == "show" then
		ns.Browser.Toggle()
	elseif command == "top" then
		Core.Top(rest)
	elseif command == "status" then
		Core.Status()
	elseif command == "sync" then
		local changed, newRecipes = Core.Sync()
		if changed then
			say(string.format("Copied %d item-days from Auctionator; %d recipes newly seen.", changed, newRecipes))
		else
			say("Auctionator isn't loaded.")
		end
	elseif command == "history" then
		Core.ShowHistory(rest)
	elseif command == "ledger" then
		Core.LedgerSummary(rest)
	elseif command == "minimap" then
		if ns.MinimapButton.Toggle() then
			say("Minimap button shown.")
		else
			say("Minimap button hidden. /pf minimap brings it back.")
		end
	elseif command == "scan" then
		local listed, learned = Seen.ScanProfession(Store.Today())
		if listed == 0 then
			say("Open a profession window first.")
		else
			say(string.format("This profession window lists %d recipes; %d of them are learned.", listed, learned))
		end
	else
		say("/pf - open the profit browser (also in the addon menu by the minimap)")
		say("/pf top [n] [all|seen|known] [profession] - most profitable crafts, in chat")
		say("/pf history <item> - daily auction prices")
		say("/pf ledger [days] - what your trading made (default: the last 7 days)")
		say("/pf status - what Profiteer knows so far")
		say("/pf sync - copy Auctionator's latest prices now")
		say("/pf scan - read the open profession window again")
		say("/pf minimap - hide or show the minimap button")
	end
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local handlers = {
	ADDON_LOADED = function(name)
		if name == ADDON then
			Store.Init()
			ns.Trades.Init()
		end
	end,
	PLAYER_LOGIN = function()
		ns.MinimapButton.Update()
		ns.Trades.RecordGold()
		C_Timer.After(SYNC_DELAY_LOGIN, Core.Sync)
	end,
	AUCTION_HOUSE_CLOSED = function()
		C_Timer.After(SYNC_DELAY_AH_CLOSED, Core.Sync)
	end,
	MERCHANT_SHOW = onMerchant,
	MERCHANT_UPDATE = onMerchant,
	TRAINER_SHOW = function() Seen.ScanTrainer(Store.Today()) end,
	TRAINER_UPDATE = function() Seen.ScanTrainer(Store.Today()) end,
	TRADE_SKILL_SHOW = onProfession,
	TRADE_SKILL_LIST_UPDATE = onProfession,
	TRADE_SKILL_DATA_SOURCE_CHANGED = onProfession,
	NEW_RECIPE_LEARNED = onProfession,
}

-- The ledger's events too; where both listen to one, both run.
for event, handler in pairs(ns.Trades.events) do
	local existing = handlers[event]
	handlers[event] = existing and function(...)
		existing(...)
		handler(...)
	end or handler
end

local frame = CreateFrame("Frame")
for event in pairs(handlers) do frame:RegisterEvent(event) end
frame:SetScript("OnEvent", function(_, event, ...) handlers[event](...) end)

SLASH_PROFITEER1 = "/pf"
SLASH_PROFITEER2 = "/profiteer"
SlashCmdList.PROFITEER = onSlash
