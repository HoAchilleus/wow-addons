-- The profit browser's rows, sorting and details text, against the real data.
local wow = require("wow")
local loadAddon = require("addon")

local NOW = 1890000000
local DAY0 = os.time({ year = 2020, month = 1, day = 1, hour = 0 })
local TODAY = math.floor((NOW - DAY0) / 86400)

local ELIXIR = 3170       -- Minor Troll's Blood Elixir: Peacebloom, 2 Earthroot, Empty Vial
local WIZARD_OIL = 25124  -- taught by Formula: Minor Wizard Oil (20758)
local FORMULA = 20758

local AH = { [2447] = 10, [2449] = 20, [3382] = 200, [FORMULA] = 500 }

describe("Profiteer list", function()
	local ns, List, calc

	before_each(function()
		wow.reset({
			time = function(t) return t and os.time(t) or NOW end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Auctionator")
		_G.Auctionator = {
			API = { v1 = { GetAuctionPriceByItemID = function(_, item) return AH[item] end } },
			Database = { GetPriceHistory = function() return {} end },
			State = { CurrentRealm = "PvE Horde" },
		}
		ns = loadAddon("Profiteer")
		wow.fire("ADDON_LOADED", "Profiteer")
		List = ns.RecipeList
		calc = ns.Prices.NewCalculator({ reagentRecipes = "all" })
	end)

	local function know(spell, who)
		ProfiteerDB.characters[who or "Crafter-5106"] = ProfiteerDB.characters[who or "Crafter-5106"] or { known = {} }
		ProfiteerDB.characters[who or "Crafter-5106"].known[spell] = true
	end

	describe("Rows", function()
		it("shows only seen recipes by default", function()
			assert.are.equal(0, #List.Rows(calc))
			ns.Seen.Mark(ELIXIR, "trainer", TODAY)
			local rows = List.Rows(calc)
			assert.are.equal(1, #rows)
			assert.are.equal("Minor Troll's Blood Elixir", rows[1].name)
			assert.are.equal("Alchemy", rows[1].profession)
			assert.are.equal(136, rows[1].profit)
		end)

		it("filters by profession, search and profit", function()
			local alchemy = List.Rows(calc, { scope = "all", profession = 171 })
			assert.is_true(#alchemy > 100)
			for _, row in ipairs(alchemy) do assert.are.equal(171, row.recipe.profession) end
			local found = List.Rows(calc, { scope = "all", search = "TROLL'S BLOOD" })
			assert.is_true(#found >= 1)
			for _, row in ipairs(found) do assert.matches("Troll's Blood", row.name) end
			for _, row in ipairs(List.Rows(calc, { scope = "all", profitableOnly = true })) do
				assert.is_true(row.profit > 0)
			end
		end)

		it("shows what one character knows", function()
			know(ELIXIR)
			know(WIZARD_OIL, "Alt-5106")
			local mine = List.Rows(calc, { character = "Crafter-5106" })
			assert.are.equal(1, #mine)
			assert.are.equal(ELIXIR, mine[1].recipe.spell)
			assert.are.equal(2, #List.Rows(calc, { scope = "known" }))
		end)

		it("splits recipes with a cooldown from those without", function()
			local cooldowns = List.Rows(calc, { scope = "all", cooldowns = true })
			assert.are.equal(15, #cooldowns)
			for _, row in ipairs(cooldowns) do assert.is_true(row.cooldown > 0) end
			for _, row in ipairs(List.Rows(calc, { scope = "all", cooldowns = false })) do assert.is_nil(row.cooldown) end
			assert.are.equal(#ns.Recipes.All(), #List.Rows(calc, { scope = "all" }))
		end)

		it("says what learning a recipe costs, unless someone knows it", function()
			ns.Store.Recipe(ELIXIR).cost = 250
			local function row()
				return List.Rows(calc, { scope = "all", search = "Minor Troll's Blood" })[1]
			end
			assert.are.equal(250, row().learn)
			know(ELIXIR)
			assert.is_nil(row().learn)
			assert.is_true(row().known)
		end)

		it("counts the days an output was listed", function()
			ns.Seen.Mark(ELIXIR, "trainer", TODAY)
			ns.Store.History()[3382] = { [TODAY] = "200:220:10", [TODAY - 3] = "190:190:30", [TODAY - 40] = "1:1:1" }
			local row = List.Rows(calc)[1]
			assert.are.equal(2, row.days)
			assert.are.equal(20, row.available)
		end)
	end)

	describe("Sort", function()
		local function rows()
			return {
				{ recipe = { spell = 1 }, name = "b", profit = 5 },
				{ recipe = { spell = 2 }, name = "a", profit = nil },
				{ recipe = { spell = 3 }, name = "c", profit = 9 },
			}
		end
		local function spells(list)
			local out = {}
			for i, r in ipairs(list) do out[i] = r.recipe.spell end
			return out
		end

		it("puts the biggest numbers first, missing ones last", function()
			assert.are.same({ 3, 1, 2 }, spells(List.Sort(rows(), "profit")))
			assert.are.same({ 1, 3, 2 }, spells(List.Sort(rows(), "profit", true)))
		end)

		it("sorts text A to Z", function()
			assert.are.same({ 2, 1, 3 }, spells(List.Sort(rows(), "name")))
			assert.are.same({ 3, 1, 2 }, spells(List.Sort(rows(), "name", false)))
		end)
	end)

	describe("Details", function()
		local function details(spell)
			local rows = List.Rows(calc, { scope = "all", search = ns.Recipes.Item(ns.Recipes.Get(spell).item).name })
			for _, row in ipairs(rows) do
				if row.recipe.spell == spell then return table.concat(List.Details(row):Text(), "\n") end
			end
		end

		it("spreads a placed Alchemy Lab's cost over the flasks your bags make", function()
			local WISDOM = 17636     -- 30 Dreamfoil, 10 Mountain Silversage, Black Lotus, Crystal Vial
			AH[13511] = 20000        -- the flask: 2g
			AH[13463], AH[13467], AH[13468] = 100, 100, 5000
			AH[279990] = 30000       -- an Alchemy Laboratory on the AH: 3g
			-- Cost: 3000 + 1000 + 5000 + 500 (vial, vendor) = 9500; sells for 19000: 95s profit.
			local bags = { [13463] = 100, [13467] = 40, [13468] = 3, [8925] = 10 }
			_G.C_Item = { GetItemCount = function(item) return bags[item] or 0 end }
			local text = details(WISDOM)
			assert.matches("\n%[Alchemy Lab%]\n", text)
			assert.matches("\nEach one: 3g %(Alchemy Laboratory · AH · lasts ~10m%)\n", text)
			assert.matches("\nWorth it from: 4 crafts %(covers the Alchemy Lab%)\n", text)
			-- Dreamfoil and Black Lotus allow 3: 3 x 95s - 3g = -15s, short of the 4 needed.
			assert.matches("\nYour bags make: 3 crafts %(%-5s each after the Alchemy Lab%)\n", text)
			assert.matches("\nBatch profit: %-15s\n", text)
			bags[13463], bags[13468] = 300, 10   -- now Silversage allows 4
			text = details(WISDOM)
			assert.matches("\nBatch profit: 80s\n", text)       -- 4 x 95s - 3g
			_G.C_Item = nil
			AH[13511], AH[13463], AH[13467], AH[13468], AH[279990] = nil, nil, nil, nil, nil
		end)

		it("sets out the profit, sale, cost and reagents", function()
			local text = details(ELIXIR)
			assert.matches("^Minor Troll's Blood Elixir\nAlchemy · makes 1\n%[Profit%]\n", text)
			assert.matches("\nProfit: 1s 36c %(252%%%)\n", text)
			assert.matches("\nSells for: 1s 90c %(AH after cut%)\n", text)
			assert.matches("\nCost: 54c\n", text)
			assert.matches("\n2x Earthroot: 40c %(AH · 20c each%)\n", text)
			assert.matches("\n1x Empty Vial: 4c %(vendor%)\n", text)
			assert.matches("Not seen in the game yet", text)
		end)

		it("highlights the numbers: the profit is a headline, coloured by sign", function()
			local rows = List.Rows(calc, { scope = "all", search = "Minor Troll's Blood" })
			local profit = List.Details(rows[1]).lines[2]
			assert.are.same({ "Profit", "1s 36c", "good", true }, { profit.label, profit.value, profit.tone, profit.big })
		end)

		it("says who knows a recipe", function()
			know(ELIXIR)
			know(ELIXIR, "Alt-5106")
			assert.matches("\nKnown by: Alt, Crafter", details(ELIXIR))
		end)

		it("prices learning from the recipe item", function()
			assert.matches("\nLearn: 5s %(Formula: Minor Wizard Oil · AH%)", details(WIZARD_OIL))
		end)

		it("judges reagent prices against their normal price", function()
			local history = ns.Store.History()
			history[2449] = {}
			for d = 1, 7 do history[2449][TODAY - d] = "25:25:" end   -- normally 25c; 20c now
			assert.matches("2x Earthroot: 40c %(AH · 20c each · cheap %-20%%%)", details(ELIXIR))
			for d = 1, 7 do history[2449][TODAY - d] = "15:15:" end
			assert.matches("2x Earthroot: 40c %(AH · 20c each · dear %+33%%%)", details(ELIXIR))
		end)

		it("gives a cooldown and who shares it", function()
			assert.matches("\nCooldown: 1d 23h %(shared: Transmute%)", details(17187))   -- Transmute: Arcanite
			assert.are.equal("Cooldown: 1h", details(11479):match("Cooldown: [^\n]*"))      -- Gold Bar
		end)

		it("says where a recipe must be crafted", function()
			assert.matches("^Copper Bar\nMining · makes 1 · Forge\n", details(2657))
		end)

		it("prices learning at a trainer, and how soon it pays back", function()
			ns.Store.Recipe(ELIXIR).cost = 100
			ns.Store.Recipe(ELIXIR).learn = 15
			local text = details(ELIXIR)
			assert.matches("\nLearn: 1s %(trainer · skill 15%)", text)
			assert.matches("\nPays back: 1 craft", text)
		end)
	end)
end)
