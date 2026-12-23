-- Feeding the ledger from the game: mail, merchants, crafting and loot.
local wow = require("wow")
local loadAddon = require("addon")

local NOW = 1890000000
local ELIXIR = 3170                         -- Minor Troll's Blood Elixir (item 3382)
local PEACEBLOOM, EARTHROOT, VIAL, OUTPUT = 2447, 2449, 3371, 3382

local function link(item, name)
	return "|cffffffff|Hitem:" .. item .. "::::::::60:::::|h[" .. (name or "x") .. "]|h|r"
end

describe("Profiteer trades", function()
	local ns, mail, merchant, bag, collected, merchantOpen

	before_each(function()
		mail, merchant, bag, collected, merchantOpen = {}, {}, {}, {}, false
		wow.reset({
			time = function(t) return t and os.time(t) or NOW end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
			GetInboxNumItems = function() return #mail end,
			-- Mail: each mail is { subject, money, item, count, name, invoice = { ... } }.
			GetInboxHeaderInfo = function(i)
				local m = mail[i]
				return nil, nil, "Auction House", m.subject, m.money or 0, 0, m.daysLeft or 3, m.item ~= nil
			end,
			GetInboxInvoiceInfo = function(i)
				local inv = mail[i].invoice
				if not inv then return nil end
				return inv.type, inv.name, "Someone", inv.bid, inv.bid, inv.deposit or 0, inv.cut or 0, 0, 0, 0, inv.count
			end,
			-- Several stacks: { stacks = { 20, 20, false (taken) } }.
			GetInboxItem = function(i, slot)
				local m = mail[i]
				local count = slot == 1 and m.count
				if m.stacks then count = m.stacks[slot] end
				if count then return m.name, m.item, nil, count end
			end,
			TakeInboxMoney = function(i) collected[#collected + 1] = "money " .. i end,
			TakeInboxItem = function(i) collected[#collected + 1] = "item " .. i end,
			AutoLootMailItem = function(i) collected[#collected + 1] = "all " .. i end,
			AUCTION_EXPIRED_MAIL_SUBJECT = "Auction expired: %s",
			AUCTION_REMOVED_MAIL_SUBJECT = "Auction cancelled: %s",
			-- Merchants
			GetMerchantNumItems = function() return #merchant end,
			GetMerchantItemID = function(i) return merchant[i] and merchant[i].item end,
			C_MerchantFrame = {
				GetItemInfo = function(i) return merchant[i] and merchant[i].info end,
				SellAllJunkItems = function() collected[#collected + 1] = "junk" end,
			},
			BuyMerchantItem = function() end,
			BuybackItem = function(i) collected[#collected + 1] = "buyback " .. i end,
			GetBuybackItemLink = function(i) return i == 1 and link(OUTPUT) or nil end,
			GetBuybackItemInfo = function(i) if i == 1 then return "x", nil, 60, 3 end end,
			MerchantFrame = { IsShown = function() return merchantOpen end },
			C_Container = {
				UseContainerItem = function() end,
				GetContainerItemInfo = function(b, s) return bag[b .. ":" .. s] end,
				GetContainerNumSlots = function(b) return b == 0 and 4 or 0 end,
			},
			-- Loot
			LOOT_ITEM_SELF = "You receive loot: %s.",
			LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d.",
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Auctionator", "ProfiteerBrowser",
			"Profiteer_OnAddonCompartmentClick", "ProfiteerMinimapButton")
		_G.Auctionator = {
			API = { v1 = { GetAuctionPriceByItemID = function(_, item)
				return ({ [PEACEBLOOM] = 10, [EARTHROOT] = 20, [OUTPUT] = 200 })[item]
			end } },
			Database = { GetPriceHistory = function() return {} end },
			State = { CurrentRealm = "PvE Horde" },
		}
		ns = loadAddon("Profiteer")
		wow.fire("ADDON_LOADED", "Profiteer")
	end)

	local function events() return ProfiteerDB.ledger.events end
	local function last() return events()[#events()] end

	it("builds patterns from the game's format strings", function()
		assert.are.equal("^You receive loot: (.+)x(%d+)%.$", ns.Trades.Pattern("You receive loot: %sx%d."))
	end)

	describe("mail", function()
		it("records an AH purchase as its item is collected, and still collects it", function()
			mail[1] = { item = EARTHROOT, count = 5, name = "Earthroot",
				invoice = { type = "buyer", name = "Earthroot", bid = 90 } }
			_G.TakeInboxItem(1, 1)
			assert.are.same({ "item 1" }, collected)
			assert.are.same({ "buy_ah", EARTHROOT, 5, -90 }, { last().kind, last().item, last().n, last().money })
			assert.are.equal(5, ns.Ledger.Held(EARTHROOT))
		end)

		it("shares a purchase's price among the stacks it came in", function()
			mail[1] = { item = EARTHROOT, name = "Earthroot", stacks = { 20, 20, 10 },
				invoice = { type = "buyer", name = "Earthroot", bid = 500, count = 50 } }
			for slot = 3, 1, -1 do
				_G.TakeInboxItem(1, slot)
				mail[1].stacks[slot] = false
			end
			local paid = {}
			for i, e in ipairs(events()) do paid[i] = { e.n, e.money } end
			assert.are.same({ { 10, -100 }, { 20, -200 }, { 20, -200 } }, paid)
			wow.fire("MAIL_INBOX_UPDATE")
			mail[1].stacks = { 20, 20, 10 }
			_G.AutoLootMailItem(1)
			assert.are.same({ 50, -500 }, { last().n, last().money })
		end)

		it("pays by what's in the mail if the invoice has no count", function()
			mail[1] = { item = EARTHROOT, name = "Earthroot", stacks = { 20, 20 },
				invoice = { type = "buyer", name = "Earthroot", bid = 400 } }
			_G.TakeInboxItem(1, 2)
			assert.are.same({ 20, -200 }, { last().n, last().money })
		end)

		it("notes the deposit a sale's mail returns", function()
			mail[1] = { money = 430, invoice = { type = "seller", name = "Minor Troll's Blood Elixir", bid = 400, cut = 20,
				deposit = 50, count = 2 } }
			_G.TakeInboxMoney(1)
			assert.are.same({ 380, 50 }, { last().money, last().deposit })
		end)

		it("records an AH sale after the cut as its gold is collected", function()
			ns.Ledger.Buy({ t = 1 }, "buy_ah", OUTPUT, 2, 300)
			mail[1] = { money = 380, invoice = { type = "seller", name = "Minor Troll's Blood Elixir", bid = 400, cut = 20,
				count = 2 } }
			_G.TakeInboxMoney(1)
			local sale = last()
			assert.are.same({ "sell_ah", OUTPUT, 2, 380, 300 }, { sale.kind, sale.item, sale.n, sale.money, sale.cash })
		end)

		it("records when the sale happened, from how long its mail has left", function()
			mail[1] = { money = 380, daysLeft = 29.75, invoice = { type = "seller", name = "Minor Troll's Blood Elixir",
				bid = 400, cut = 20, count = 2 } }
			_G.TakeInboxMoney(1)
			assert.are.equal(NOW - 6 * 3600, last().soldAt)       -- a quarter of a day ago
			assert.are.equal(NOW, last().t)                       -- collected now
			assert.is_nil(ns.Trades.ArrivedAt(31, NOW))           -- not AH mail
			assert.is_nil(ns.Trades.ArrivedAt(30, NOW))           -- what the game says when it doesn't know
			assert.is_nil(ns.Trades.ArrivedAt(nil, NOW))
		end)

		it("works out a sale with no name on its invoice", function()
			_G.AUCTION_SOLD_MAIL_SUBJECT = "Auction successful: %s"
			wow.track("AUCTION_SOLD_MAIL_SUBJECT")
			ns.Trades.LearnName(12345, "")                   -- never learned
			assert.is_nil(ns.Trades.ItemByName(""))
			local function sell(subject, n, bid)
				mail[1] = { subject = subject, money = bid, invoice = { type = "seller", name = "", bid = bid, count = n } }
				_G.TakeInboxMoney(1)
				return last()
			end
			assert.are.equal(EARTHROOT, sell("Auction successful: Earthroot (2)", 2, 40).item)
			-- By its price: the only thing held in that number that sells for it.
			ns.Ledger.Buy({ t = 1 }, "buy_ah", OUTPUT, 10, 300)
			ns.Ledger.Buy({ t = 1 }, "buy_ah", EARTHROOT, 10, 100)
			local sale = sell("", 6, 1200)
			assert.are.same({ OUTPUT, 180 }, { sale.item, sale.cash })
			-- Nothing fits: no profit either way, rather than another item's cost.
			sale = sell("", 6, 99)
			assert.are.same({ 0, 99, 99 }, { sale.item, sale.money, sale.cash })
			assert.are.equal("Unknown item", (ns.LedgerView.ItemName(sale.item)))
		end)

		it("loads invoices as the mail arrives", function()
			local asked = {}
			_G.GetInboxNumItems = function() return 2 end
			_G.GetInboxInvoiceInfo = function(i) asked[#asked + 1] = i end
			wow.fire("MAIL_INBOX_UPDATE")
			assert.are.same({ 1, 2 }, asked)
		end)

		it("matches sold items by names it has learned", function()
			mail[1] = { item = 999001, count = 1, name = "Shiny Flip",
				invoice = { type = "buyer", name = "Shiny Flip", bid = 100 } }
			_G.AutoLootMailItem(1)
			mail[2] = { money = 150, invoice = { type = "seller", name = "Shiny Flip", bid = 150, count = 1 } }
			_G.AutoLootMailItem(2)
			assert.are.same({ "sell_ah", 999001, 50 }, { last().kind, last().item, last().money - last().cash })
		end)

		it("doesn't record a sale twice when its gold is already collected", function()
			mail[1] = { money = 0, invoice = { type = "seller", name = "Earthroot", bid = 100, count = 1 } }
			_G.TakeInboxMoney(1)
			assert.is_nil(ProfiteerDB.ledger)
		end)

		describe("asked for again before it's gone", function()
			local function sale(money)
				return { subject = "Sold", money = money or 380, daysLeft = 29,
					invoice = { type = "seller", name = "Minor Troll's Blood Elixir", bid = money or 380, count = 1 } }
			end
			local function purchase(bid)
				return { subject = "Won", item = EARTHROOT, count = 5, name = "Earthroot",
					invoice = { type = "buyer", name = "Earthroot", bid = bid or 90 } }
			end
			local function leaves(index)
				table.remove(mail, index)
				wow.fire("MAIL_INBOX_UPDATE")
			end

			it("counts a sale once, however it's asked for", function()
				mail[1] = sale()
				_G.TakeInboxMoney(1)
				_G.AutoLootMailItem(1)
				wow.fire("MAIL_INBOX_UPDATE")                 -- something else changed
				_G.TakeInboxMoney(1)
				assert.are.equal(1, #events())
			end)

			it("counts a purchase once, and each of its stacks", function()
				mail[1] = { subject = "Won", item = EARTHROOT, name = "Earthroot", stacks = { 20, 20, 10 },
					invoice = { type = "buyer", name = "Earthroot", bid = 500, count = 50 } }
				_G.TakeInboxItem(1, 1)
				_G.TakeInboxItem(1, 1)
				_G.AutoLootMailItem(1)                        -- the other two
				_G.AutoLootMailItem(1)
				assert.are.equal(2, #events())
				assert.are.equal(50, ns.Ledger.Held(EARTHROOT))
			end)

			it("counts mails just alike each once", function()
				mail[1], mail[2] = sale(), sale()
				_G.TakeInboxMoney(1)
				_G.TakeInboxMoney(1)
				assert.are.equal(1, #events())
				leaves(1)
				_G.TakeInboxMoney(1)                          -- the second, moved up
				_G.TakeInboxMoney(1)
				assert.are.equal(2, #events())
				leaves(1)
				mail[1], mail[2] = sale(), sale()             -- both asked for at once
				_G.TakeInboxMoney(2)
				_G.TakeInboxMoney(1)
				assert.are.equal(4, #events())
			end)

			it("gives alike purchases each their own price", function()
				mail[1], mail[2] = purchase(90), purchase(70)
				_G.TakeInboxItem(2, 1)
				_G.TakeInboxItem(2, 1)
				leaves(2)
				_G.TakeInboxItem(1, 1)
				assert.are.same({ 2, -70, -90 }, { #events(), events()[1].money, events()[2].money })
			end)

			it("counts an item left by full bags once, but one that came later too", function()
				mail[1] = purchase()
				mail[1].daysLeft = 30                         -- its age unknown
				_G.TakeInboxItem(1, 1)
				wow.fire("MAIL_CLOSED")
				local kept = table.remove(mail, 1)
				wow.fire("MAIL_INBOX_UPDATE")                 -- closed: reads as empty
				mail[1] = kept
				wow.fire("MAIL_SHOW")
				wow.fire("MAIL_INBOX_UPDATE")
				_G.time = function() return NOW + 600 end
				_G.TakeInboxItem(1, 1)
				assert.are.equal(1, #events())                -- the same mail

				wow.fire("MAIL_CLOSED")
				_G.time = function() return NOW + 7200 end
				mail[1] = purchase()
				mail[1].daysLeft = 29.99                      -- just came, the old one gone
				wow.fire("MAIL_SHOW")
				_G.TakeInboxItem(1, 1)
				assert.are.equal(2, #events())
			end)

			it("counts another sale just alike the next time the mailbox is open", function()
				mail[1] = sale()
				_G.TakeInboxMoney(1)
				wow.fire("MAIL_CLOSED")
				wow.fire("MAIL_SHOW")
				_G.TakeInboxMoney(1)
				assert.are.equal(2, #events())
			end)

			it("records one it couldn't read the first time", function()
				mail[1] = purchase()
				local invoice = mail[1].invoice
				mail[1].invoice = nil
				_G.TakeInboxItem(1, 1)
				mail[1].invoice = invoice
				_G.TakeInboxItem(1, 1)
				assert.are.equal(1, #events())
			end)
		end)

		it("records auctions that came back", function()
			mail[1] = { subject = "Auction expired: Earthroot", item = EARTHROOT, count = 3, name = "Earthroot" }
			mail[2] = { subject = "Auction cancelled: Earthroot", item = EARTHROOT, count = 1, name = "Earthroot" }
			_G.TakeInboxItem(1, 1)
			_G.TakeInboxItem(2, 1)
			assert.are.same({ "expired", "cancelled" }, { events()[1].kind, events()[2].kind })
			assert.are.equal(0, ns.Ledger.Held(EARTHROOT))   -- they were yours all along
		end)
	end)

	describe("vendors", function()
		it("records what you buy, per item", function()
			merchant[1] = { item = VIAL, info = { price = 20, stackCount = 5 } }
			BuyMerchantItem(1, 10)
			assert.are.same({ "buy_vendor", VIAL, 10, -40 }, { last().kind, last().item, last().n, last().money })
		end)

		it("skips things bought with currency", function()
			merchant[1] = { item = VIAL, info = { price = 20, stackCount = 1, hasExtendedCost = true } }
			BuyMerchantItem(1, 1)
			assert.is_nil(ProfiteerDB.ledger)
		end)

		it("records selling a bag item while a merchant is open", function()
			bag["0:1"] = { itemID = OUTPUT, stackCount = 3 }
			C_Container.UseContainerItem(0, 1)
			assert.is_nil(ProfiteerDB.ledger)   -- no merchant: just using it
			merchantOpen = true
			C_Container.UseContainerItem(0, 1)
			assert.are.same({ "sell_vendor", OUTPUT, 3, 30 }, { last().kind, last().item, last().n, last().money })
		end)

		it("records what the Sell junk button sells: the grey items", function()
			merchantOpen = true
			bag["0:1"] = { itemID = OUTPUT, stackCount = 3, quality = 0 }
			bag["0:2"] = { itemID = VIAL, stackCount = 5, quality = 1 }
			C_MerchantFrame.SellAllJunkItems()
			assert.are.same({ "junk" }, collected)
			assert.are.equal(1, #events())
			assert.are.same({ "sell_vendor", OUTPUT, 3 }, { last().kind, last().item, last().n })
		end)

		it("records buying back what you sold as buying it", function()
			BuybackItem(1)
			assert.are.same({ "buyback 1" }, collected)
			assert.are.same({ "buy_vendor", OUTPUT, 3, -60 }, { last().kind, last().item, last().n, last().money })
		end)
	end)

	describe("crafting and farming", function()
		it("records your own crafts, using up the reagents", function()
			ns.Ledger.Buy({ t = 1 }, "buy_ah", EARTHROOT, 2, 30)
			wow.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", ELIXIR)
			wow.fire("UNIT_SPELLCAST_SUCCEEDED", "party1", "guid", ELIXIR)
			wow.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 1)   -- not a recipe
			assert.are.equal(1, #events() - 1)
			local craft = last()
			-- Peacebloom and the vial weren't held: costed at the AH (10c), and
			-- the vial, which has no AH price, at what a vendor pays (1c).
			assert.are.same({ "craft", OUTPUT, 1, true }, { craft.kind, craft.item, craft.n, craft.est })
			assert.are.equal(30 + 10 + 1, craft.cash)
			assert.are.equal(1, ns.Ledger.Held(OUTPUT))
		end)

		it("records everything you loot as farmed", function()
			wow.fire("CHAT_MSG_LOOT", "You receive loot: " .. link(PEACEBLOOM, "Peacebloom") .. "x4.")
			wow.fire("CHAT_MSG_LOOT", "You receive loot: " .. link(EARTHROOT, "Earthroot") .. ".")
			wow.fire("CHAT_MSG_LOOT", "You receive loot: " .. link(12345, "Some Sword") .. ".")
			wow.fire("CHAT_MSG_LOOT", "Someone receives loot: " .. link(PEACEBLOOM) .. ".")
			assert.are.equal(3, #events())
			assert.are.same({ "farm", PEACEBLOOM, 4, 40 }, { events()[1].kind, events()[1].item, events()[1].n,
				events()[1].value })
			assert.are.equal(1, ns.Ledger.Held(EARTHROOT))
			-- Loot the recipe data doesn't know, with its name learned from the link.
			assert.are.equal(12345, last().item)
			assert.are.equal(12345, ns.Trades.ItemByName("Some Sword"))
		end)
	end)

	describe("learning recipes", function()
		local trainer

		before_each(function()
			trainer = {}
			_G.GetTrainerServiceItemLink = function(i) return link(trainer[i].item) end
			_G.GetTrainerServiceCost = function(i) return trainer[i].cost end
			_G.BuyTrainerService = function() end
			wow.track("GetTrainerServiceItemLink", "GetTrainerServiceCost", "BuyTrainerService")
			ns.Trades.Init()
		end)

		it("records a recipe bought from a trainer", function()
			trainer[1] = { item = OUTPUT, cost = 100 }
			_G.BuyTrainerService(1)
			assert.are.same({ "learn", ELIXIR, -100 }, { last().kind, last().spell, last().money })
		end)

		it("records a recipe learned from a recipe item the ledger holds", function()
			local WIZARD_OIL, FORMULA = 25124, 20758
			wow.fire("NEW_RECIPE_LEARNED", WIZARD_OIL)
			-- The formula's cost isn't known: nothing recorded.
			assert.is_true(ProfiteerDB.ledger == nil or #ProfiteerDB.ledger.events == 0)
			ns.Ledger.Buy({ t = 1 }, "buy_ah", FORMULA, 1, 500)
			wow.fire("NEW_RECIPE_LEARNED", WIZARD_OIL)
			assert.are.same({ "learn", WIZARD_OIL, 500, FORMULA }, { last().kind, last().spell, last().cash,
				last().recipeItem })
			assert.are.equal(0, ns.Ledger.Held(FORMULA))
		end)
	end)

	it("keeps each character's gold and the total by day", function()
		_G.GetMoney = function() return 12345 end
		wow.track("GetMoney")
		ProfiteerDB.characters["Alt-5106"] = { known = {}, money = 1000 }
		wow.fire("PLAYER_MONEY")
		assert.are.equal(12345, ProfiteerDB.characters["Crafter-5106"].money)
		assert.are.equal(13345, ProfiteerDB.gold[ns.Store.Today()])
	end)

	it("sums up recent trading with /pf ledger", function()
		wow.fire("CHAT_MSG_LOOT", "You receive loot: " .. link(PEACEBLOOM) .. "x2.")
		mail[1] = { money = 50, invoice = { type = "seller", name = "Peacebloom", bid = 50, count = 2 } }
		_G.TakeInboxMoney(1)
		SlashCmdList.PROFITEER("ledger 30")
		local text = table.concat(wow.printed, "\n")
		assert.matches("The last 30 days\n", text)
		assert.matches("Cash profit: 50c\n", text)
		assert.matches("Craft profit: 30c\n", text)
		assert.matches("Sold for: 50c\n", text)
	end)

	it("announces each recorded trade", function()
		local announced = {}
		ns.Events.On(ns.Events.LEDGER_UPDATED, function(event) announced[#announced + 1] = event.kind end)
		wow.fire("CHAT_MSG_LOOT", "You receive loot: " .. link(PEACEBLOOM) .. ".")
		assert.are.same({ "farm" }, announced)
	end)
end)
