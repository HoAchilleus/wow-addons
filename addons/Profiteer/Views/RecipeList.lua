-- What the browser's Crafts and Cooldowns tabs show: the recipe rows
-- (filtered and sorted) and the details of a picked recipe. No frames here,
-- so it's tested without a UI.
local _, ns = ...

local RecipeList = {}
ns.RecipeList = RecipeList

local Recipes, Seen, History, Store, Prices, Format, Sheet, AuctionatorSource =
	ns.Recipes, ns.Seen, ns.History, ns.Store, ns.Prices, ns.Format, ns.Sheet, ns.AuctionatorSource

RecipeList.SALES_SPAN = 14    -- days the "listed" figure covers
RecipeList.NORMAL_SPAN = 7    -- days the normal price is taken over
RecipeList.CHEAP = 0.9        -- under 90% of normal is cheap
RecipeList.DEAR = 1.1         -- over 110% of normal is dear

-- Characters that know a recipe, as names without the server.
function RecipeList.KnownBy(spell)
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
function RecipeList.Rows(calc, opts)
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
				local sales = History.Stats(history, recipe.item, today, RecipeList.SALES_SPAN)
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
				local placed = Recipes.PlacedStation(recipe.spell)
				if placed then
					local row = rows[#rows]
					row.placed = placed
					row.stationCost, row.stationFrom = calc:UnitCost(placed.item)
				end
			end
		end
	end
	return rows
end

-- Sorts rows by `key`; numbers biggest first unless `ascending`, text A-Z
-- unless `ascending` is false. Rows without a value go last either way.
-- Something to order rows by when the sort key ties: the recipe, the
-- transaction's time, or the item.
local function tiebreak(row)
	return row.recipe and row.recipe.spell or row.event and row.event.t or row.item or 0
end

function RecipeList.Sort(rows, key, ascending)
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

-- Today's price against the normal one: ("cheap -20%", "good"), ("dear +15%",
-- "bad"), or nil when it's about normal or unknown.
local function verdict(price, normal)
	if not (price and normal and normal > 0) then return nil end
	local ratio = price / normal
	if ratio < RecipeList.CHEAP then
		return string.format("cheap -%d%%", math.floor((1 - ratio) * 100 + 0.5)), "good"
	end
	if ratio > RecipeList.DEAR then
		return string.format("dear +%d%%", math.floor((ratio - 1) * 100 + 0.5)), "bad"
	end
	return nil
end

local SOURCE_TEXT = { auction = "AH", vendor = "vendor", craft = "crafted" }

