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
			date = os.date,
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

	it("leaves out gold moved between your own characters by mail", function()
		ProfiteerDB.characters["Alt-5106"] = {}
		local sending = 5000
		_G.GetSendMailMoney = function() return sending end
		_G.GetSendMailPrice = function() return 30 end
		wow.track("GetSendMailMoney", "GetSendMailPrice")
		wow.fire("MAIL_SHOW")
		ns.Trades.OnSendMail("alt")                     -- any case, with or without the realm
		goldBecomes(4970)
		settle()
		ns.Trades.OnSendMail("Stranger")
		goldBecomes(-60)
		settle()
		assert.are.same({ 0, 5030 }, totals().mail)
		assert.is_nil(totals().alts)
		assert.is_true(ns.Store.IsOwnCharacter("Alt-Somewhere"))
		assert.is_false(ns.Store.IsOwnCharacter("Stranger"))
	end)

	it("leaves out gold sent from the Send button to your own character", function()
		ProfiteerDB.characters["Alt-5106"] = {}
		_G.GetSendMailMoney = function() return 0 end   -- not set yet as the button's pressed
		wow.track("GetSendMailMoney")
		wow.fire("MAIL_SHOW")
		ns.Trades.OnSendMail("Alt")
		goldBecomes(5000)
		settle()
		assert.is_nil(totals().mail)
	end)

	it("puts a trainer's or flight master's fee down to them, whatever else seems open", function()
		assert.are.equal("training", ns.Money.Classify(-90000, clock, { mail = true, trainer = true }))
		assert.are.equal("travel", ns.Money.Classify(-500, clock, { mail = true, taxi = true }))
	end)

	it("closes the mailbox when another NPC's window opens, or its frame hides", function()
		wow.fire("MAIL_SHOW")
		wow.fire("MERCHANT_SHOW")                      -- the game never said the mailbox closed
		wow.fire("MERCHANT_CLOSED")
		wow.runTimers()
		goldBecomes(9000)
		settle()
		assert.are.same({ 0, 1000 }, totals().other)

		_G.MailFrame = CreateFrame("Frame")
		wow.track("MailFrame")
		wow.fire("PLAYER_LOGIN")
		wow.runTimers()
		MailFrame:Show()
		wow.fire("MAIL_SHOW")
		MailFrame:Hide()
		wow.runTimers()
		goldBecomes(8000)
		settle()
		assert.are.same({ 0, 2000 }, totals().other)
	end)

	it("logs each change, and where it went, for /pf goldlog", function()
		wow.fire("TRAINER_SHOW")
		goldBecomes(1000)
		settle()
		local entry = ProfiteerDB.goldLog[#ProfiteerDB.goldLog]
		assert.are.same({ -9000, "training", "trainer" }, { entry.delta, entry.source, entry.windows })
		wow.printed = {}
		SlashCmdList.PROFITEER("goldlog")
		assert.matches("Crafter %-90s Training %[trainer%]", ns.Format.Plain(wow.printed[2]))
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

	it("counts an AH sale's returned deposit as part of the sale", function()
		wow.fire("MAIL_SHOW")
		ns.Events.Fire(ns.Events.LEDGER_UPDATED, { kind = "sell_ah", money = 950, deposit = 200 })
		goldBecomes(11150)
		settle()
		assert.are.same({ 1150, 0 }, totals().ah_sale)
	end)

	describe("trades with players", function()
		local given, received

		before_each(function()
			given, received = 0, 0
			_G.GetPlayerTradeMoney = function() return given end
			_G.GetTargetTradeMoney = function() return received end
			wow.track("GetPlayerTradeMoney", "GetTargetTradeMoney")
			_G.UnitName = function(unit) return unit == "NPC" and "Portalmage" or "Crafter" end
		end)

		local function events() return ns.Ledger.DB().events end
		local function offer(give, get)
			given, received = give, get
			wow.fire("TRADE_MONEY_CHANGED")
		end

		it("are recorded once they go through, with who and how much", function()
			wow.fire("TRADE_SHOW")
			offer(5000, 0)
			wow.fire("TRADE_ACCEPT_UPDATE", 1, 1)
			offer(0, 0)                                   -- the window empties
			wow.fire("TRADE_CLOSED")
			wow.fire("UI_INFO_MESSAGE", 251)
			goldBecomes(5000)
			settle()
			wow.fire("UI_INFO_MESSAGE", 251)              -- counts once
			assert.are.equal(1, #events())
			local e = events()[1]
			assert.are.same({ "trade", "Portalmage", -5000 }, { e.kind, e.partner, e.money })
			assert.is_nil((ns.Ledger.Profit(e)))
			assert.are.same({ 0, 5000 }, totals().trade)

			local rows = ns.LedgerView.Events({ period = "7" })
			assert.are.same({ "Player trade", "Portalmage", -5000 }, { rows[1].what, rows[1].name, rows[1].money })
			assert.matches("%-|r$", ns.Columns.Cell(rows[1], "n"))
			local text = table.concat(ns.LedgerView.Details(rows[1], {}):Text(), "\n")
			assert.matches("\nPaid: 50s", text)
			assert.is_nil(text:find("Quantity"))
			assert.are.equal(0, #ns.LedgerView.Items({ period = "7" }))
			for _, filter in ipairs({ "trade", "loot", "flips" }) do
				assert.are.equal(0, #ns.LedgerView.Events({ period = "7", items = filter }))
			end
		end)

		it("count gold you get, and not trades called off or without gold", function()
			wow.fire("TRADE_SHOW")
			offer(0, 300)
			wow.fire("TRADE_CLOSED")
			wow.fire("UI_INFO_MESSAGE", 250)
			wow.fire("TRADE_SHOW")
			offer(0, 0)
			wow.fire("UI_INFO_MESSAGE", 251)
			assert.are.equal(0, #events())
			wow.fire("TRADE_SHOW")
			offer(0, 300)
			wow.fire("UI_INFO_MESSAGE", 251)
			assert.are.equal(300, events()[1].money)
		end)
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
