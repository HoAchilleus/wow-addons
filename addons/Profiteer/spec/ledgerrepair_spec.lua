-- Repairing purchases charged in full for each stack (Model/LedgerRepair.lua).
local wow = require("wow")
local loadAddon = require("addon")

local NOW = 1890000000
local ELIXIR = 3170                         -- Minor Troll's Blood Elixir (item 3382)
local EARTHROOT, OUTPUT = 2449, 3382

describe("Profiteer ledger repair", function()
	local ns, ctx, per, recipe

	before_each(function()
		wow.reset({
			time = function(t) return t and os.time(t) or NOW end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Profiteer_OnAddonCompartmentClick",
			"Profiteer_ToggleBrowser", "BINDING_HEADER_PROFITEER", "BINDING_NAME_PROFITEER_TOGGLE")
		ns = loadAddon("Profiteer")
		wow.fire("ADDON_LOADED", "Profiteer")
		ProfiteerDB.stacksRepaired = nil
		ctx = { t = NOW, who = "Crafter-5106" }
		recipe = ns.Recipes.Get(ELIXIR)
		for _, reagent in ipairs(recipe.reagents) do
			if reagent.item == EARTHROOT then per = reagent.count end
		end
	end)

	local function price(copper)
		ProfiteerDB.realms["PvE Horde"] = { history = { [EARTHROOT] = { [ns.Store.Today()] = copper .. ":9:1" } } }
	end

	-- 2 stacks of 20 for 400c in all, each charged 400c: 20c each, not 10c.
	local function buyStacks()
		for _ = 1, 2 do ns.Ledger.Buy(ctx, "buy_ah", EARTHROOT, 20, 400) end
	end

	it("shares the price, and corrects what was made, sold and is still held", function()
		price(10)
		ns.Ledger.Farm(ctx, EARTHROOT, per)          -- the first craft's is free
		buyStacks()
		for _ = 1, 3 do ns.Ledger.Craft(ctx, recipe, 1) end
		ns.Ledger.Sell(ctx, "sell_ah", OUTPUT, 2, 1000)
		assert.are.equal(2, ns.LedgerRepair.Run())

		local events = ProfiteerDB.ledger.events
		assert.are.same({ -200, -200 }, { events[2].money, events[3].money })
		assert.are.same({ 0, per * 10, per * 10 }, { events[4].cash, events[5].cash, events[6].cash })
		local sale = events[7]
		assert.are.same({ per * 10, per * 10 }, { sale.cash, sale.spells[ELIXIR].cash })
		assert.are.equal(per * 10, (ns.Ledger.CraftedCost(OUTPUT)))
		for _, lot in ipairs(ProfiteerDB.ledger.lots[EARTHROOT]) do
			assert.are.same({ 10, 10 }, { lot.cash, lot.value })
		end
	end)

	it("gives sales put down to the wrong item the right one, or none", function()
		price(10)
		ns.Ledger.Buy(ctx, "buy_ah", EARTHROOT, 43, 86)
		local WRONG = 13146
		ctx.market = function() return 40000 end
		ns.Ledger.Sell(ctx, "sell_ah", WRONG, 43, 408)   -- 10c each, after the cut
		ns.Ledger.Sell(ctx, "sell_ah", WRONG, 1, 222)
		ns.Ledger.Farm(ctx, WRONG, 1)
		ns.Ledger.Sell(ctx, "sell_ah", WRONG, 1, 30000)  -- a real one
		ProfiteerDB.ledger.names = { [""] = WRONG }
		assert.are.equal(2, ns.LedgerRepair.BlankNames())
		local events = ProfiteerDB.ledger.events
		assert.are.same({ EARTHROOT, 86 }, { events[2].item, events[2].cash })
		assert.are.same({ 0, 222 }, { events[3].item, events[3].cash })
		assert.are.equal(WRONG, events[5].item)
		assert.are.equal(0, ns.Ledger.Held(EARTHROOT))
		assert.are.equal(0, ns.LedgerRepair.BlankNames())
	end)

	it("runs once", function()
		price(10)
		buyStacks()
		assert.are.equal(2, ns.LedgerRepair.Run())
		assert.are.equal(0, ns.LedgerRepair.Run())
	end)

	it("leaves purchases that were really separate", function()
		buyStacks()
		assert.are.equal(0, ns.LedgerRepair.Run())   -- no price to judge by
		price(19)
		ProfiteerDB.stacksRepaired = nil
		assert.are.equal(0, ns.LedgerRepair.Run())
		assert.are.equal(-400, ProfiteerDB.ledger.events[1].money)
	end)
end)
