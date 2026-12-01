-- What a craft costs and what it makes. Pure maths: prices come in through
-- functions, so it can be tested without the game.
--
--   local calc = ns.Calculator.New({
--       recipes    = ns.Recipes,            -- Get / ByItem
--       auction    = function(item) end,    -- unit price on the AH, or nil
--       vendorBuy  = function(item) end,    -- unit price at a vendor, or nil
--       vendorSell = function(item) end,    -- what a vendor pays for one, or nil
--       bindOnPickup = function(item) end,  -- true if it can't be sold on the AH
--       canCraft   = function(recipe) end,  -- optional: limit crafting reagents
--       yield      = function(recipe) end,  -- optional: items per craft (default recipe.count)
--       craftReagents = true,               -- price reagents at their craft cost if cheaper
--       minAuction = function() end,        -- optional: an AH price under this isn't worth
--                                           -- listing at; a vendor takes the output instead
--       ahCut = 0.05,
--   })
--   local result = calc:Evaluate(recipe)
local _, ns = ...

local Calculator = {}
ns.Calculator = Calculator

local DEFAULT_AH_CUT = 0.05

local Calc = {}
Calc.__index = Calc

local function none() return nil end

function Calculator.New(opts)
	local calc = setmetatable({}, Calc)
	calc.recipes = opts.recipes
	calc.auction = opts.auction or none
	calc.vendorBuy = opts.vendorBuy or none
	calc.vendorSell = opts.vendorSell or none
	calc.bindOnPickup = opts.bindOnPickup or none
	calc.canCraft = opts.canCraft or function() return true end
	calc.yield = opts.yield or function(recipe) return recipe.count end
	calc.craftReagents = opts.craftReagents ~= false
	calc.ahCut = opts.ahCut or DEFAULT_AH_CUT
	calc.minAuction = opts.minAuction or function() return 0 end
	calc.memo = {}        -- item -> { cost, source, recipe } or false
	calc.visiting = {}    -- items whose cost is being worked out (breaks loops)
	return calc
end

-- The cheapest way to get one of an item: buy it on the AH, buy it from a
-- vendor, or craft it. Returns cost, source ("auction", "vendor", "craft")
-- and, for "craft", the recipe; nil when nothing gives it a price.
function Calc:UnitCost(item)
	local known = self.memo[item]
	if known ~= nil then
		if not known then return nil end
		return known.cost, known.source, known.recipe
	end
	if self.visiting[item] then return nil end   -- a loop: A needs B needs A
	self.visiting[item] = true

	local best = nil
	local function consider(cost, source, recipe)
		if cost and (not best or cost < best.cost) then
			best = { cost = cost, source = source, recipe = recipe }
		end
	end
	consider(self.auction(item), "auction")
	consider(self.vendorBuy(item), "vendor")
	if self.craftReagents then
		for _, recipe in ipairs(self.recipes.ByItem(item)) do
			if self.canCraft(recipe) then
				local cost = self:CraftCost(recipe)
				consider(cost and cost / self.yield(recipe), "craft", recipe)
			end
		end
	end

	self.visiting[item] = nil
	-- Don't remember a result found while a loop was cut short higher up;
	-- it may be missing a cheaper route.
	if not next(self.visiting) then
		self.memo[item] = best or false
	end
	if not best then return nil end
	return best.cost, best.source, best.recipe
end

-- Total cost of one craft's reagents, plus the items without a price.
function Calc:CraftCost(recipe)
	local total, missing = 0, nil
	for _, reagent in ipairs(recipe.reagents) do
		local unit = self:UnitCost(reagent.item)
		if unit then
			total = total + unit * reagent.count
		else
			missing = missing or {}
			missing[#missing + 1] = reagent.item
		end
	end
	if missing then return nil, missing end
	return total, nil
end

-- Everything about one recipe's profit, per craft:
--   cost, missing      reagent cost (nil and the unpriced items if any)
--   reagents           { item, count, unit, source, total } for each reagent
--   auctionValue       what the output sells for on the AH, after the cut
--   vendorValue        what a vendor pays for the output
--   value, sellTo      the better of the two and where ("auction" / "vendor"); a vendor
--                      when the AH price is under minAuction (and a vendor buys it)
--   cheap              true when the AH price is under minAuction
--   profit, margin     value - cost, and profit / cost
function Calc:Evaluate(recipe)
	local result = { recipe = recipe, reagents = {} }

	local cost, missing = 0, nil
	for _, reagent in ipairs(recipe.reagents) do
		local unit, source = self:UnitCost(reagent.item)
		local line = { item = reagent.item, count = reagent.count, unit = unit, source = source }
		if unit then
			line.total = unit * reagent.count
			cost = cost + line.total
		else
			missing = missing or {}
			missing[#missing + 1] = reagent.item
		end
		result.reagents[#result.reagents + 1] = line
	end
	result.cost = not missing and cost or nil
	result.missing = missing

	local item, count = recipe.item, self.yield(recipe)
	result.count = count
	if not self.bindOnPickup(item) then
		local price = self.auction(item)
		result.auctionValue = price and price * count * (1 - self.ahCut)
		result.cheap = price and price < (self.minAuction() or 0) or nil
	end
	local sell = self.vendorSell(item)
	result.vendorValue = sell and sell * count
	local auctionCounts = result.auctionValue and not (result.cheap and result.vendorValue)
	if auctionCounts and (not result.vendorValue or result.auctionValue >= result.vendorValue) then
		result.value, result.sellTo = result.auctionValue, "auction"
	elseif result.vendorValue then
		result.value, result.sellTo = result.vendorValue, "vendor"
	end

	if result.cost and result.value then
		result.profit = result.value - result.cost
		result.margin = result.cost > 0 and result.profit / result.cost or nil
	end
	return result
end
