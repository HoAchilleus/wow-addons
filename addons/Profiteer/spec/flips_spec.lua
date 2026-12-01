-- Overnight flipping: judging deals (Model/Flips.lua), finding them
-- (Game/Flipping.lua), and the Flips tab.
local wow = require("wow")
local loadAddon = require("addon")

local NOW = 1890000000

describe("Flips model", function()
	local Flips

	before_each(function()
		Flips = loadAddon("Profiteer", { "Model/Flips.lua" }).Flips
	end)

	local function market(over)
		local m = { price = 70, normal = 100, normalDays = 7, listedDays = 12, available = 20 }
		for k, v in pairs(over or {}) do m[k] = v end
		return m
	end

	it("finds an AH flip: cheap enough to sell at normal for a profit, after the cut", function()
		local deal = Flips.Judge(market())
		assert.are.equal("auction", deal.sellTo)
		assert.are.equal(95, deal.sellFor)
		assert.are.equal(25, deal.profit)
		assert.are.near(25 / 70, deal.roi, 1e-9)
		assert.are.near(0.30, deal.discount, 1e-9)
		assert.are.equal(82, deal.buyUpTo)                     -- 95 / 1.15: still a 15% return
		assert.are.equal("high", deal.confidence)
	end)

	it("wants a real discount", function()
		assert.is_nil(Flips.Judge(market({ price = 85 })))     -- only 15% under
	end)

	it("only trusts items that trade reliably", function()
		assert.is_nil(Flips.Judge(market({ listedDays = 6 })))  -- rarely listed
		assert.is_nil(Flips.Judge(market({ available = 1 })))   -- hardly any up
		assert.is_nil(Flips.Judge(market({ normalDays = 2 })))  -- normal from too few days
		assert.are.equal("medium", Flips.Judge(market({ listedDays = 10, available = 5 })).confidence)
	end)

	it("finds a vendor flip: cheaper than a vendor pays, a sure profit", function()
		local deal = Flips.Judge({ price = 50, vendorSell = 80 })
		assert.are.same({ "vendor", 30, "high" }, { deal.sellTo, deal.profit, deal.confidence })
	end)

	it("ignores items with no price", function()
		assert.is_nil(Flips.Judge({ vendorSell = 80 }))
	end)
end)

