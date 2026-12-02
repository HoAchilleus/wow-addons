-- One-time repairs of what early versions recorded wrongly.
--   stacks       a purchase that came as several stacks in one mail had its
--                whole price put on each: shares it out among them, and takes
--                the difference off everything made from them
--   blank names  sales put down to the wrong item; see BlankNames
local _, ns = ...
local Ledger, Recipes, Store = ns.Ledger, ns.Recipes, ns.Store

local LedgerRepair = {}
ns.LedgerRepair = LedgerRepair

LedgerRepair.SPAN = 60   -- seconds apart the stacks of one mail may be collected

local AH_CUT = 0.05

-- The item's lowest and highest AH price on a day, or the nearest one known.
local function pricesOn(item, day)
	local price, highest, distance
	for _, realm in pairs(ProfiteerDB.realms or {}) do
		for d, record in pairs(realm.history and realm.history[item] or {}) do
			local low = type(record) == "string" and tonumber(record:match("^(%d+)"))
			if low and low > 0 and (not distance or math.abs(d - day) < distance) then
				price, distance = low, math.abs(d - day)
				highest = tonumber(record:match("^%d+:(%d+)"))
			end
		end
	end
	return price, highest
end

local function alike(a, b)
	return b.kind == "buy_ah" and b.item == a.item and b.n == a.n and b.money == a.money and b.who == a.who
end

-- Shares prices out: returns { [event] = copper per item too much }. Alike
-- purchases may really be separate, so only where the AH price that day is
-- nearer the shared price than the full one.
local function sharePrices(events)
	local over, done = {}, {}
	for i, event in ipairs(events) do
		if event.kind == "buy_ah" and not done[event] then
			local group = { event }
			for j = i + 1, #events do
				if events[j].t - event.t > LedgerRepair.SPAN then break end
				if alike(event, events[j]) then group[#group + 1] = events[j] end
			end
			for _, e in ipairs(group) do done[e] = true end
			local price = #group > 1 and pricesOn(event.item, Store.DayOf(event.t))
			local unit = -event.money / event.n
			-- Nearer in proportion: below the geometric middle of the two.
			if price and price < unit / math.sqrt(#group) then
				for _, e in ipairs(group) do
					over[e] = unit - unit / #group
					e.money = math.floor(e.money / #group + 0.5)
				end
			end
		end
	end
	return over
end

-- Takes `by` off what something cost and was worth.
local function lower(entry, by)
	if by == 0 then return end
	entry.cash = math.max(0, (entry.cash or 0) - by)
	if entry.value then entry.value = math.max(0, entry.value - by) end
end

-- Follows what was overcharged through later crafts and sales, as the ledger
-- does (oldest batches first), correcting each.
local function correct(events, over)
	local lots = {}
	local function add(item, n, excess, spell)
		lots[item] = lots[item] or {}
		table.insert(lots[item], { n = n, over = excess, spell = spell })
	end
	local function take(item, n)
		local total, spells = 0, {}
		local held = lots[item] or {}
		while n > 0 and held[1] do
			local lot = held[1]
			local used = math.min(n, lot.n)
			total = total + used * lot.over
			if lot.spell then spells[lot.spell] = (spells[lot.spell] or 0) + used * lot.over end
			lot.n, n = lot.n - used, n - used
			if lot.n <= 0 then table.remove(held, 1) end
		end
		return total, spells
	end

	for _, e in ipairs(events) do
		if e.kind == "farm" or e.kind == "buy_ah" or e.kind == "buy_vendor" then
			add(e.item, e.n, over[e] or 0)
		elseif e.kind == "craft" then
			local total = 0
			local recipe = Recipes.Get(e.spell)
			for _, reagent in ipairs(recipe and recipe.reagents or {}) do
				total = total + take(reagent.item, reagent.count)
			end
			lower(e, total)
			add(e.item, e.n, total / e.n, e.spell)
		elseif Ledger.KINDS[e.kind] == 1 then
			local total, spells = take(e.item, e.n)
			lower(e, total)
			for spell, part in pairs(e.spells or {}) do lower(part, spells[spell] or 0) end
		elseif e.kind == "learn" and e.recipeItem then
			e.cash = math.max(0, (e.cash or 0) - take(e.recipeItem, 1))
		end
	end

	-- What's still held: the same batches, so match them newest first.
	for item, held in pairs(lots) do
		local real = ProfiteerDB.ledger.lots[item] or {}
		for back = 0, math.min(#held, #real) - 1 do
			lower(real[#real - back], held[#held - back].over)
		end
	end
end

-- Early versions could learn the name "" for an item, and then put every sale
-- whose invoice had no name yet down to it. Gives each the item it must have
-- been, or none. Returns how many it corrected.
function LedgerRepair.BlankNames()
	local ledger = ProfiteerDB.ledger
	local wrong = ledger and ledger.names and ledger.names[""]
	if not wrong then return 0 end
	ledger.names[""] = nil
	local count = 0
	for _, e in ipairs(ledger.events) do
		-- Ones it really held came from somewhere.
		if e.kind == "sell_ah" and e.item == wrong and e.from and e.from.unknown == e.n then
			local day = Store.DayOf(e.t)
			local item = Ledger.GuessSold(e.n, e.money / (1 - AH_CUT) / e.n, function(i) return pricesOn(i, day) end)
			if item then
				local used = Ledger.Take(item, e.n)
				e.item, e.cash, e.value, e.est, e.from = item, used.cash, used.value, used.est or nil, used.from
				e.spells = next(used.spells) and used.spells or nil
			else
				e.item, e.cash, e.value, e.est = Ledger.UNKNOWN, e.money, e.money, true
			end
			count = count + 1
		end
	end
	return count
end

-- Returns how many purchases it corrected.
function LedgerRepair.Run()
	if ProfiteerDB.stacksRepaired then return 0 end
	ProfiteerDB.stacksRepaired = true
	local ledger = ProfiteerDB.ledger
	if not ledger then return 0 end
	local over = sharePrices(ledger.events)
	local count = 0
	for _ in pairs(over) do count = count + 1 end
	if count > 0 then correct(ledger.events, over) end
	return count
end

ns.Events.OnLoad(LedgerRepair.Run)
ns.Events.OnLoad(LedgerRepair.BlankNames)
