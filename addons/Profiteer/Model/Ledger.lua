-- The trade ledger: what you bought, farmed, crafted and sold, and what each
-- sale really made. No game API here; Trades.lua feeds it from the game.
--
-- Everything you own is kept as batches ("lots") per item, across all your
-- characters, each remembering where it came from and what it cost:
--   cash   gold actually paid per item (farmed: 0; crafted: its reagents' cash)
--   value  what it was worth per item when you got it (bought: what you paid;
--          farmed: the AH price that day; crafted: its reagents' value)
-- Crafting and selling use up the oldest batches first. Each sale records
-- two profits:
--   cash profit   proceeds - cash: the gold you made (farmed mats were free)
--   craft profit  proceeds - value: what you made over selling the mats
--
-- ProfiteerDB.ledger = {
--   lots = { [item] = { { n, cash, value, src, spell, t, est, session }, ... } },   oldest first
--   events = { { t, who, kind, item, n, money, cash, value, est, from, spells, spell,
--              partner (who a trade was with), deposit (returned with an AH sale),
--              session (the run or session loot came from, or a consumable was used in),
--              sessions = { [session] = n } (where the items a sale sold came from) }, ... },
--   names = { [name] = item },   for invoices that only name the item
-- }
local _, ns = ...

local Ledger = {}
ns.Ledger = Ledger

-- Kinds of event, and whether money came in (+) or went out (-).
Ledger.KINDS = {
	buy_ah = -1, buy_vendor = -1, farm = 0, craft = 0, sell_ah = 1, sell_vendor = 1,
	expired = 0, cancelled = 0, learn = -1,
	trade = 0,   -- gold to or from another player: not a sale, so no profit
	use = 0,     -- a consumable used up
}

local function db()
	local d = ProfiteerDB.ledger
	if not d then
		d = { lots = {}, events = {} }
		ProfiteerDB.ledger = d
	end
	return d
end
Ledger.DB = db

-- Adds `n` of an item at `cash` and `value` per item (`est` if that's partly
-- estimated), from `session` if it was looted in one.
function Ledger.Add(item, n, cash, value, src, spell, t, est, session)
	if n <= 0 then return end
	local lots = db().lots[item] or {}
	lots[#lots + 1] = { n = n, cash = cash, value = value, src = src, spell = spell, t = t, est = est or nil,
		session = session }
	db().lots[item] = lots
end

-- How many of an item the ledger holds.
function Ledger.Held(item)
	local total = 0
	for _, lot in ipairs(db().lots[item] or {}) do total = total + lot.n end
	return total
end

-- What the crafted ones the ledger holds cost in gold paid for their mats:
-- the average each, how many, and whether that's partly estimated. Nil when
-- it holds none.
function Ledger.CraftedCost(item)
	local n, cash, est = 0, 0, false
	for _, lot in ipairs(db().lots[item] or {}) do
		if lot.src == "craft" then
			n, cash, est = n + lot.n, cash + lot.n * lot.cash, est or lot.est == true
		end
	end
	if n <= 0 then return nil end
	return cash / n, n, est
end

-- Takes `n` of an item, oldest batches first. Items the ledger doesn't hold
-- (owned before Profiteer, or from somewhere it can't see) are costed at
-- `fallback` per item for both cash and value, and the result marked
-- estimated. Returns { cash, value, est, from = { [src] = n },
-- spells = { [spell] = { n, cash, value } }, sessions = { [session] = n } }:
-- what each recipe made of it and what that part cost, and how many were
-- looted in each session.
function Ledger.Take(item, n, fallback)
	local out = { cash = 0, value = 0, est = false, from = {}, spells = {}, sessions = {} }
	local lots = db().lots[item] or {}
	while n > 0 and #lots > 0 do
		local lot = lots[1]
		local used = math.min(n, lot.n)
		out.cash = out.cash + used * lot.cash
		out.value = out.value + used * lot.value
		out.est = out.est or lot.est == true
		out.from[lot.src] = (out.from[lot.src] or 0) + used
		if lot.spell then
			local part = out.spells[lot.spell] or { n = 0, cash = 0, value = 0 }
			part.n, part.cash, part.value = part.n + used, part.cash + used * lot.cash, part.value + used * lot.value
			out.spells[lot.spell] = part
		end
		if lot.session then out.sessions[lot.session] = (out.sessions[lot.session] or 0) + used end
		lot.n = lot.n - used
		n = n - used
		if lot.n <= 0 then table.remove(lots, 1) end
	end
	if #lots == 0 then db().lots[item] = nil end
	if n > 0 then
		out.est = true
		out.cash = out.cash + n * (fallback or 0)
		out.value = out.value + n * (fallback or 0)
		out.from.unknown = (out.from.unknown or 0) + n
	end
	return out
end

local function record(event)
	local events = db().events
	events[#events + 1] = event
	return event
end

-- The calls below take `ctx` = { t = time, who = character key,
-- market = function(item) -> AH price per item or nil, session = the run or
-- session under way, if any }.

local function market(ctx, item)
	return ctx.market and ctx.market(item) or 0
end

-- Bought `n` for `paid` in total, on the AH ("buy_ah") or from a vendor.
function Ledger.Buy(ctx, kind, item, n, paid)
	local unit = paid / n
	Ledger.Add(item, n, unit, unit, kind == "buy_ah" and "auction" or "vendor", nil, ctx.t)
	return record({ t = ctx.t, who = ctx.who, kind = kind, item = item, n = n, money = -paid })
end

-- Looted or gathered `n`: free in cash, worth the AH price that day.
function Ledger.Farm(ctx, item, n)
	local value = market(ctx, item)
	Ledger.Add(item, n, 0, value, "farmed", nil, ctx.t, nil, ctx.session)
	return record({ t = ctx.t, who = ctx.who, kind = "farm", item = item, n = n, money = 0, value = value * n,
		session = ctx.session })
end

-- Used up `n` of a consumable: what it cost, and what it could have sold for.
function Ledger.Use(ctx, item, n)
	local used = Ledger.Take(item, n, market(ctx, item))
	return record({
		t = ctx.t, who = ctx.who, kind = "use", item = item, n = n, money = 0, cash = used.cash, value = used.value,
		est = used.est or nil, session = ctx.session,
	})
end

-- Crafted `recipe` once, making `made` items: uses up the reagents and adds
-- the output at their combined cost.
function Ledger.Craft(ctx, recipe, made)
	local cash, value, est = 0, 0, false
	for _, reagent in ipairs(recipe.reagents) do
		local used = Ledger.Take(reagent.item, reagent.count, market(ctx, reagent.item))
		cash, value, est = cash + used.cash, value + used.value, est or used.est
	end
	made = math.max(1, made or recipe.count)
	Ledger.Add(recipe.item, made, cash / made, value / made, "craft", recipe.spell, ctx.t, est)
	return record({
		t = ctx.t, who = ctx.who, kind = "craft", item = recipe.item, n = made, money = 0,
		cash = cash, value = value, est = est or nil, spell = recipe.spell,
	})
end

-- Sold `n` for `proceeds` (after the AH cut), on the AH ("sell_ah") or to a vendor.
function Ledger.Sell(ctx, kind, item, n, proceeds)
	local used = Ledger.Take(item, n, market(ctx, item))
	return record({
		t = ctx.t, who = ctx.who, kind = kind, item = item, n = n, money = proceeds,
		cash = used.cash, value = used.value, est = used.est or nil, from = used.from,
		spells = next(used.spells) and used.spells or nil, sessions = next(used.sessions) and used.sessions or nil,
	})
end

-- Sold `n` of something that couldn't be identified: counted as making
-- nothing either way, as what it cost isn't known.
Ledger.UNKNOWN = 0   -- its item
function Ledger.SellUnknown(ctx, kind, n, proceeds)
	return record({
		t = ctx.t, who = ctx.who, kind = kind, item = Ledger.UNKNOWN, n = n, money = proceeds,
		cash = proceeds, value = proceeds, est = true, from = { unknown = n },
	})
end

-- The item a sale of `n` at `unit` each (before the AH cut) must have been,
-- when its name is missing: the only one the ledger holds enough of, for which
-- `range(item)` (its lowest and highest price then) takes in that price.
-- Nil for small sales, as too many things could fit.
Ledger.GUESS_MIN = 5
function Ledger.GuessSold(n, unit, range)
	if n < Ledger.GUESS_MIN then return nil end
	local found
	for item in pairs(db().lots) do
		if Ledger.Held(item) >= n then
			local low, high = range(item)
			if low and unit >= low * 0.98 and unit <= math.max(low, high or low) * 1.02 then
				if found then return nil end
				found = item
			end
		end
	end
	return found
end

-- Learned a recipe from a trainer, paying `fee`.
function Ledger.LearnAtTrainer(ctx, recipe, fee)
	return record({
		t = ctx.t, who = ctx.who, kind = "learn", item = recipe.item, n = 1, money = -fee,
		cash = fee, value = fee, spell = recipe.spell, src = "trainer",
	})
end

-- Learned a recipe from its recipe item (pattern, plans...), using it up.
-- Only when the ledger holds one, so its cost is known.
--   cash   what the recipe item cost you (a drop: nothing)
--   value  what you gave up by not selling it: its AH price as you learn it,
--          or its value when you got it if it has no price now
function Ledger.LearnFromItem(ctx, recipe, item)
	if Ledger.Held(item) < 1 then return nil end
	local used = Ledger.Take(item, 1)
	local src = next(used.from)
	local price = ctx.market and ctx.market(item)
	return record({
		t = ctx.t, who = ctx.who, kind = "learn", item = recipe.item, n = 1, money = 0,
		cash = used.cash, value = price or used.value, spell = recipe.spell, src = src, recipeItem = item,
	})
end

-- An auction came back unsold ("expired") or was cancelled: nothing changes
-- hands, but it shows how well something sells.
function Ledger.Returned(ctx, kind, item, n)
	return record({ t = ctx.t, who = ctx.who, kind = kind, item = item, n = n, money = 0 })
end

-- Gold changed hands with another player: `money` is what you got, less what
-- you gave.
function Ledger.Trade(ctx, partner, money)
	return record({ t = ctx.t, who = ctx.who, kind = "trade", item = Ledger.UNKNOWN, n = 0, money = money,
		partner = partner })
end

-- Cash and craft profit of a sale event.
function Ledger.Profit(event)
	if not Ledger.KINDS[event.kind] or Ledger.KINDS[event.kind] <= 0 then return nil end
	return event.money - (event.cash or 0), event.money - (event.value or 0)
end

-- Totals over events since `since` (a time), for summaries:
--   sold, bought, farmed (value), cashProfit, craftProfit, sales, crafts,
--   byItem = { [item] = { sold, cashProfit, craftProfit, n } }
function Ledger.Summary(since)
	local s = { sold = 0, bought = 0, farmed = 0, cashProfit = 0, craftProfit = 0, sales = 0, crafts = 0,
		returned = 0, estimated = 0, learned = 0, learnSpent = 0, byItem = {} }
	for _, e in ipairs(db().events) do
		if e.t >= since then
			if e.kind == "sell_ah" or e.kind == "sell_vendor" then
				local cashProfit, craftProfit = Ledger.Profit(e)
				s.sold = s.sold + e.money
				s.cashProfit = s.cashProfit + cashProfit
				s.craftProfit = s.craftProfit + craftProfit
				s.sales = s.sales + 1
				if e.est then s.estimated = s.estimated + 1 end
				local item = s.byItem[e.item] or { sold = 0, cashProfit = 0, craftProfit = 0, n = 0 }
				item.sold, item.n = item.sold + e.money, item.n + e.n
				item.cashProfit, item.craftProfit = item.cashProfit + cashProfit, item.craftProfit + craftProfit
				s.byItem[e.item] = item
			elseif e.kind == "buy_ah" or e.kind == "buy_vendor" then
				s.bought = s.bought - e.money
			elseif e.kind == "farm" then
				s.farmed = s.farmed + (e.value or 0)
			elseif e.kind == "craft" then
				s.crafts = s.crafts + 1
			elseif e.kind == "expired" or e.kind == "cancelled" then
				s.returned = s.returned + 1
			elseif e.kind == "learn" then
				s.learned, s.learnSpent = s.learned + 1, s.learnSpent + (e.cash or 0)
			end
		end
	end
	return s
end
