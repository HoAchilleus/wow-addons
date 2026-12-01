-- What to do with an item: sell it on the AH, sell it to a vendor, or use it
-- in a recipe one of your characters knows. Compares what one of it brings
-- each way.
--
--   auction  its AH price after the cut (not for bind-on-pickup items)
--   vendor   what a vendor pays
--   craft    for each known recipe using it: what the craft sells for, less
--            the other reagents' cost, per one of this item
local _, ns = ...
local Recipes, Seen, Prices, AuctionatorSource, Events = ns.Recipes, ns.Seen, ns.Prices, ns.AuctionatorSource, ns.Events

local Advice = {}
ns.Advice = Advice

local AH_CUT = 0.05

-- A calculator on current prices, rebuilt when prices change.
local calc
function Advice.Calculator()
	calc = calc or Prices.NewCalculator({ reagentRecipes = "known" })
	return calc
end
Events.On(Events.PRICES_UPDATED, function() calc = nil end)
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

-- What one of `item` adds to a craft of `recipe`, or nil without prices.
local function craftValue(c, recipe, item)
	local result = c:Evaluate(recipe)
	if not (result.value and result.cost) then return nil end
	for _, line in ipairs(result.reagents) do
		if line.item == item and line.total then
			local others = result.cost - line.total
			return (result.value - others) / line.count
		end
	end
	return nil
end

-- The options for one of `item`, best first:
--   { { how = "auction" | "vendor" | "craft", value, recipe }, ... }
-- with .best the first. Crafting counts recipes one of your characters knows.
-- .learn is a recipe nobody knows yet (but the game has shown exists) that
-- would get more from the item than any of those, if there is one:
--   { recipe, value (per item), profit (per craft), cost (to learn, or nil), from }
function Advice.For(item, c)
	c = c or Advice.Calculator()
	local options = {}
	if not bindsOnPickup(item) then
		local price = AuctionatorSource.Price(item)
		if price then options[#options + 1] = { how = "auction", value = price * (1 - AH_CUT) } end
	end
	local sell = vendorPrice(item)
	if sell then options[#options + 1] = { how = "vendor", value = sell } end
	local bestCraft, bestLearn
	for _, recipe in ipairs(Recipes.UsedIn(item)) do
		local known = Seen.KnownByAnyone(recipe.spell)
		if known or Seen.IsSeen(recipe.spell) then
			local value = craftValue(c, recipe, item)
			if value and known and (not bestCraft or value > bestCraft.value) then
				bestCraft = { how = "craft", value = value, recipe = recipe }
			elseif value and not known and (not bestLearn or value > bestLearn.value) then
				bestLearn = { recipe = recipe, value = value }
			end
		end
	end
	if bestCraft then options[#options + 1] = bestCraft end
	table.sort(options, function(a, b) return a.value > b.value end)
	options.best = options[1]
	if bestLearn and (not options.best or bestLearn.value > options.best.value) then
		bestLearn.profit = c:Evaluate(bestLearn.recipe).profit
		bestLearn.cost, bestLearn.from = Prices.LearnCost(bestLearn.recipe)
		options.learn = bestLearn
	end
	return options
end
