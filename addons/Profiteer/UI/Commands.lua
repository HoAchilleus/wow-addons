-- The /pf (/profiteer) chat commands.
local _, ns = ...
local Store, History, Seen, Prices, Recipes, Format, AuctionatorSource, Sync, LedgerView =
	ns.Store, ns.History, ns.Seen, ns.Prices, ns.Recipes, ns.Format, ns.AuctionatorSource, ns.Sync, ns.LedgerView

local Commands = {}
ns.Commands = Commands

local NORMAL_SPAN = 7   -- days the "normal" price is taken over

local function say(msg)
	print("|cff33cc99Profiteer|r: " .. msg)
end

local function count(tbl)
	local n = 0
	for _ in pairs(tbl) do n = n + 1 end
	return n
end

-- /pf status: what Profiteer has collected so far.
function Commands.status()
	say(string.format("%d recipes in the data (build %s).", #Recipes.All(), ns.Data.BUILD))
	if AuctionatorSource.Available() then
		local priced = 0
		for item in pairs(ns.Data.Items) do
			if AuctionatorSource.Price(item) then priced = priced + 1 end
		end
		say(string.format("Auctionator prices %d of the %d tracked items.", priced, count(ns.Data.Items)))
	else
		say("Auctionator isn't loaded, so there are no auction prices.")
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
	say(string.format("Vendor prices learned from merchants: %d.", count(ProfiteerDB.vendor)))
	local seen, by = 0, {}
	for spell, recipe in pairs(ProfiteerDB.recipes) do
		if Seen.IsSeen(spell) then
			seen = seen + 1
			for how in pairs(recipe.seen) do by[how] = (by[how] or 0) + 1 end
		end
	end
	local parts = {}
	for _, how in ipairs({ "profession", "trainer", "auction", "vendor" }) do
		if by[how] then parts[#parts + 1] = how .. " " .. by[how] end
	end
	say(string.format("Recipes seen in the game: %d%s.", seen,
		#parts > 0 and " (" .. table.concat(parts, ", ") .. ")" or ""))
	say(string.format("Recipes this character knows: %d.", count(Store.Character().known)))
end

local function professionMatching(text)
	if not text then return nil end
	for id, name in pairs(ns.Data.Professions) do
		if name:lower():find(text, 1, true) then return id, name end
	end
	return false
end

-- /pf top [n] [all|seen|known] [profession]: the most profitable crafts.
function Commands.top(args)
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
	local calc = Prices.NewCalculator({ reagentRecipes = scope })
	local results = Prices.Rank(calc, function(recipe)
		if profession and recipe.profession ~= profession then return false end
		if scope == "seen" then return Seen.IsSeen(recipe.spell) end
		if scope == "known" then return Seen.KnownByAnyone(recipe.spell) end
		return true
	end)
	if #results == 0 then
		say(scope == "seen" and "No recipes seen in the game yet. Open your professions, a trainer or the auction "
			.. "house, or use /pf top all." or "No recipes match.")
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

-- /pf history <item ID or link>: the last two weeks of daily prices.
function Commands.history(args)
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
	local normal, n = History.Normal(Store.History(), item, today, NORMAL_SPAN)
	if normal then say(string.format("Normal (median of %d days): %s", n, Format.Money(normal))) end
end

-- /pf ledger [days]: the Ledger tab's summary, in chat.
function Commands.ledger(args)
	local days = args:match("(%d+)") or "7"
	local lines = LedgerView.Summary({ period = days }):Text()
	lines[1] = "The last " .. days .. " days"
	for _, line in ipairs(lines) do say(line) end
end

function Commands.sync()
	local started = Sync.Run(function(copied, newRecipes)
		say(string.format("Copied %d item-days from Auctionator; %d recipes newly seen.", copied, newRecipes))
	end)
	say(started and "Syncing with Auctionator..." or "Auctionator isn't loaded.")
end

function Commands.scan()
	local listed, learned = Seen.ScanProfession(Store.Today())
	if listed == 0 then
		say("Open a profession window first.")
	else
		say(string.format("This profession window lists %d recipes; %d of them are learned.", listed, learned))
	end
end

function Commands.minimap()
	if ns.MinimapButton.Toggle() then
		say("Minimap button shown.")
	else
		say("Minimap button hidden. /pf minimap brings it back.")
	end
end

function Commands.tooltip()
	if ns.Tooltip.Toggle() then
		say("Advice on item tooltips: on.")
	else
		say("Advice on item tooltips: off. /pf tooltip turns it back on.")
	end
end

function Commands.tags()
	if ns.ProfessionTags.Toggle() then
		say("Profit in the profession window: on.")
	else
		say("Profit in the profession window: off. /pf tags turns it back on.")
	end
end

-- /pf vendor
function Commands.vendor()
	if ns.BagMarks.Toggle("vendor") then
		say("Marking what to vendor: on.")
	else
		say("Marking what to vendor: off. /pf vendor turns it back on.")
	end
end

-- /pf ahmark
function Commands.ahmark()
	if ns.BagMarks.Toggle("auction") then
		say("Marking what to sell on the AH: on.")
	else
		say("Marking what to sell on the AH: off. /pf ahmark turns it back on.")
	end
end

-- /pf minah [amount]: the lowest AH price worth listing at, below which the
-- tooltip advises a vendor (or a craft) instead.
function Commands.minah(args)
	local settings = Store.DB().settings
	if args ~= "" then
		local copper = Format.ParseMoney(args)
		if not copper then
			say("Give an amount, like /pf minah 10s or /pf minah 1g 50s (0 turns it off).")
			return
		end
		settings.minAuction = copper
	end
	if settings.minAuction > 0 then
		say(string.format("Items under %s aren't worth the AH: tooltips advise a vendor or a craft instead.",
			Format.Coins(Format.Money(settings.minAuction))))
	else
		say("Tooltips advise the AH whenever it pays most.")
	end
end

-- /pf keep [item | clear]: the items kept (no sell badge), or keep one (a
-- link or an ID) or stop keeping it, or stop keeping them all.
function Commands.keep(args)
	if args == "clear" then
		for _, item in ipairs(Store.Kept()) do Store.ToggleKept(item) end
		ns.BagMarks.Refresh()
		return say("Not keeping anything: every item can get a sell badge again.")
	end
	local item = tonumber(args:match("item:(%d+)") or args:match("^%d+$"))
	if item then return ns.BagMarks.ToggleKept(item) end
	local kept = Store.Kept()
	if #kept == 0 then
		return say("Not keeping anything. Alt+right-click an item in your bags to stop its sell badge showing.")
	end
	local names = {}
	for i, id in ipairs(kept) do names[i] = LedgerView.ItemName(id) end
	table.sort(names)
	say("Keeping (no sell badge): " .. table.concat(names, ", "))
	say("Alt+right-click one, or /pf keep <link>, to undo; /pf keep clear for all.")
end

-- /pf goldlog [n]: the last gold changes, and what each was put down to.
function Commands.goldlog(args)
	local log = ProfiteerDB.goldLog or {}
	local n = math.min(tonumber(args) or 15, #log)
	if n == 0 then return say("No gold changes recorded yet.") end
	say(string.format("The last %d gold changes:", n))
	for i = #log - n + 1, #log do
		local e = log[i]
		local why = e.windows ~= "" and (" [" .. e.windows .. "]") or ""
		say(string.format("%s %s %s %s%s", date("%d %b %H:%M", e.t), (e.who:gsub("%-.*", "")),
			Format.Money(e.delta), ns.Money.SourceText(e.source), why))
	end
end

-- /pf settings: Profiteer's page in the game's settings.
function Commands.settings()
	if not ns.Options.Open() then say("The game's settings window isn't available.") end
end

function Commands.show()
	ns.Browser.Toggle()
end

function Commands.help()
	say("/pf - open the profit browser (also the £ button by the minimap)")
	say("/pf top [n] [all|seen|known] [profession] - most profitable crafts, in chat")
	say("/pf history <item> - daily auction prices")
	say("/pf ledger [days] - what your trading made (default: the last 7 days)")
	say("/pf status - what Profiteer has collected so far")
	say("/pf sync - copy Auctionator's latest prices now")
	say("/pf scan - read the open profession window again")
	say("/pf minimap - hide or show the minimap button")
	say("/pf tooltip - turn advice on item tooltips off or on")
	say("/pf tags - turn profit in the profession window off or on")
	say("/pf vendor - turn the icon on what to sell, with a vendor open, off or on")
	say("/pf ahmark - the same for what to sell on the AH, while you're there")
	say("/pf keep [item | clear] - items kept (no sell icon); Alt+right-click one in your bags to keep it")
	say("/pf minah [amount] - the lowest AH price worth listing at (e.g. 10s; 0 for off)")
	say("/pf goldlog [n] - the last gold changes, and where each was put")
	say("/pf settings - Profiteer's settings (also in Options > AddOns)")
end

function Commands.Run(msg)
	local command, rest = (msg or ""):match("^%s*(%S*)%s*(.-)%s*$")
	command = command:lower()
	if command == "" then command = "show" end
	local handler = Commands[command]
	if type(handler) ~= "function" or command:match("^%u") then handler = Commands.help end
	handler(rest)
end

SLASH_PROFITEER1 = "/pf"
SLASH_PROFITEER2 = "/profiteer"
SlashCmdList.PROFITEER = Commands.Run
