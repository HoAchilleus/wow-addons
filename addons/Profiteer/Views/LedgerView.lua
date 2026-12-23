-- What the browser's Ledger tab shows: transactions or totals per item over a
-- period, and the sheets for its details panel. No frames here.
local _, ns = ...

local LedgerView = {}
ns.LedgerView = LedgerView

local Ledger, Recipes, Format, Sheet = ns.Ledger, ns.Recipes, ns.Format, ns.Sheet

LedgerView.PERIODS = {
	{ key = "today", text = "Today" },
	{ key = "7", text = "Last 7 days" },
	{ key = "30", text = "Last 30 days" },
	{ key = "all", text = "All time" },
}

LedgerView.VIEWS = {
	{ key = "events", text = "Transactions" },
	{ key = "items", text = "By item" },
	{ key = "recipes", text = "By recipe" },
	{ key = "gold", text = "Gold by source" },
	{ key = "sessions", text = "Runs & sessions" },
	{ key = "activities", text = "By activity" },
	{ key = "hours", text = "Sales by hour" },
}

-- Which items to show: materials and crafted goods (the ones in the recipe
-- data), the rest of your loot, or both.
LedgerView.ITEMS = {
	{ key = "all", text = "All items" },
	{ key = "trade", text = "Mats & crafted goods" },
	{ key = "loot", text = "Other loot" },
	{ key = "flips", text = "Flips" },
}

LedgerView.KIND_TEXT = {
	buy_ah = "Bought on AH", buy_vendor = "Bought at vendor", farm = "Farmed", craft = "Crafted",
	sell_ah = "Sold on AH", sell_vendor = "Sold to vendor", expired = "Expired", cancelled = "Cancelled",
	learn = "Learned recipe", trade = "Player trade", use = "Used",
}

local function isSale(e) return e.kind == "sell_ah" or e.kind == "sell_vendor" end

-- Whether a transaction passes the Items filter. "flips" is buying on the
-- AH, and selling what was bought there.
local function shown(e, filter)
	if e.kind == "trade" then return filter == nil or filter == "all" end
	if filter == "trade" then return ns.Data.Items[e.item] ~= nil end
	if filter == "loot" then return ns.Data.Items[e.item] == nil end
	if filter == "flips" then
		return e.kind == "buy_ah" or (isSale(e) and e.from ~= nil and (e.from.auction or 0) > 0)
	end
	return true
end

-- The start of a period, as a time.
function LedgerView.Since(period, now)
	now = now or time()
	if period == "all" then return 0 end
	if period == "today" then
		local d = date("*t", now)
		return time({ year = d.year, month = d.month, day = d.day, hour = 0 })
	end
	return now - (tonumber(period) or 7) * 86400
end

function LedgerView.PeriodText(period)
	for _, p in ipairs(LedgerView.PERIODS) do
		if p.key == period then return p.text end
	end
	return period
end

-- An item's name, even one the recipe data doesn't know (a flip).
function LedgerView.ItemName(item)
	if item == Ledger.UNKNOWN then return "Unknown item", 0 end
	local info = Recipes.Item(item)
	if info then return info.name, info.quality end
	for name, id in pairs(Ledger.DB().names or {}) do
		if id == item then return name, 1 end
	end
	if C_Item and C_Item.GetItemNameByID then
		local name = C_Item.GetItemNameByID(item)
		if name then return name, 1 end
	end
	return "item " .. item, 1
end

-- What a transaction is listed as: its item, or who a trade was with.
local function eventName(e)
	if e.kind == "trade" then return e.partner or "Unknown player", 1 end
	return LedgerView.ItemName(e.item)
end

local function shortName(characterKey)
	return characterKey and (characterKey:gsub("%-[^%-]*$", "")) or "?"
end

local function matches(name, search)
	return not search or search == "" or name:lower():find(search:lower(), 1, true) ~= nil
end

-- One row per transaction in the period, newest first.
function LedgerView.Events(opts)
	local since = LedgerView.Since(opts.period or "7")
	local rows = {}
	for _, e in ipairs(Ledger.DB().events) do
		if e.t >= since and shown(e, opts.items) and (not opts.soldOnly or isSale(e)) then
			local name, quality = eventName(e)
			if matches(name, opts.search) then
				local cashProfit, craftProfit = Ledger.Profit(e)
				rows[#rows + 1] = {
					event = e, t = e.t, what = LedgerView.KIND_TEXT[e.kind] or e.kind, name = name, quality = quality,
					n = e.n, money = e.money ~= 0 and e.money or nil,
					cashProfit = cashProfit, craftProfit = craftProfit, who = shortName(e.who),
				}
			end
		end
	end
	return rows
