-- What to do with an item: sell it on the AH, sell it to a vendor, or use it
-- in a recipe one of your characters knows. Compares what one of it brings
-- each way.
--
--   auction  its AH price after the cut (not for bind-on-pickup items)
--   vendor   what a vendor pays
--   craft    for each known recipe using it: what the craft sells for, less
--            the other reagents, per one of this item. The other reagents
--            count at what replacing them costs; one you can't get more of
--            (not on the AH, at a vendor, or craftable) counts at its best
--            use elsewhere, so a craft that would spend it gives way to the
--            next best option when that use is worth more.
local _, ns = ...
local Recipes, Seen, Prices, AuctionatorSource, Events, Store =
	ns.Recipes, ns.Seen, ns.Prices, ns.AuctionatorSource, ns.Events, ns.Store

local Advice = {}
ns.Advice = Advice

local AH_CUT = 0.05

-- A calculator on current prices, rebuilt when prices change.
local calc
function Advice.Calculator()
	calc = calc or Prices.NewCalculator({
		reagentRecipes = "known",
		minAuction = function() return Advice.MinAuction() end,   -- crafts sell what they make the same way
	})
	return calc
end
Events.On(Events.PRICES_UPDATED, function() calc = nil end)
Events.On(Events.AH_PRICE_CHANGED, function() calc = nil end)
Events.On(Events.LEDGER_UPDATED, function() calc = nil end)

local function bindsOnPickup(item)
	local info = Recipes.Item(item)
	if info then return info.bindOnPickup end
	if C_Item and C_Item.GetItemInfo then
		return select(14, C_Item.GetItemInfo(item)) == 1
	end
	return false
end

local function vendorPrice(item)
	local info = Recipes.Item(item)
	if info then return info.vendorSell end
	if C_Item and C_Item.GetItemInfo then
		local price = select(11, C_Item.GetItemInfo(item))
		if price and price > 0 then return price end
	end
	return nil
end

-- How far crafting values look through other recipes: an item's value in a
-- craft depends on its fellow reagents' best uses, which can depend on
-- theirs. Two recipes deep covers the game's chains and keeps tooltips quick.
Advice.DEPTH = 2

-- What one of an item brings sold: on the AH after the cut, or to a vendor
-- (the vendor when the AH price is under the minimum worth listing at).
local function marketValue(item)
	local best = vendorPrice(item)
	if not bindsOnPickup(item) then
		local price = AuctionatorSource.Price(item)
		local cheap = price and best and price < Advice.MinAuction()
		if price and not cheap and (not best or price * (1 - AH_CUT) > best) then best = price * (1 - AH_CUT) end
	end
	return best
end

local craftValue

-- The most one of `item` brings, other than in recipe `exclude`: sold, or
-- (looking `depth` recipes on) crafted with a recipe one of your characters
-- knows. `memo` keeps results within one piece of advice.
local function bestUse(c, item, exclude, depth, memo)
	local key = item .. ":" .. (exclude and exclude.spell or 0) .. ":" .. depth
	if memo[key] ~= nil then return memo[key] or nil end
	memo[key] = false   -- while working it out: a loop back here counts as no value
	local best = marketValue(item)
	if depth > 0 then
		for _, recipe in ipairs(Recipes.UsedIn(item)) do
			if recipe ~= exclude and Seen.KnownByAnyone(recipe.spell) then
				local value = craftValue(c, recipe, item, depth, memo)
				if value and (not best or value > best) then best = value end
			end
		end
	end
	memo[key] = best or false
	return best
end

