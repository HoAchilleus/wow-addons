-- The ledger's bookkeeping: batches, crafting, and the two profits.
local loadAddon = require("addon")

describe("Ledger", function()
	local Ledger, ctx, prices

	-- Arcanite Bar: 1 Thorium Bar + 1 Arcane Crystal.
	local THORIUM, CRYSTAL, ARCANITE = 12359, 12363, 12360
	local transmute = {
		spell = 17187, item = ARCANITE, count = 1,
		reagents = { { item = THORIUM, count = 1 }, { item = CRYSTAL, count = 1 } },
	}

	before_each(function()
		local ns = loadAddon("Profiteer", { "Model/Ledger.lua" })
		_G.ProfiteerDB = {}
		Ledger = ns.Ledger
		prices = { [THORIUM] = 1000, [CRYSTAL] = 50000, [ARCANITE] = 80000 }
		ctx = { t = 100, who = "Crafter-5106", market = function(item) return prices[item] end }
	end)
	after_each(function() _G.ProfiteerDB = nil end)

	it("keeps bought items as batches at what was paid", function()
		Ledger.Buy(ctx, "buy_ah", THORIUM, 10, 9000)
		assert.are.equal(10, Ledger.Held(THORIUM))
		local lot = ProfiteerDB.ledger.lots[THORIUM][1]
		assert.are.same({ 900, 900, "auction" }, { lot.cash, lot.value, lot.src })
		assert.are.same({ t = 100, who = "Crafter-5106", kind = "buy_ah", item = THORIUM, n = 10, money = -9000 },
			ProfiteerDB.ledger.events[1])
	end)

	it("keeps farmed items free in cash but at their AH value", function()
		Ledger.Farm(ctx, CRYSTAL, 2)
		local lot = ProfiteerDB.ledger.lots[CRYSTAL][1]
		assert.are.same({ 0, 50000, "farmed" }, { lot.cash, lot.value, lot.src })
		assert.are.equal(100000, ProfiteerDB.ledger.events[1].value)
	end)

	it("takes the oldest batches first", function()
		Ledger.Buy(ctx, "buy_ah", THORIUM, 2, 2000)     -- 1000 each
		Ledger.Buy(ctx, "buy_ah", THORIUM, 2, 3000)     -- 1500 each
		local used = Ledger.Take(THORIUM, 3)
		assert.are.equal(1000 + 1000 + 1500, used.cash)
		assert.is_false(used.est)
		assert.are.equal(1, Ledger.Held(THORIUM))
	end)

	it("costs items it doesn't hold at the fallback, marked estimated", function()
		Ledger.Buy(ctx, "buy_ah", THORIUM, 1, 900)
		local used = Ledger.Take(THORIUM, 3, 1000)
		assert.are.equal(900 + 2000, used.cash)
		assert.is_true(used.est)
		assert.are.same({ auction = 1, unknown = 2 }, used.from)
		assert.is_nil(ProfiteerDB.ledger.lots[THORIUM])
	end)

	it("crafts at the reagents' cost, keeping farmed mats free in cash", function()
		Ledger.Buy(ctx, "buy_ah", THORIUM, 1, 1200)
		Ledger.Farm(ctx, CRYSTAL, 1)
		local event = Ledger.Craft(ctx, transmute)
		assert.are.same({ 1200, 51200 }, { event.cash, event.value })
		assert.is_nil(event.est)
		local bar = ProfiteerDB.ledger.lots[ARCANITE][1]
		assert.are.same({ 1200, 51200, "craft", 17187 }, { bar.cash, bar.value, bar.src, bar.spell })
		assert.are.equal(0, Ledger.Held(THORIUM) + Ledger.Held(CRYSTAL))
	end)

	it("splits a craft's cost over everything it makes", function()
		Ledger.Buy(ctx, "buy_ah", THORIUM, 1, 1000)
		Ledger.Buy(ctx, "buy_ah", CRYSTAL, 1, 49000)
		Ledger.Craft(ctx, transmute, 2)
		assert.are.equal(25000, ProfiteerDB.ledger.lots[ARCANITE][1].cash)
		assert.are.equal(2, Ledger.Held(ARCANITE))
	end)

	it("records both profits on a sale, and where the items came from", function()
		Ledger.Buy(ctx, "buy_ah", THORIUM, 1, 1200)
		Ledger.Farm(ctx, CRYSTAL, 1)
		Ledger.Craft(ctx, transmute)
		local sale = Ledger.Sell(ctx, "sell_ah", ARCANITE, 1, 76000)
		assert.are.same({ 76000 - 1200, 76000 - 51200 }, { Ledger.Profit(sale) })
		assert.are.same({ craft = 1 }, sale.from)
		assert.are.same({ [17187] = { n = 1, cash = 1200, value = 51200 } }, sale.spells)
	end)

	it("flips: bought and resold", function()
		Ledger.Buy(ctx, "buy_ah", ARCANITE, 1, 60000)
		local sale = Ledger.Sell(ctx, "sell_ah", ARCANITE, 1, 76000)
		assert.are.same({ 16000, 16000 }, { Ledger.Profit(sale) })
		assert.is_nil(sale.spells)
	end)

	it("costs learning at a trainer", function()
		local learn = Ledger.LearnAtTrainer(ctx, transmute, 20000)
		assert.are.same({ "learn", -20000, 20000, 17187, "trainer" },
			{ learn.kind, learn.money, learn.cash, learn.spell, learn.src })
	end)

	it("costs learning from a recipe item the ledger holds, using it up", function()
		local RECIPE = 12958
		assert.is_nil(Ledger.LearnFromItem(ctx, transmute, RECIPE))   -- not held: unknown cost
		Ledger.Buy(ctx, "buy_ah", RECIPE, 1, 150000)
		local learn = Ledger.LearnFromItem(ctx, transmute, RECIPE)
		assert.are.same({ 0, 150000, "auction", RECIPE }, { learn.money, learn.cash, learn.src, learn.recipeItem })
		assert.are.equal(0, Ledger.Held(RECIPE))
		local s = Ledger.Summary(0)
		assert.are.same({ 1, 150000 }, { s.learned, s.learnSpent })
	end)

	it("values a dropped recipe at its AH price as you learn it", function()
		local RECIPE = 12958
		Ledger.Farm(ctx, RECIPE, 1)                 -- dropped; no AH price yet when looted
		prices[RECIPE] = 90000                      -- by the time you learn it, it sells for 9g
		local learn = Ledger.LearnFromItem(ctx, transmute, RECIPE)
		assert.are.same({ 0, 90000, "farmed" }, { learn.cash, learn.value, learn.src })
	end)

	it("sums up a period", function()
		Ledger.Buy(ctx, "buy_ah", THORIUM, 1, 1200)
		Ledger.Farm(ctx, CRYSTAL, 1)
		Ledger.Craft(ctx, transmute)
		Ledger.Sell(ctx, "sell_ah", ARCANITE, 1, 76000)
		Ledger.Returned(ctx, "expired", ARCANITE, 1)
		ctx.t = 50
		Ledger.Sell(ctx, "sell_vendor", THORIUM, 1, 250)   -- before the period
		local s = Ledger.Summary(60)
		assert.are.same({ 76000, 1200, 50000, 74800, 24800, 1, 1, 1 },
			{ s.sold, s.bought, s.farmed, s.cashProfit, s.craftProfit, s.sales, s.crafts, s.returned })
		assert.are.equal(74800, s.byItem[ARCANITE].cashProfit)
	end)
end)