local function joined(parts, separator)
	local out = {}
	for _, part in ipairs(parts) do
		if part and part ~= "" then out[#out + 1] = part end
	end
	return table.concat(out, separator or " · ")
end

-- How many crafts the reagents in your bags make, or nil without the game.
function RecipeList.CraftsInBags(recipe)
	if not (C_Item and C_Item.GetItemCount) then return nil end
	local crafts
	for _, reagent in ipairs(recipe.reagents) do
		local n = math.floor((C_Item.GetItemCount(reagent.item) or 0) / reagent.count)
		crafts = math.min(crafts or n, n)
	end
	return crafts or 0
end

local STATION_FROM = { auction = "AH", vendor = "vendor", craft = "to make" }

-- A station you place yourself (an Alchemy Laboratory) costs its mats each
-- time, shared by everything made while it stands: how many crafts cover it,
-- and what the mats in your bags make after paying for it.
function RecipeList.StationLines(sheet, row)
	local placed, cost, profit = row.placed, row.stationCost, row.profit
	local lab = Recipes.Item(placed.item)
	sheet:Header(row.station)
	local lasts = "lasts ~" .. Format.Duration(placed.lasts)
	if not cost then
		sheet:Row("Each one", "-", { tone = "muted", note = joined({ lab and lab.name, "no price", lasts }) })
		return
	end
	sheet:Row("Each one", Format.Money(cost), { note = joined({ lab and lab.name,
		STATION_FROM[row.stationFrom] or row.stationFrom, lasts }) })
	if not (profit and profit > 0) then return end
	local crafts = math.ceil(cost / profit)
	sheet:Row("Worth it from", crafts .. (crafts == 1 and " craft" or " crafts"), { note = "covers the " .. row.station })
	local inBags = RecipeList.CraftsInBags(row.recipe)
	if inBags == nil then return end
	if inBags == 0 then
		sheet:Row("Your bags make", "none", { tone = "muted" })
		return
	end
	local total = inBags * profit - cost
	sheet:Row("Your bags make", inBags .. (inBags == 1 and " craft" or " crafts"), {
		note = Format.Money(total / inBags) .. " each after the " .. row.station, noteTone = Sheet.Tone(total) })
	sheet:Row("Batch profit", Format.Money(total), { tone = Sheet.Tone(total) })
end

-- The details panel for a recipe row, as a Sheet.
function RecipeList.Details(row)
	local recipe, result = row.recipe, row.result
	local history, today = Store.History(), Store.Today()
	local count = result.count == math.floor(result.count) and tostring(result.count)
		or string.format("%.1f", result.count)
	local sheet = Sheet.New(row.name, row.quality)
	sheet:Subtitle(joined({ row.profession, "makes " .. count, row.station }))

	sheet:Header("Profit")
	if result.profit then
		sheet:Row("Profit", Format.Money(result.profit), { tone = Sheet.Tone(result.profit), big = true,
			note = Format.Percent(result.margin) })
	else
		sheet:Row("Profit", "-", { tone = "muted", big = true, note = "missing prices" })
	end
	local item = Recipes.Item(recipe.item)
	if result.sellTo == "auction" then
		local note, tone = verdict(AuctionatorSource.Price(recipe.item),
			History.Normal(history, recipe.item, today, RecipeList.NORMAL_SPAN))
		sheet:Row("Sells for", Format.Money(result.value), { note = joined({ "AH after cut", note }), noteTone = tone })
	elseif result.sellTo == "vendor" then
		sheet:Row("Sells for", Format.Money(result.value),
			{ note = joined({ "vendor", item and item.bindOnPickup and "binds on pickup" }) })
	else
		sheet:Row("Sells for", "-", { tone = "muted", note = "no price" })
	end
	sheet:Row("Cost", result.cost and Format.Money(result.cost) or "-")

	sheet:Header("Reagents")
	for _, line in ipairs(result.reagents) do
		local reagent = Recipes.Item(line.item)
		local label = line.count .. "x " .. (reagent and reagent.name or ("item " .. line.item))
		if line.unit then
			local note, tone
			if line.source == "auction" then
				note, tone = verdict(line.unit, History.Normal(history, line.item, today, RecipeList.NORMAL_SPAN))
			end
			-- The figure is for all of them: say what one costs when there's more.
			local each = line.count > 1 and (Format.Money(line.unit) .. " each") or nil
			sheet:Row(label, Format.Money(line.total),
				{ note = joined({ SOURCE_TEXT[line.source] or line.source, each, note }), noteTone = tone })
		else
			sheet:Row(label, "-", { tone = "bad", note = "no price" })
		end
	end

	if row.placed then RecipeList.StationLines(sheet, row) end

	if result.sellTo == "auction" then
		sheet:Header("Market")
		local normal = History.Normal(history, recipe.item, today, RecipeList.NORMAL_SPAN)
		sheet:Row("Normal price", normal and Format.Money(normal) or "-", { note = "each, 7-day median" })
		sheet:Row("Listed", row.days .. "/" .. RecipeList.SALES_SPAN .. " days",
			{ note = row.available and string.format("~%d up", math.floor(row.available + 0.5)) or nil })
	end

	sheet:Header("Recipe")
	if row.cooldown then
		sheet:Row("Cooldown", Format.Duration(row.cooldown),
			{ note = row.cooldownGroup and ("shared: " .. row.shared) or nil, noteTone = "gold" })
	end
	local knownBy = RecipeList.KnownBy(recipe.spell)
	if #knownBy > 0 then
		sheet:Row("Known by", table.concat(knownBy, ", "), { tone = "good" })
		return sheet
	end
	local stored = ProfiteerDB.recipes[recipe.spell]
	local learnCost, from = Prices.LearnCost(recipe)
	local taughtBy = Recipes.TaughtBy(recipe.spell)
	local teacher = taughtBy and Recipes.Item(taughtBy)
	local skill = stored and stored.learn and ("skill " .. stored.learn) or nil
	if learnCost then
		local where = from == "trainer" and "trainer"
			or joined({ teacher and teacher.name, from == "auction" and "AH" or "vendor" })
		sheet:Row("Learn", Format.Money(learnCost), { tone = "gold", note = joined({ where, skill }) })
		if row.profit and row.profit > 0 then
			local crafts = math.ceil(learnCost / row.profit)
			sheet:Row("Pays back", crafts .. (crafts == 1 and " craft" or " crafts"))
		end
	else
		sheet:Row("Learn", "-", { tone = "muted",
			note = joined({ teacher and teacher.name or "trainer", skill, "no price seen" }) })
	end
	if not row.seen then sheet:Note("Not seen in the game yet: may not be obtainable", "bad") end
	return sheet
end
