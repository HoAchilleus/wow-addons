-- Connects the calculator to real prices: Auctionator for the auction house,
-- learned and known vendor prices, and what the game showed about yields.
local _, ns = ...

local Prices = {}
ns.Prices = Prices

local Recipes, Seen, Vendor, AuctionatorSource = ns.Recipes, ns.Seen, ns.Vendor, ns.AuctionatorSource

-- A calculator using live prices. `opts.reagentRecipes` limits which recipes
-- may make reagents: "all", "seen" (default) or "known".
function Prices.NewCalculator(opts)
	opts = opts or {}
	local which = opts.reagentRecipes or "seen"
	return ns.Calculator.New({
		recipes = Recipes,
		auction = AuctionatorSource.Price,
		vendorBuy = function(item) return Vendor.Buy(ProfiteerDB.vendor, item) end,
		vendorSell = function(item)
			local info = Recipes.Item(item)
			return info and info.vendorSell
		end,
		bindOnPickup = function(item)
			local info = Recipes.Item(item)
			return info and info.bindOnPickup
		end,
		yield = Seen.Yield,
		minAuction = opts.minAuction,
		canCraft = function(recipe)
			if which == "known" then return Seen.KnownByAnyone(recipe.spell) end
			if which == "seen" then return Seen.IsSeen(recipe.spell) end
			return true
		end,
	})
end

-- What it costs to learn a recipe, the cheapest way seen: the trainer's fee,
-- or its recipe item from a merchant or the auction house. Returns cost and
-- where ("trainer", "vendor", "auction"), or nil.
function Prices.LearnCost(recipe)
	local best, from
	local function consider(cost, source)
		if cost and (not best or cost < best) then best, from = cost, source end
	end
	local stored = ProfiteerDB.recipes[recipe.spell]
	consider(stored and stored.cost, "trainer")
	local item = Recipes.TaughtBy(recipe.spell)
	if item then
		local learned = ProfiteerDB.vendor[item]
		consider(learned and learned.price, "vendor")
		consider(AuctionatorSource.Price(item), "auction")
	end
	return best, from
end

-- Every recipe passing `filter(recipe)`, evaluated and sorted by profit
-- (recipes without a profit last).
function Prices.Rank(calc, filter)
	local results = {}
	for _, recipe in ipairs(Recipes.All()) do
		if not filter or filter(recipe) then
			results[#results + 1] = calc:Evaluate(recipe)
		end
	end
	table.sort(results, function(a, b)
		if a.profit and b.profit then
			if a.profit ~= b.profit then return a.profit > b.profit end
		elseif a.profit or b.profit then
			return a.profit ~= nil
		end
		return a.recipe.spell < b.recipe.spell
	end)
	return results
end
