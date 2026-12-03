-- Where gold comes from and goes.
local wow = require("wow")
local loadAddon = require("addon")

local NOW = 1890000000

describe("Profiteer money", function()
	local ns, gold, clock, posted

	local function today() return ns.Store.Today() end
	local function totals() return (ProfiteerDB.money or {})[today()] or {} end

	-- Gold changes to `amount`, and the moment passes for evidence to arrive.
	local function goldBecomes(amount)
		gold = amount
		wow.fire("PLAYER_MONEY")
	end
	local function settle()
		clock = clock + 1
		wow.runTimers()
	end

	before_each(function()
		gold, clock, posted = 10000, 100, false
		wow.reset({
			time = function(t) return t and os.time(t) or NOW end,
			GetTime = function() return clock end,
			GetMoney = function() return gold end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
			C_AuctionHouse = { PostCommodity = function() posted = true end },
			GetMerchantNumItems = function() return 0 end,
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Profiteer_OnAddonCompartmentClick")
		ns = loadAddon("Profiteer")
		wow.fire("ADDON_LOADED", "Profiteer")
		wow.fire("PLAYER_LOGIN")
		wow.runTimers()
	end)

	it("puts a quest reward down to the quest", function()
		goldBecomes(12500)
		wow.fire("QUEST_TURNED_IN", 123, 500, 2500)    -- the event can come just after the gold
		settle()
		assert.are.same({ 2500, 0 }, totals().quest)
	end)

	it("puts gold a quest takes down to the quest, and says so", function()
		local told = 0
		ns.Events.On(ns.Events.MONEY_UPDATED, function() told = told + 1 end)
		goldBecomes(4000)
		wow.fire("QUEST_TURNED_IN", 123, 500, 0)
		settle()
		assert.are.same({ 0, 6000 }, totals().quest)
		assert.are.equal(1, told)
	end)

	it("puts gold taken from a loot window down to looting", function()
		wow.fire("LOOT_OPENED")
		goldBecomes(10045)
		settle()
		assert.are.same({ 45, 0 }, totals().loot)
	end)

	it("matches a recorded vendor purchase, and calls the rest at a merchant repairs", function()
		wow.fire("MERCHANT_SHOW")
		ns.Events.Fire(ns.Events.LEDGER_UPDATED, { kind = "buy_vendor", money = -40 })
		goldBecomes(9960)
		settle()
		goldBecomes(8960)                               -- no purchase recorded: a repair
		settle()
		assert.are.same({ 0, 40 }, totals().vendor_purchase)
		assert.are.same({ 0, 1000 }, totals().repair)
	end)

	it("allows a copper of rounding on a recorded trade", function()
		wow.fire("MERCHANT_SHOW")
		ns.Events.Fire(ns.Events.LEDGER_UPDATED, { kind = "buy_vendor", money = -33 })
		goldBecomes(9966)
		settle()
		assert.are.same({ 0, 34 }, totals().vendor_purchase)
	end)

	it("tells AH deposits from purchases", function()
		wow.fire("AUCTION_HOUSE_SHOW")
		C_AuctionHouse.PostCommodity()
		goldBecomes(9900)
		settle()
		assert.is_true(posted)                          -- the game's own function still ran
		clock = clock + 10                              -- later, no posting
		goldBecomes(4900)
		settle()
		assert.are.same({ 0, 100 }, totals().ah_deposit)
		assert.are.same({ 0, 5000 }, totals().ah_purchase)
	end)

	it("puts collected AH sale gold down to AH sales, and other mail to mail", function()
		wow.fire("MAIL_SHOW")
		ns.Events.Fire(ns.Events.LEDGER_UPDATED, { kind = "sell_ah", money = 950 })
		goldBecomes(10950)
		settle()
		goldBecomes(11950)                              -- gold from a friend
		settle()
		goldBecomes(11650)                              -- gold sent to an alt, with postage
		settle()
		assert.are.same({ 950, 0 }, totals().ah_sale)
		assert.are.same({ 1000, 300 }, totals().mail)
	end)

	it("knows flights, trades and training by their windows", function()
		wow.fire("TAXIMAP_OPENED")
		goldBecomes(9950)
		settle()
		wow.fire("TAXIMAP_CLOSED")
		wow.runTimers()
		wow.fire("TRADE_SHOW")
		goldBecomes(19950)
		settle()
		assert.are.same({ 0, 50 }, totals().travel)
		assert.are.same({ 10000, 0 }, totals().trade)
	end)

	it("keeps a window open a moment after it closes, for gold that arrives late", function()
		wow.fire("LOOT_OPENED")
		wow.fire("LOOT_CLOSED")
		goldBecomes(10020)
		settle()
		assert.are.same({ 20, 0 }, totals().loot)
	end)

	it("calls the unexplained other", function()
		goldBecomes(9000)
		settle()
		assert.are.same({ 0, 1000 }, totals().other)
	end)

	it("totals by source over a period", function()
		ns.Money.Add(today() - 3, "quest", 100)
		ns.Money.Add(today(), "quest", 50)
		ns.Money.Add(today(), "repair", -30)
		local sources, gained, spent = ns.Money.Totals(today() - 1)
		assert.are.same({ 50, 0 }, sources.quest)
		assert.are.same({ 50, 30 }, { gained, spent })
	end)
end)