-- What one of `item` adds to a craft of `recipe`: what the craft sells for,
-- less its other reagents. A reagent you can get more of (on the AH, from a
-- vendor, or by crafting it) costs what replacing it does: if it's better
-- used elsewhere, you'd buy another for that. One you can't get more of
-- costs its own best use elsewhere (sold, or in another recipe you know),
-- since spending it here gives that up. Nil without prices.
function craftValue(c, recipe, item, depth, memo)
	local result = c:Evaluate(recipe)
	if not result.value then return nil end
	local others, count = 0, nil
	for _, line in ipairs(result.reagents) do
		if line.item == item then
			count = line.count
		else
			local unit = line.unit or bestUse(c, line.item, recipe, depth - 1, memo)
			if not unit then return nil end
			others = others + unit * line.count
		end
	end
	if not count then return nil end
	return (result.value - others) / count
end

-- The lowest AH price worth listing an item at (the minAuction setting).
function Advice.MinAuction()
	local db = Store.DB()
	return db and db.settings.minAuction or 0
end

-- The options for one of `item`, best first:
--   { { how = "auction" | "vendor" | "craft", value, recipe, price, cheap }, ... }
-- with .best the first. Crafting counts recipes one of your characters knows.
-- The AH is only the best when its price is at least Advice.MinAuction() (or
-- there's nothing else): selling cheap things there isn't worth the bother.
-- It's still listed, marked .cheap, and a craft still has to beat it: one that
-- brings less than simply listing the item is never the best.
-- .learn is a recipe nobody knows yet (but the game has shown exists) that
-- would get more from the item than any of those, if there is one:
--   { recipe, value (per item), profit (per craft), cost (to learn, or nil), from }
-- `bound` says this copy is soulbound (an equipped BoE, say): no AH for it.
function Advice.For(item, c, bound)
	c = c or Advice.Calculator()
	local options = {}
	if not bound and not bindsOnPickup(item) then
		local price = AuctionatorSource.Price(item)
		if price then
			options[#options + 1] = { how = "auction", value = price * (1 - AH_CUT), price = price,
				cheap = price < Advice.MinAuction() or nil }
		end
	end
	local sell = vendorPrice(item)
	if sell then options[#options + 1] = { how = "vendor", value = sell } end
	local bestCraft, bestLearn
	local memo = {}
	for _, recipe in ipairs(Recipes.UsedIn(item)) do
		local known = Seen.KnownByAnyone(recipe.spell)
		if known or Seen.IsSeen(recipe.spell) then
			local value = craftValue(c, recipe, item, Advice.DEPTH, memo)
			if value and known and (not bestCraft or value > bestCraft.value) then
				bestCraft = { how = "craft", value = value, recipe = recipe, sellTo = c:Evaluate(recipe).sellTo }
			elseif value and not known and (not bestLearn or value > bestLearn.value) then
				bestLearn = { recipe = recipe, value = value }
			end
		end
	end
	if bestCraft then options[#options + 1] = bestCraft end
	table.sort(options, function(a, b) return a.value > b.value end)
	local most, auction = options[1], nil
	for i, option in ipairs(options) do
		if option.how == "auction" then auction = option end
		local beaten = option.how == "craft" and auction
		if not option.cheap and not beaten then
			table.insert(options, 1, table.remove(options, i))
			break
		end
	end
	options.best = options[1]
	if bestLearn and (not options.best or bestLearn.value > most.value) then
		bestLearn.profit = c:Evaluate(bestLearn.recipe).profit
		bestLearn.cost, bestLearn.from = Prices.LearnCost(bestLearn.recipe)
		options.learn = bestLearn
	end
	return options
end

-- What to list one of a crafted item at to get back the gold paid for its
-- mats, after the AH cut (averaged over the crafted ones the ledger holds):
--   { price, count, est, auction (the AH price now, or nil) }
-- Nil when none were crafted, the mats were all free, or it can't be listed.
function Advice.BreakEven(item)
	if bindsOnPickup(item) then return nil end
	local cash, count, est = ns.Ledger.CraftedCost(item)
	if not cash or cash <= 0 then return nil end
	-- Rounded up; the tiny allowance keeps 95 / 0.95 from becoming 101.
	local price = math.ceil(cash / (1 - AH_CUT) - 1e-6)
	return { price = price, count = count, est = est, auction = AuctionatorSource.Price(item) }
end
