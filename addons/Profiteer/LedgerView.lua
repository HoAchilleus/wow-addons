-- What the browser's Ledger tab shows: transactions or totals per item over a
-- period, and the text for its details panel. No frames here.
local _, ns = ...

local LedgerView = {}
ns.LedgerView = LedgerView

local Ledger, Recipes, Format = ns.Ledger, ns.Recipes, ns.Format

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
}

-- Which items to show: materials and crafted goods (the ones in the recipe
-- data), the rest of your loot, or both.
LedgerView.ITEMS = {
	{ key = "all", text = "All items" },
	{ key = "trade", text = "Mats & crafted goods" },
	{ key = "loot", text = "Other loot" },
}

LedgerView.KIND_TEXT = {
	buy_ah = "Bought on AH", buy_vendor = "Bought at vendor", farm = "Farmed", craft = "Crafted",
	sell_ah = "Sold on AH", sell_vendor = "Sold to vendor", expired = "Expired", cancelled = "Cancelled",
	learn = "Learned recipe",
}

local function isSale(e) return e.kind == "sell_ah" or e.kind == "sell_vendor" end

-- Whether an item passes the Items filter.
local function itemShown(item, filter)
	if filter == "trade" then return ns.Data.Items[item] ~= nil end
	if filter == "loot" then return ns.Data.Items[item] == nil end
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
		if e.t >= since and itemShown(e.item, opts.items) and (not opts.soldOnly or isSale(e)) then
			local name, quality = LedgerView.ItemName(e.item)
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
		if e.t >= since and e.kind ~= "learn" and itemShown(e.item, opts.items) then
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
			else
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
--   net = cash profit - learning cost: above zero, the recipe paid for itself.
function LedgerView.Recipes(opts)
	local since = LedgerView.Since(opts.period or "7")
	local bySpell, rows = {}, {}
	local function row(spell)
		local r = bySpell[spell]
		if not r then
			local recipe = Recipes.Get(spell)
			if not recipe then return nil end
			local name, quality = LedgerView.ItemName(recipe.item)
			r = { spell = spell, recipe = recipe, name = name, quality = quality,
				profession = Recipes.ProfessionName(recipe.profession) or "?",
				crafts = 0, made = 0, sold = 0, revenue = 0, cashProfit = 0, craftProfit = 0 }
			bySpell[spell] = r
		end
		return r
	end
	for _, e in ipairs(Ledger.DB().events) do
		if e.t >= since then
			if e.kind == "learn" and e.spell then
				local r = row(e.spell)
				if r then r.learn, r.learnedFrom = (r.learn or 0) + (e.cash or 0), e.src end
			elseif e.kind == "craft" and e.spell then
				local r = row(e.spell)
				if r then r.crafts, r.made = r.crafts + 1, r.made + e.n end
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
		r.net = r.cashProfit - (r.learn or 0)
		if matches(r.name, opts.search) and (not opts.soldOnly or r.sold > 0) then rows[#rows + 1] = r end
	end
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

-- The details panel with nothing picked: the period's totals.
function LedgerView.Summary(opts)
	local s = Ledger.Summary(LedgerView.Since(opts.period or "7"))
	local lines = { LedgerView.PeriodText(opts.period or "7") }
	local function add(fmt, ...) lines[#lines + 1] = string.format(fmt, ...) end
	add("Sold: %s in %d sales", Format.Money(s.sold), s.sales)
	add("Cash profit: %s", Format.Money(s.cashProfit))
	add("  the gold you made; farmed mats count as free")
	add("Craft profit: %s", Format.Money(s.craftProfit))
	add("  what you made over selling the mats; farmed mats at their AH value")
	add("Spent buying: %s", Format.Money(s.bought))
	add("Farmed: mats worth %s", Format.Money(s.farmed))
	add("Crafts: %d", s.crafts)
	if s.learned > 0 then add("Recipes learned: %d, for %s", s.learned, Format.Money(s.learnSpent)) end
	if s.returned > 0 then add("Auctions returned unsold: %d", s.returned) end
	add(" ")
	if (opts.period or "7") ~= "all" then
		local all = Ledger.Summary(0)
		add("All time: cash profit %s, craft profit %s from %d sales", Format.Money(all.cashProfit),
			Format.Money(all.craftProfit), all.sales)
	end
	local gold, characters = LedgerView.Gold()
	if characters > 0 then
		add("Gold on your %d character%s: %s", characters, characters == 1 and "" or "s", Format.Money(gold))
	end
	if s.estimated > 0 then
		add("%d sales used items from before Profiteer was recording, costed at the AH price.", s.estimated)
	end
	if s.sales == 0 then
		add(" ")
		add("Sales are recorded as you collect their gold from the mailbox.")
	end
	return lines
end

local SOURCE_TEXT = { auction = "bought on the AH", vendor = "bought at a vendor", farmed = "farmed",
	craft = "crafted", unknown = "from before Profiteer was recording" }

-- The details panel for a picked row.
function LedgerView.Details(row)
	local lines = { row.name }
	local function add(fmt, ...) lines[#lines + 1] = string.format(fmt, ...) end
	local e = row.event
	if row.spell then
		add("%s recipe", row.profession)
		if row.learn then
			local from = { trainer = "a trainer", auction = "the AH", vendor = "a vendor" }
			add("Learned for %s, from %s", Format.Money(row.learn), from[row.learnedFrom] or "a recipe item")
		else
			add("What learning it cost isn't recorded (learned before Profiteer, or in another period).")
		end
		add("Crafted %d time%s, making %d", row.crafts, row.crafts == 1 and "" or "s", row.made)
		add("Sold: %d for %s", row.sold, Format.Money(row.revenue))
		add("Cash profit: %s", Format.Money(row.cashProfit))
		add("Craft profit: %s", Format.Money(row.craftProfit))
		if row.learn then
			if row.net >= 0 then
				add("Paid for itself: %s ahead after the recipe's cost", Format.Money(row.net))
			else
				add("Not paid back yet: %s to go", Format.Money(-row.net))
				if row.sold > 0 and row.cashProfit > 0 then
					add("  about %d more sold at the same profit", math.ceil(-row.net / (row.cashProfit / row.sold)))
				end
			end
		end
		return lines
	end
	if e then
		add("%s, %s", row.what, date("%d %b %Y %H:%M", e.t))
		add("By %s, %d item%s", row.who, e.n, e.n == 1 and "" or "s")
		if e.money < 0 then add("Paid: %s (%s each)", Format.Money(-e.money), Format.Money(-e.money / e.n)) end
		if e.money > 0 then add("Received: %s, after the AH cut", Format.Money(e.money)) end
		if e.kind == "learn" then
			add("Learning cost: %s", Format.Money(e.cash))
		elseif e.kind == "craft" then
			add("Reagents cost: %s in cash, worth %s", Format.Money(e.cash), Format.Money(e.value))
		elseif e.kind == "farm" then
			add("Worth: %s on the AH that day", Format.Money(e.value))
		end
		if row.cashProfit then
			add("Cost: %s in cash, worth %s", Format.Money(e.cash), Format.Money(e.value))
			add("Cash profit: %s", Format.Money(row.cashProfit))
			add("Craft profit: %s", Format.Money(row.craftProfit))
			for src, n in pairs(e.from or {}) do add("  %d %s", n, SOURCE_TEXT[src] or src) end
			for spell, part in pairs(e.spells or {}) do
				local recipe = Recipes.Get(spell)
				add("  %d crafted with the %s recipe", part.n,
					recipe and LedgerView.ItemName(recipe.item) or ("recipe " .. spell))
			end
		end
		if e.est then add("Partly costed at the AH price: items from before Profiteer was recording.") end
	else
		add("Sold: %d for %s", row.sold, Format.Money(row.revenue))
		add("Cash profit: %s", Format.Money(row.cashProfit))
		add("Craft profit: %s", Format.Money(row.craftProfit))
		if row.bought > 0 then add("Bought: %d for %s", row.bought, Format.Money(row.spent)) end
		if row.farmed > 0 then add("Farmed: %d", row.farmed) end
		if row.crafted > 0 then add("Crafted: %d", row.crafted) end
		if row.returned > 0 then add("Auctions returned unsold: %d", row.returned) end
		add("Holding now: %d", Ledger.Held(row.item))
	end
	return lines
end
