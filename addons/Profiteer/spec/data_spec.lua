-- Checks the generated recipe data loads and prices real recipes sensibly.
local loadAddon = require("addon")

describe("Profiteer data", function()
	local ns

	setup(function()
		ns = loadAddon("Profiteer", { "Data/Recipes.lua", "Data/Items.lua", "Model/Recipes.lua", "Model/Calculator.lua" })
	end)

	it("comes from a real build", function()
		assert.matches("^%d+%.%d+%.%d+%.%d+$", ns.Data.BUILD)
		assert.is_true(#ns.Recipes.All() > 1000)
	end)

	it("knows vendor prices per item", function()
		assert.are.equal(500, ns.Recipes.Item(8925).vendorBuy)   -- Crystal Vial, 5s
		assert.are.equal(4, ns.Recipes.Item(3371).vendorBuy)     -- Empty Vial
	end)

	it("has every reagent and output in the item table", function()
		for _, recipe in ipairs(ns.Recipes.All()) do
			assert.is_truthy(ns.Recipes.Item(recipe.item), "output of " .. recipe.spell)
			for _, reagent in ipairs(recipe.reagents) do
				assert.is_truthy(ns.Recipes.Item(reagent.item), "reagent of " .. recipe.spell)
			end
		end
	end)

	it("prices a real recipe with vendor reagents", function()
		local calc = ns.Calculator.New({
			recipes = ns.Recipes,
			auction = function(item) return ({ [2447] = 10, [2449] = 20, [3382] = 200 })[item] end,
			vendorBuy = function(item) return ns.Recipes.Item(item).vendorBuy end,
		})
		-- Weak Troll's Blood Elixir: Peacebloom, 2 Earthroot, Empty Vial (vendor, 4c)
		local result = calc:Evaluate(ns.Recipes.Get(3170))
		assert.are.equal(10 + 40 + 4, result.cost)
	end)
end)
