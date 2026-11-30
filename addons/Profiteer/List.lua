-- What the profit browser shows: the rows (filtered and sorted) and the text
-- for a selected recipe. No frames here, so it's tested without a UI.
local _, ns = ...

local List = {}
ns.List = List

local Recipes, Seen, History, Store, Prices, Format, AuctionatorSource =
	ns.Recipes, ns.Seen, ns.History, ns.Store, ns.Prices, ns.Format, ns.AuctionatorSource

List.SALES_SPAN = 14    -- days the "listed" figure covers
List.NORMAL_SPAN = 7    -- days the normal price is taken over
List.CHEAP = 0.9        -- under 90% of normal is cheap
List.DEAR = 1.1         -- over 110% of normal is dear

-- Characters that know a recipe, as names without the server.
function List.KnownBy(spell)
	local names = {}
	for key, char in pairs(ProfiteerDB.characters) do
		if char.known and char.known[spell] then names[#names + 1] = (key:gsub("%-[^%-]*$", "")) end
	end
	table.sort(names)
	return names
end

local function matchesScope(recipe, scope, character)
	if character then
		local char = ProfiteerDB.characters[character]
		return char ~= nil and char.known ~= nil and char.known[recipe.spell] == true
	end
	if scope == "known" then return Seen.KnownByAnyone(recipe.spell) end
	if scope == "seen" then return Seen.IsSeen(recipe.spell) end
	return true
end

-- Rows for the browser. `opts`:
--   scope          "seen" (default), "known" or "all"
--   character      a character key: only recipes that character knows
--   profession     a profession ID, or nil for all
--   search         text the item name must contain
--   profitableOnly hide recipes without a profit above zero
--   cooldowns      true: only recipes with a cooldown; false: only those
--                  without; nil: both
function List.Rows(calc, opts)
	opts = opts or {}
	local search = opts.search and opts.search ~= "" and opts.search:lower() or nil
	local history, today = Store.History(), Store.Today()
	local rows = {}
	for _, recipe in ipairs(Recipes.All()) do
		local item = Recipes.Item(recipe.item)
		local name = item and item.name or ("item " .. recipe.item)
		local cooldown, cooldownGroup = Recipes.Cooldown(recipe.spell)
		if (not opts.profession or recipe.profession == opts.profession)
			and (opts.cooldowns == nil or (cooldown > 0) == opts.cooldowns)
			and matchesScope(recipe, opts.scope or "seen", opts.character)
			and (not search or name:lower():find(search, 1, true)) then
			local result = calc:Evaluate(recipe)
			if not opts.profitableOnly or (result.profit and result.profit > 0) then
				local sales = History.Stats(history, recipe.item, today, List.SALES_SPAN)
				local known = Seen.KnownByAnyone(recipe.spell)
				local learn = nil
				if not known then learn = Prices.LearnCost(recipe) end
				rows[#rows + 1] = {
					recipe = recipe,
					result = result,
					name = name,
					quality = item and item.quality or 1,
					profession = Recipes.ProfessionName(recipe.profession) or "?",
					profit = result.profit,
					margin = result.margin,
					cost = result.cost,
					value = result.value,
					days = sales.days,
					available = sales.available,
					known = known,
					learn = learn,              -- cost to learn it, for recipes nobody knows
					seen = Seen.IsSeen(recipe.spell),
					cooldown = cooldown > 0 and cooldown or nil,
					cooldownGroup = cooldownGroup,
					-- A short name for the group, for the table: "Transmute - Alchemy" -> "Transmute".
					shared = cooldownGroup and (cooldownGroup:match("^(.-)%s+%-") or cooldownGroup) or nil,
					station = Recipes.Station(recipe.spell),
				}
			end
		end
	end
	return rows
end

List.SORTS = { "name", "profession", "profit", "margin", "cost", "learn", "station", "days", "cooldown", "shared" }

-- Sorts rows by `key`; numbers biggest first unless `ascending`, text A-Z
-- unless `ascending` is false. Rows without a value go last either way.
-- Something to order rows by when the sort key ties: the recipe, the
-- transaction's time, or the item.
local function tiebreak(row)
	return row.recipe and row.recipe.spell or row.event and row.event.t or row.item or 0
end

function List.Sort(rows, key, ascending)
	local text = key == "name" or key == "profession" or key == "what" or key == "who"
		or key == "shared" or key == "station"
	if ascending == nil then ascending = text end
	table.sort(rows, function(a, b)
		local x, y = a[key], b[key]
		if x == nil or y == nil then
			if x ~= nil then return true end
			if y ~= nil then return false end
		elseif x ~= y then
			if ascending then return x < y end
			return x > y
		end
		return tiebreak(a) < tiebreak(b)
	end)
	return rows
end

local function verdict(price, normal)
	if not (price and normal and normal > 0) then return "" end
	local ratio = price / normal
	if ratio < List.CHEAP then return string.format(", cheap -%d%%", math.floor((1 - ratio) * 100 + 0.5)) end
	if ratio > List.DEAR then return string.format(", dear +%d%%", math.floor((ratio - 1) * 100 + 0.5)) end
	return ""
end

local SOURCE_TEXT = { auction = "AH", vendor = "vendor", craft = "crafted" }

-- Lines of text describing a row, for the details panel.
function List.Details(row)
	local recipe, result = row.recipe, row.result
	local history, today = Store.History(), Store.Today()
	local lines = {}
	local function add(fmt, ...) lines[#lines + 1] = string.format(fmt, ...) end

	add("%s", row.name)
	add("%s, makes %s", row.profession, result.count == math.floor(result.count) and tostring(result.count)
		or string.format("%.1f", result.count))
	if row.station then add("Crafted at: %s", row.station) end
	if row.cooldown then
		add("Cooldown: %s%s", Format.Duration(row.cooldown),
			row.cooldownGroup and (", shared with all " .. row.cooldownGroup) or "")
	end

	local knownBy = List.KnownBy(recipe.spell)
	if #knownBy > 0 then
		add("Known by %s", table.concat(knownBy, ", "))
	else
		local stored = ProfiteerDB.recipes[recipe.spell]
		local learnCost, from = Prices.LearnCost(recipe)
		local how = stored and stored.learn and ("trainer, skill " .. stored.learn) or nil
		local taughtBy = Recipes.TaughtBy(recipe.spell)
		local teacher = taughtBy and Recipes.Item(taughtBy)
		if learnCost then
			local where = from == "trainer" and (how or "trainer") or
				((teacher and teacher.name or "recipe") .. (from == "auction" and " on the AH" or " from a vendor"))
			local payback = row.profit and row.profit > 0 and math.ceil(learnCost / row.profit)
			add("Learn: %s, %s%s", where, Format.Money(learnCost),
				payback and string.format(" (pays back in %d crafts)", payback) or "")
		elseif teacher then
			add("Learn: %s (no price seen)", teacher.name)
		elseif how then
			add("Learn: %s", how)
		end
		if not row.seen then add("Not seen in the game yet: it may not be obtainable.") end
	end

	add("Reagents:")
	for _, line in ipairs(result.reagents) do
		local item = Recipes.Item(line.item)
		local name = item and item.name or ("item " .. line.item)
		if line.unit then
			local note = SOURCE_TEXT[line.source] or line.source
			if line.source == "auction" then
				note = note .. verdict(line.unit, History.Normal(history, line.item, today, List.NORMAL_SPAN))
			end
			add("  %d x %s: %s (%s)", line.count, name, Format.Money(line.total), note)
		else
			add("  %d x %s: no price", line.count, name)
		end
	end
	add("Cost: %s", Format.Money(result.cost))

	if result.sellTo == "auction" then
		local normal = History.Normal(history, recipe.item, today, List.NORMAL_SPAN)
		local price = AuctionatorSource.Price(recipe.item)
		add("Sells: %s on the AH after the cut%s", Format.Money(result.value), verdict(price, normal))
		if normal then add("  normal price %s each", Format.Money(normal)) end
		add("  listed %d of the last %d days%s", row.days, List.SALES_SPAN,
			row.available and string.format(", about %d up", math.floor(row.available + 0.5)) or "")
	elseif result.sellTo == "vendor" then
		add("Sells: %s to a vendor%s", Format.Money(result.value),
			Recipes.Item(recipe.item) and Recipes.Item(recipe.item).bindOnPickup and " (binds on pickup)" or "")
	else
		add("Sells: no price")
	end
	if result.profit then
		add("Profit: %s (%s)", Format.Money(result.profit), Format.Percent(result.margin))
	end
	return lines
end
