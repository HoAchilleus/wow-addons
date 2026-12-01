local loadAddon = require("addon")

-- Copper prices, to keep the numbers readable.
local AH = {
	[2447] = 10,     -- Peacebloom
	[2449] = 20,     -- Earthroot
	[3371] = 50,     -- Empty Vial, cheaper at a vendor
	[3382] = 200,    -- Weak Troll's Blood Elixir
	[2840] = 30,     -- Copper Bar, cheaper to smelt
	[2770] = 10,     -- Copper Ore
	[2589] = 15,     -- Linen Cloth
}
local VENDOR_BUY = { [3371] = 4 }
local VENDOR_SELL = { [3382] = 6, [7000] = 500, [2862] = 1 }

local function data()
	return {
		Professions = { [171] = "Alchemy", [186] = "Mining", [164] = "Blacksmithing" },
		Recipes = {
			[3170] = { 171, 3382, 1, 60, 100, 2447, 1, 2449, 2, 3371, 1 },    -- elixir
			[2657] = { 186, 2840, 1, 25, 47, 2770, 1 },                         -- smelt copper
			[2660] = { 164, 2862, 1, 15, 35, 2840, 1 },                         -- sharpening stone
			[3100] = { 164, 7000, 2, 1, 50, 2840, 2, 2589, 1 },                 -- BoP, yields 2
			[9000] = { 171, 9001, 1, 1, 10, 9002, 1 },                          -- 9001 <- 9002
			[9003] = { 171, 9002, 1, 1, 10, 9001, 1 },                          -- 9002 <- 9001
			[9004] = { 171, 9005, 1, 1, 10, 4242, 1 },                          -- unpriced reagent
		},
		Items = {
			[3382] = { "Weak Troll's Blood Elixir", 1, 0, 6, false },
			[3371] = { "Empty Vial", 1, 0, 1, 4 },
			[7000] = { "Bound Thing", 2, 1, 500, false },
		},
	}
end

describe("Profiteer", function()
	local ns, Recipes, Calculator

	before_each(function()
		ns = loadAddon("Profiteer", { "Model/Recipes.lua", "Model/Calculator.lua" })
		ns.Data = data()
		Recipes, Calculator = ns.Recipes, ns.Calculator
	end)

	local function newCalc(opts)
		opts = opts or {}
		opts.recipes = Recipes
		opts.auction = opts.auction or function(item) return AH[item] end
		opts.vendorBuy = opts.vendorBuy or function(item) return VENDOR_BUY[item] end
		opts.vendorSell = function(item) return VENDOR_SELL[item] end
		opts.bindOnPickup = function(item)
			local info = Recipes.Item(item)
			return info and info.bindOnPickup
		end
		return Calculator.New(opts)
	end

	describe("Recipes", function()
		it("unpacks a recipe", function()
			local r = Recipes.Get(3170)
			assert.are.same({ 171, 3382, 1, 60, 100 }, { r.profession, r.item, r.count, r.yellow, r.grey })
			assert.are.same({ { item = 2447, count = 1 }, { item = 2449, count = 2 }, { item = 3371, count = 1 } },
				r.reagents)
		end)

		it("returns nil for unknown spells", function()
			assert.is_nil(Recipes.Get(1))
		end)

		it("finds recipes by the item they make", function()
			assert.are.equal(2657, Recipes.ByItem(2840)[1].spell)
			assert.are.same({}, Recipes.ByItem(2589))
		end)

		it("lists every recipe", function()
			assert.are.equal(7, #Recipes.All())
		end)

		it("reads item facts", function()
			local vial = Recipes.Item(3371)
			assert.are.equal("Empty Vial", vial.name)
			assert.are.equal(4, vial.vendorBuy)
			assert.is_false(vial.bindOnPickup)
			assert.is_nil(Recipes.Item(3382).vendorBuy)
			assert.is_true(Recipes.Item(7000).bindOnPickup)
		end)
	end)

	describe("UnitCost", function()
		it("uses the AH price", function()
			assert.are.same({ 10, "auction" }, { newCalc():UnitCost(2447) })
		end)

		it("uses the vendor when it's cheaper than the AH", function()
			assert.are.same({ 4, "vendor" }, { newCalc():UnitCost(3371) })
		end)

		it("crafts a reagent when that's cheapest", function()
			local cost, source, recipe = newCalc():UnitCost(2840)
			assert.are.same({ 10, "craft", 2657 }, { cost, source, recipe.spell })
		end)

		it("can be told not to craft reagents", function()
			assert.are.same({ 30, "auction" }, { newCalc({ craftReagents = false }):UnitCost(2840) })
		end)

		it("only crafts recipes canCraft allows", function()
			local calc = newCalc({ canCraft = function(r) return r.spell ~= 2657 end })
			assert.are.same({ 30, "auction" }, { calc:UnitCost(2840) })
		end)

		it("returns nil when nothing prices an item", function()
			assert.is_nil(newCalc():UnitCost(4242))
		end)

		it("survives recipes that make each other", function()
			assert.is_nil(newCalc():UnitCost(9001))
		end)
	end)

	describe("Evaluate", function()
		it("works out profit after the AH cut", function()
			local r = newCalc():Evaluate(Recipes.Get(3170))
			-- 10 + 2*20 + 4 = 54 cost; 200 * 0.95 = 190 value
			assert.are.equal(54, r.cost)
			assert.are.equal(190, r.value)
			assert.are.equal("auction", r.sellTo)
			assert.are.equal(136, r.profit)
			assert.are.near(136 / 54, r.margin, 1e-9)
			assert.are.equal("vendor", r.reagents[3].source)
			assert.are.equal(40, r.reagents[2].total)
		end)

		it("prices bind-on-pickup output at the vendor only", function()
			local r = newCalc():Evaluate(Recipes.Get(3100))
			-- reagents: 2 bars crafted at 10 each + linen 15 = 35; yields 2 x 500
			assert.is_nil(r.auctionValue)
			assert.are.equal(1000, r.vendorValue)
			assert.are.equal("vendor", r.sellTo)
			assert.are.equal(965, r.profit)
		end)

		it("sells to a vendor when that pays more", function()
			local r = newCalc():Evaluate(Recipes.Get(2660))
			assert.is_nil(r.auctionValue)
			assert.are.equal(1, r.value)
			assert.are.equal(-9, r.profit)
		end)

		it("reports missing reagent prices instead of a profit", function()
			local r = newCalc():Evaluate(Recipes.Get(9004))
			assert.is_nil(r.cost)
			assert.is_nil(r.profit)
			assert.are.same({ 4242 }, r.missing)
		end)
	end)

	describe("the lowest AH price worth listing at", function()
		it("sells the output to a vendor when its AH price is under it", function()
			local result = newCalc({ minAuction = function() return 500 end }):Evaluate(Recipes.Get(3170))
			assert.are.same({ "vendor", 6, true }, { result.sellTo, result.value, result.cheap })
		end)

		it("still sells on the AH what a vendor won't buy", function()
			local result = newCalc({ minAuction = function() return 500 end }):Evaluate(Recipes.Get(2657))
			assert.are.same({ "auction", true }, { result.sellTo, result.cheap })
		end)
	end)
end)