describe("Profiteer flipping", function()
	local ns, today, prices, ages, shoppingLists, names

	local CHEAP, FAIR, STALE, VENDOR_TRASH = 2447, 2449, 3382, 999001

	before_each(function()
		prices = { [CHEAP] = 70, [FAIR] = 98, [STALE] = 50, [VENDOR_TRASH] = 10 }
		ages, shoppingLists = { [STALE] = 3 }, {}
		names = { [VENDOR_TRASH] = "Rusty Thing" }
		wow.reset({
			time = function(t) return t and os.time(t) or NOW end,
			date = function(fmt, t) return os.date(fmt, t or NOW) end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
			C_Item = {
				GetItemNameByID = function(item) return names[item] end,
				GetItemQualityByID = function() return 0 end,
				GetItemInfo = function(item)
					if item == VENDOR_TRASH then return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, 40 end
				end,
				GetItemInfoInstant = function(item) return item, nil, nil, nil, nil, 7, 9 end,
			},
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Auctionator", "ProfiteerBrowser",
			"Profiteer_OnAddonCompartmentClick", "Profiteer_ToggleBrowser", "BINDING_HEADER_PROFITEER",
			"BINDING_NAME_PROFITEER_TOGGLE")
		local db = {}
		for item in pairs(prices) do db[tostring(item)] = {} end
		_G.Auctionator = {
			API = { v1 = {
				GetAuctionPriceByItemID = function(_, item) return prices[item] end,
				GetAuctionAgeByItemID = function(_, item) return ages[item] or 0 end,
				ConvertToSearchString = function(_, term)
					return term.searchString .. ";exact=" .. tostring(term.isExact) .. ";max=" .. term.maxPrice
				end,
				CreateShoppingList = function(_, name, searches) shoppingLists[name] = searches end,
			} },
			Database = { db = db, GetPriceHistory = function() return {} end },
			State = { CurrentRealm = "PvE Horde" },
		}
		ns = loadAddon("Profiteer")
		ns.Data.Patches = {}
		wow.fire("ADDON_LOADED", "Profiteer")
		today = ns.Store.Today()
		-- Fourteen days of history: 100c normal, 20 listed every day.
		local history = ns.Store.History()
		for _, item in ipairs({ CHEAP, FAIR, STALE, VENDOR_TRASH }) do
			history[item] = {}
			for day = today - 14, today - 1 do history[item][day] = "100:100:20" end
		end
	end)

	local function finish()
		ns.Flipping.Prepare()
		while wow.runTimers() > 0 do end
	end
	local function dealFor(item)
		for _, deal in ipairs(ns.Flipping.Deals() or {}) do
			if deal.item == item then return deal end
		end
	end

	it("finds deals among everything Auctionator listed today, in the background", function()
		assert.is_nil(ns.Flipping.Deals())                    -- worked out a batch a frame...
		assert.are.same({ 0, 4 }, { ns.Flipping.Progress() })
		finish()                                              -- ...then ready
		assert.is_nil(ns.Flipping.Progress())
		assert.are.equal(25, dealFor(CHEAP).profit)
		assert.is_nil(dealFor(FAIR))                          -- only 2% under normal
		assert.is_nil(dealFor(STALE))                         -- cheap, but last seen 3 days ago
		local trash = dealFor(VENDOR_TRASH)
		assert.are.same({ "vendor", 30, "Rusty Thing", "vendor" }, { trash.sellTo, trash.profit, trash.name, trash.when })
	end)

	it("sends the deals to an Auctionator shopping list, each with its buy-up-to price", function()
		finish()
		assert.are.equal(2, ns.Flipping.SendToAuctionator(ns.Flipping.Deals()))
		local list = shoppingLists["Profiteer flips"]
		table.sort(list)
		assert.are.same({ "Peacebloom;exact=true;max=82", "Rusty Thing;exact=true;max=39" }, list)
	end)

	it("says how your past flips of an item went", function()
		local ctx = { t = NOW - 3600, who = "Crafter-5106" }
		ns.Ledger.Buy(ctx, "buy_ah", CHEAP, 2, 140)
		ns.Ledger.Sell(ctx, "sell_ah", CHEAP, 2, 190)
		assert.are.same({ 2, 50 }, { ns.Flipping.YourFlips(CHEAP) })
	end)

	describe("tab", function()
		local parts
		local function cell(row, column) return ns.Format.Plain(parts.rows[row].cells[column]:GetText()) end

		before_each(function()
			SlashCmdList.PROFITEER("")
			parts = ns.Browser._Parts()
			parts.tabs[5]:_Click()
		end)

		it("shows progress, then the deals with their own filters", function()
			assert.matches("^Looking for deals: 0 of 4 items", parts.footer:GetText())
			while wow.runTimers() > 0 do end
			assert.are.equal("2 deals", parts.footer:GetText())
			assert.is_true(parts.buttons.flipMinProfit:IsShown())
			assert.is_true(parts.buttons.sendFlips:IsShown())
			assert.is_false(parts.buttons.profession:IsShown())
			assert.are.equal("Buy at", parts.headers[2].label:GetText())
			assert.matches("Rusty Thing", cell(1, 1))           -- most profit first: 30c
			assert.are.equal("10c", cell(1, 2))
			assert.matches("Peacebloom", cell(2, 1))
			assert.matches("25c", cell(2, 4))                   -- green: a profit
		end)

		it("filters by profit and by budget", function()
			while wow.runTimers() > 0 do end
			parts.buttons.flipBudget:_MenuItems()[2].choose()   -- up to 10g: both still
			assert.are.equal("2 deals", parts.footer:GetText())
			prices[CHEAP] = 70000000                            -- a pricey one
			ns.Events.Fire(ns.Events.PRICES_UPDATED)
			while wow.runTimers() > 0 do end
			assert.are.equal("1 deals", parts.footer:GetText())
		end)

		it("sets out a deal in the details panel", function()
			while wow.runTimers() > 0 do end
			parts.rows[2]:_Click()
			local text = parts.details:Text()
			assert.matches("^Peacebloom\nBuy now, sell at its normal price\n", text)
			assert.matches("\nProfit: 25c %(36%% return%)\n", text)
			assert.matches("\nBuy at: 70c %(30%% under normal%)\n", text)
			assert.matches("\nBuy up to: 82c %(15%% return%)\n", text)
			assert.matches("\nNormal price: 1s %(7%-day median%)\n", text)
			assert.matches("\nConfidence: high", text)
		end)

		it("sends the shown deals to Auctionator", function()
			while wow.runTimers() > 0 do end
			parts.buttons.sendFlips:_Click()
			assert.are.equal(2, #shoppingLists["Profiteer flips"])
			assert.matches("2 deals sent to Auctionator's shopping list", wow.printed[#wow.printed])
		end)
	end)

	it("filters the ledger to flips: bought on the AH, and sales of what was", function()
		local ctx = { t = NOW - 3600, who = "Crafter-5106", market = function() return 100 end }
		ns.Ledger.Buy(ctx, "buy_ah", CHEAP, 2, 140)
		ns.Ledger.Sell(ctx, "sell_ah", CHEAP, 2, 190)
		ns.Ledger.Farm(ctx, FAIR, 1)
		ns.Ledger.Sell(ctx, "sell_ah", FAIR, 1, 90)              -- farmed, not a flip
		local rows = ns.LedgerView.Events({ period = "7", items = "flips" })
		local kinds = {}
		for _, row in ipairs(rows) do kinds[#kinds + 1] = row.event.kind .. ":" .. row.event.item end
		table.sort(kinds)
		assert.are.same({ "buy_ah:" .. CHEAP, "sell_ah:" .. CHEAP }, kinds)
	end)
end)