end

-- One row per item traded in the period, with its totals.
function LedgerView.Items(opts)
	local since = LedgerView.Since(opts.period or "7")
	local byItem, rows = {}, {}
	for _, e in ipairs(Ledger.DB().events) do
		if e.t >= since and e.kind ~= "learn" and e.kind ~= "trade" and shown(e, opts.items) then
			local row = byItem[e.item]
			if not row then
				local name, quality = LedgerView.ItemName(e.item)
				row = { item = e.item, name = name, quality = quality, sold = 0, revenue = 0, cashProfit = 0,
					craftProfit = 0, bought = 0, spent = 0, farmed = 0, crafted = 0, returned = 0 }
				byItem[e.item] = row
			end
			if e.kind == "sell_ah" or e.kind == "sell_vendor" then
				local cashProfit, craftProfit = Ledger.Profit(e)
				row.sold, row.revenue = row.sold + e.n, row.revenue + e.money
				row.cashProfit, row.craftProfit = row.cashProfit + cashProfit, row.craftProfit + craftProfit
			elseif e.kind == "buy_ah" or e.kind == "buy_vendor" then
				row.bought, row.spent = row.bought + e.n, row.spent - e.money
			elseif e.kind == "farm" then
				row.farmed = row.farmed + e.n
			elseif e.kind == "craft" then
				row.crafted = row.crafted + e.n
			elseif e.kind == "expired" or e.kind == "cancelled" then
				row.returned = row.returned + e.n
			end
		end
	end
	for _, row in pairs(byItem) do
		if matches(row.name, opts.search) and (not opts.soldOnly or row.sold > 0) then rows[#rows + 1] = row end
	end
	return rows
end

-- One row per recipe you learned, crafted or sold the makings of in the
-- period: what learning it cost, and what its crafts sold for.
--   learn      what learning it cost you: the trainer's fee, what you paid
--              for the recipe item, or for one that dropped, what it would
--              have sold for on the AH as you learned it
--   learnCash  the gold actually spent on it (a drop: nothing)
--   recipeSold, recipeProfit
--              spare recipe items sold once you knew the recipe (another
--              drop, say), and their profit: they win back what learning cost
--   net        cash profit + recipe profit - learn: above zero, learning it
--              beat selling it.
function LedgerView.Recipes(opts)
	local since = LedgerView.Since(opts.period or "7")
	local bySpell, rows = {}, {}
	-- Recipes you learned at any time, so a spare's sale counts even when the
	-- learning was before the period.
	local learned = {}
	for _, e in ipairs(Ledger.DB().events) do
		if e.kind == "learn" and e.spell then learned[e.spell] = true end
	end
	local function known(spell)
		return learned[spell] or (ns.Seen ~= nil and ns.Seen.KnownByAnyone(spell))
	end
	local function row(spell)
		local r = bySpell[spell]
		if not r then
			local recipe = Recipes.Get(spell)
			if not recipe then return nil end
			local name, quality = LedgerView.ItemName(recipe.item)
			r = { spell = spell, recipe = recipe, name = name, quality = quality,
				profession = Recipes.ProfessionName(recipe.profession) or "?",
				crafts = 0, made = 0, sold = 0, revenue = 0, cashProfit = 0, craftProfit = 0,
				recipeSold = 0, recipeProfit = 0 }
			bySpell[spell] = r
		end
		return r
	end
	for _, e in ipairs(Ledger.DB().events) do
		if e.t >= since then
			if e.kind == "learn" and e.spell then
				local r = row(e.spell)
				if r then
					r.learn = (r.learn or 0) + (e.value or e.cash or 0)
					r.learnCash = (r.learnCash or 0) + (e.cash or 0)
					r.learnedFrom = e.src
				end
			elseif e.kind == "craft" and e.spell then
				local r = row(e.spell)
				if r then r.crafts, r.made = r.crafts + 1, r.made + e.n end
			elseif isSale(e) and not e.spells and Recipes.ByRecipeItem(e.item) then
				-- A spare recipe item sold: pays back the recipe if you know it.
				local spell = Recipes.ByRecipeItem(e.item).spell
				local r = known(spell) and row(spell)
				if r then
					r.recipeSold = r.recipeSold + e.n
					r.recipeProfit = r.recipeProfit + e.money - (e.cash or 0)
				end
			elseif isSale(e) and e.spells then
				for spell, part in pairs(e.spells) do
					local r = row(spell)
					if r then
						-- This recipe's share of the sale, for the items it made.
						local share = e.money * part.n / e.n
						r.sold, r.revenue = r.sold + part.n, r.revenue + share
						r.cashProfit = r.cashProfit + share - part.cash
						r.craftProfit = r.craftProfit + share - part.value
					end
				end
			end
		end
	end
	for _, r in pairs(bySpell) do
		r.net = r.cashProfit + r.recipeProfit - (r.learn or 0)
		if matches(r.name, opts.search) and (not opts.soldOnly or r.sold > 0) then rows[#rows + 1] = r end
	end
	return rows
end

-- The first day of a period, for the gold totals (kept by day).
function LedgerView.SinceDay(period)
	local since = LedgerView.Since(period or "7")
	if since == 0 then return 0 end
	return ns.Store.Today() - math.floor((time() - since) / 86400)
end

-- One row per source of gold gained or spent in the period:
-- { source, name, gained, spent, net }.
function LedgerView.GoldSources(opts)
	local totals = ns.Money.Totals(LedgerView.SinceDay(opts.period))
	local rows = {}
	for _, source in ipairs(ns.Money.SOURCES) do
		local t = totals[source.key]
		if t and matches(source.text, opts.search) then
			rows[#rows + 1] = { source = source.key, name = source.text, quality = 1,
				gained = t[1], spent = t[2], net = t[1] - t[2] }
		end
	end
	return rows
end

-- AH sales by the hour of the day they sold (from the sale mail, recorded
-- since 14 Dec 2026), one row per hour, all 24 so the quiet ones show too:
--   { hour, name ("18:00"), sales, sold (items), revenue, share (of revenue), items = { [item] = n } }
-- None when no sale in the period has its time. Until 23 Dec 2026, sales whose
-- time the game didn't give had the time they were collected: left out.
function LedgerView.Hours(opts)
	local since = LedgerView.Since(opts.period or "7")
	local rows, any, total = {}, false, 0
	for hour = 0, 23 do
		rows[hour + 1] = { hour = hour, name = string.format("%02d:00", hour), quality = 1,
			sales = 0, sold = 0, revenue = 0, items = {} }
	end
	for _, e in ipairs(Ledger.DB().events) do
		if e.kind == "sell_ah" and e.soldAt and e.soldAt < e.t and e.soldAt >= since and shown(e, opts.items)
			and matches(LedgerView.ItemName(e.item), opts.search) then
			local r = rows[tonumber(date("%H", e.soldAt)) + 1]
			r.sales, r.sold, r.revenue = r.sales + 1, r.sold + e.n, r.revenue + e.money
			r.items[e.item] = (r.items[e.item] or 0) + e.n
			any, total = true, total + e.money
		end
	end
	if not any then return {} end
	for _, r in ipairs(rows) do r.share = total > 0 and r.revenue / total or 0 end
	return rows
end

-- Gold on all your characters, as last seen on each.
function LedgerView.Gold()
	local total, count = 0, 0
	for _, char in pairs(ProfiteerDB.characters) do
		if char.money then total, count = total + char.money, count + 1 end
	end
	return total, count
end

local function money(copper)
	return Format.Money(copper or 0)
end

local function profitRow(sheet, label, copper, big)
	sheet:Row(label, money(copper), { tone = Sheet.Tone(copper), big = big })
end

-- The details panel with nothing picked: the period's totals, all time, and
-- the gold on your characters.
function LedgerView.Summary(opts)
	local period = opts.period or "7"
	local s = Ledger.Summary(LedgerView.Since(period))
	local sheet = Sheet.New(LedgerView.PeriodText(period))
	sheet:Subtitle(string.format("%d sales · %d crafts", s.sales, s.crafts))

	sheet:Header("Profit")
	profitRow(sheet, "Cash profit", s.cashProfit, true)
	profitRow(sheet, "Craft profit", s.craftProfit)
	sheet:Row("Sold for", money(s.sold))

	sheet:Header("Activity")
	sheet:Row("Spent buying", money(s.bought))
	sheet:Row("Farmed", money(s.farmed), { note = "value" })
	if s.learned > 0 then sheet:Row("Recipes learned", money(s.learnSpent), { note = tostring(s.learned) }) end
	if s.returned > 0 then sheet:Row("Unsold auctions", tostring(s.returned)) end

	if period ~= "all" then
		local all = Ledger.Summary(0)
		sheet:Header("All time")
		profitRow(sheet, "Cash profit", all.cashProfit)
		profitRow(sheet, "Craft profit", all.craftProfit)
	end
	-- Every gold change, trades or not: quests, loot, repairs, flights...
	local _, gained, spent = ns.Money.Totals(LedgerView.SinceDay(period))
	if gained > 0 or spent > 0 then
		sheet:Header("Gold, all sources")
		profitRow(sheet, "Net", gained - spent)
		sheet:Row("Gained", money(gained))
		sheet:Row("Spent", money(spent))
	end
	local gold, characters = LedgerView.Gold()
	if characters > 0 then
		sheet:Header("Account")
		sheet:Row("Gold", money(gold), { tone = "gold",
			note = characters .. (characters == 1 and " character" or " characters") })
	end

	if s.estimated > 0 then sheet:Note(s.estimated .. " sales partly costed at the AH price", "muted") end
	sheet:Note("Cash: farmed mats free. Craft: farmed mats at their value.", "muted")
	return sheet
end

local SOURCE_TEXT = { auction = "bought on AH", vendor = "bought at vendor", farmed = "farmed",
	craft = "crafted", unknown = "from before recording" }

-- The details panel for a picked recipe row (By recipe).
local function recipeDetails(row)
	local sheet = Sheet.New(row.name, row.quality)
	sheet:Subtitle(row.profession .. " recipe")
	sheet:Header("Payback")
	if row.learn then
		sheet:Row("Net", money(row.net), { tone = Sheet.Tone(row.net), big = true,
			note = row.net >= 0 and "paid for itself" or "not paid back yet", noteTone = row.net >= 0 and "good" or "bad" })
		local from = { trainer = "trainer", auction = "bought on AH", vendor = "bought at vendor", farmed = "dropped" }
		if row.learnCash and row.learnCash ~= row.learn then
			-- A recipe item you could have sold: learning it cost you the sale.
			sheet:Row("Could have sold for", money(row.learn), { note = "AH, as learned" })
			sheet:Row("Paid", money(row.learnCash), { note = from[row.learnedFrom] or "recipe item" })
		else
			sheet:Row("Learned for", money(row.learn), { note = from[row.learnedFrom] or "recipe item" })
		end
		if row.recipeSold > 0 then
			sheet:Row("Spare recipes sold", money(row.recipeProfit), { tone = "good",
				note = row.recipeSold .. " sold" })
		end
		if row.net < 0 and row.sold > 0 and row.cashProfit > 0 then
			local sales = math.ceil(-row.net / (row.cashProfit / row.sold))
			sheet:Row("To pay back", "~" .. sales .. (sales == 1 and " more sale" or " more sales"))
		end
	else
		sheet:Row("Learned for", "-", { tone = "muted", note = "not recorded" })
	end
	sheet:Header("Sales")
	profitRow(sheet, "Cash profit", row.cashProfit, not row.learn)
	profitRow(sheet, "Craft profit", row.craftProfit)
	sheet:Row("Sold", row.sold .. " for " .. money(row.revenue))
	sheet:Row("Crafted", row.crafts .. (row.crafts == 1 and " time" or " times"), { note = row.made .. " made" })
	return sheet
end

-- The details panel for a picked item row (By item).
local function itemDetails(row)
	local sheet = Sheet.New(row.name, row.quality)
	sheet:Header("Sales")
	profitRow(sheet, "Cash profit", row.cashProfit, true)
	profitRow(sheet, "Craft profit", row.craftProfit)
	sheet:Row("Sold", row.sold .. " for " .. money(row.revenue))
	sheet:Header("Got")
	if row.bought > 0 then sheet:Row("Bought", row.bought .. " for " .. money(row.spent)) end
	if row.farmed > 0 then sheet:Row("Farmed", tostring(row.farmed)) end
	if row.crafted > 0 then sheet:Row("Crafted", tostring(row.crafted)) end
	if row.returned > 0 then sheet:Row("Unsold auctions", tostring(row.returned)) end
	sheet:Row("Holding now", tostring(Ledger.Held(row.item)))
	return sheet
end

-- The details panel for a picked transaction.
local function eventDetails(row)
	local e = row.event
	local sheet = Sheet.New(row.name, row.quality)
	sheet:Subtitle(string.format("%s · %s · %s", row.what, date("%d %b %Y %H:%M", e.t), row.who))
	sheet:Header(row.what)
	if e.n > 0 then sheet:Row("Quantity", tostring(e.n)) end
	if e.money < 0 then
		sheet:Row("Paid", money(-e.money), { tone = "bad", note = e.n > 0 and money(-e.money / e.n) .. " each" or nil })
	elseif e.money > 0 then
		sheet:Row("Received", money(e.money), { tone = "good", note = e.kind == "sell_ah" and "after cut" or nil })
	end
	if e.deposit then sheet:Row("Deposit returned", money(e.deposit)) end
	if e.kind == "learn" then
		sheet:Row("Cost", money(e.cash), { note = e.src == "trainer" and "trainer" or "recipe item" })
		if e.value and e.value ~= e.cash then
			sheet:Row("Could have sold for", money(e.value), { note = "AH, as learned" })
		end
	elseif e.kind == "craft" then
		sheet:Row("Reagents", money(e.cash), { note = "worth " .. money(e.value) })
	elseif e.kind == "farm" then
		sheet:Row("Worth", money(e.value), { note = "that day" })
	elseif e.kind == "use" then
		sheet:Row("Cost", money(e.cash), { note = "could have sold for " .. money(e.value) })
	end
	if row.cashProfit then
		sheet:Header("Profit")
		profitRow(sheet, "Cash profit", row.cashProfit, true)
		profitRow(sheet, "Craft profit", row.craftProfit)
		sheet:Row("Cost", money(e.cash), { note = "worth " .. money(e.value) })
		sheet:Header("Came from")
		for src, n in pairs(e.from or {}) do sheet:Row(SOURCE_TEXT[src] or src, tostring(n)) end
		for spell, part in pairs(e.spells or {}) do
			local recipe = Recipes.Get(spell)
			sheet:Row("Recipe", recipe and LedgerView.ItemName(recipe.item) or tostring(spell),
				{ note = part.n .. " crafted" })
		end
	end
	if e.est then sheet:Note("Partly costed at the AH price: items from before recording", "muted") end
	return sheet
end

-- The details panel for a picked source of gold (Gold by source).
local function goldDetails(row, opts)
	local _, gained, spent = ns.Money.Totals(LedgerView.SinceDay(opts and opts.period))
	local sheet = Sheet.New(row.name)
	sheet:Subtitle(LedgerView.PeriodText(opts and opts.period or "7"))
	sheet:Header("Gold")
	profitRow(sheet, "Net", row.net, true)
	sheet:Row("Gained", money(row.gained),
		{ note = gained > 0 and row.gained > 0 and string.format("%d%% of all gained", row.gained * 100 / gained) or nil })
	sheet:Row("Spent", money(row.spent),
		{ note = spent > 0 and row.spent > 0 and string.format("%d%% of all spent", row.spent * 100 / spent) or nil })
	return sheet
end

-- The details panel for a picked row, as a Sheet. `opts` is the view's
-- filters (for the period).
-- The details panel for an hour (Sales by hour): what sold in it.
local function hourDetails(row)
	local sheet = Sheet.New(string.format("%02d:00 to %02d:00", row.hour, (row.hour + 1) % 24))
	sheet:Subtitle("AH sales in this hour")
	sheet:Header("Sales")
	sheet:Row("Revenue", money(row.revenue), { big = true, note = Format.Percent(row.share) .. " of the period's" })
	sheet:Row("Sales", tostring(row.sales), { note = row.sold .. " items" })
	local list = {}
	for item, n in pairs(row.items) do list[#list + 1] = { item = item, n = n } end
	table.sort(list, function(a, b) return a.n > b.n or (a.n == b.n and a.item < b.item) end)
	if #list > 0 then sheet:Header("Sold most") end
	for i = 1, math.min(#list, 8) do
		sheet:Row(LedgerView.ItemName(list[i].item), "x" .. list[i].n, { item = list[i].item })
	end
	return sheet
end

function LedgerView.Details(row, opts)
	if row.hour then return hourDetails(row) end
	if row.session then return ns.SessionView.Details(row) end
	if row.activity then return ns.SessionView.ActivityDetails(row, opts) end
	if row.source then return goldDetails(row, opts) end
	if row.spell then return recipeDetails(row) end
	if row.event then return eventDetails(row) end
	return itemDetails(row)
end
