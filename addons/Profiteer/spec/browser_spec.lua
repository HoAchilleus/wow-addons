-- The profit browser window, against the WoW mock and the real data.
local wow = require("wow")
local loadAddon = require("addon")

local NOW = 1890000000
local DAY0 = os.time({ year = 2020, month = 1, day = 1, hour = 0 })
local TODAY = math.floor((NOW - DAY0) / 86400)

local ELIXIR = 3170       -- Minor Troll's Blood Elixir, profit 1s 36c at these prices
local WIZARD_OIL = 25124  -- Enchanting

local AH = { [2447] = 10, [2449] = 20, [3382] = 200 }

describe("Profiteer browser", function()
	local ns, parts

	local function slash(msg) SlashCmdList.PROFITEER(msg) end
	local function cell(row, column) return ns.Format.Plain(parts.rows[row].cells[column]:GetText()) end
	local function rawCell(row, column) return parts.rows[row].cells[column]:GetText() end
	local function visibleRows()
		local n = 0
		for _, row in ipairs(parts.rows) do if row:IsShown() then n = n + 1 end end
		return n
	end

	before_each(function()
		wow.reset({
			time = function(t) return t and os.time(t) or NOW end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
			date = os.date,
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Auctionator", "ProfiteerBrowser",
			"Profiteer_OnAddonCompartmentClick")
		_G.Auctionator = {
			API = { v1 = { GetAuctionPriceByItemID = function(_, item) return AH[item] end } },
			Database = { GetPriceHistory = function() return {} end },
			State = { CurrentRealm = "PvE Horde" },
		}
		ns = loadAddon("Profiteer")
		wow.fire("ADDON_LOADED", "Profiteer")
		ns.Browser.state.scope, ns.Browser.state.character, ns.Browser.state.profession = "seen", nil, nil
		ns.Browser.state.search, ns.Browser.state.profitableOnly = "", false
		ns.Browser.state.sort, ns.Browser.state.ascending, ns.Browser.state.selected = "profit", nil, nil
		ns.Browser.state.tab, ns.Browser.state.offset = "crafts", 0
		ns.Browser.state.period, ns.Browser.state.view = "7", "events"
	end)

	it("opens and closes with /pf, and closes with Escape", function()
		slash("")
		parts = ns.Browser._Parts()
		assert.is_true(parts.frame:IsShown())
		assert.are.same({ "ProfiteerBrowser" }, UISpecialFrames)
		slash("")
		assert.is_false(parts.frame:IsShown())
	end)

	it("opens from the addon compartment", function()
		Profiteer_OnAddonCompartmentClick()
		assert.is_true(ns.Browser.IsShown())
	end)

	it("says how to see recipes when none are seen yet", function()
		slash("")
		parts = ns.Browser._Parts()
		assert.are.equal(0, visibleRows())
		assert.matches("No recipes seen in the game yet", parts.footer:GetText())
	end)

	it("lists seen recipes with their profit", function()
		ns.Seen.Mark(ELIXIR, "trainer", TODAY)
		slash("")
		parts = ns.Browser._Parts()
		assert.are.equal(1, visibleRows())
		assert.matches("Minor Troll's Blood Elixir", cell(1, 1))
		assert.are.equal("Alchemy", cell(1, 2))
		assert.matches("1s 36c", cell(1, 3))
		assert.are.equal("252%", cell(1, 4))
		assert.are.equal("1 recipes", parts.footer:GetText())
	end)

	it("draws money with coin icons, in the table and the details panel", function()
		ns.Seen.Mark(ELIXIR, "trainer", TODAY)
		slash("")
		parts = ns.Browser._Parts()
		assert.matches("1|TInterface\\MoneyFrame\\UI%-SilverIcon:0:0:2:0|t 36|TInterface\\MoneyFrame\\UI%-CopperIcon",
			rawCell(1, 3))
		parts.rows[1]:_Click()
		local profit = parts.details.lines[2].value:GetText()
		assert.matches("UI%-SilverIcon", profit)
		assert.matches("UI%-CopperIcon", profit)
	end)

	it("shows a recipe's details when clicked", function()
		ns.Seen.Mark(ELIXIR, "trainer", TODAY)
		slash("")
		parts = ns.Browser._Parts()
		assert.matches("Pick a recipe", parts.details:Text())
		parts.rows[1]:_Click()
		assert.matches("Cost: 54c", parts.details:Text())
		assert.is_true(parts.rows[1].selected:IsShown())
	end)

	it("filters by profession, scope and search", function()
		slash("")
		parts = ns.Browser._Parts()
		assert.are.equal("Seen in game", parts.buttons.show:GetText())
		parts.buttons.show:_MenuItems()[3].choose()
		assert.are.equal("All recipes", parts.buttons.show:GetText())
		assert.are.equal(20, visibleRows())
		assert.matches("showing 1%-20", parts.footer:GetText())
		local menu = parts.buttons.profession:_MenuItems()
		assert.are.equal("All professions", parts.buttons.profession:GetText())
		assert.are.same({ "All professions", "Alchemy", "Blacksmithing" }, { menu[1].text, menu[2].text, menu[3].text })
		menu[2].choose()
		assert.are.equal("Alchemy", parts.buttons.profession:GetText())
		for i = 1, visibleRows() do assert.are.equal("Alchemy", cell(i, 2)) end
		parts.buttons.profession:_MenuItems()[1].choose()
		assert.are.equal("All professions", parts.buttons.profession:GetText())
		parts.buttons.search:_Type("troll's blood")
		for i = 1, visibleRows() do assert.matches("Troll's Blood", cell(i, 1)) end
	end)

	it("shows what one character knows", function()
		ProfiteerDB.characters["Crafter-5106"] = { known = { [ELIXIR] = true } }
		ProfiteerDB.characters["Alt-5106"] = { known = { [WIZARD_OIL] = true } }
		slash("")
		parts = ns.Browser._Parts()
		local menu = parts.buttons.show:_MenuItems()
		assert.is_true(menu[4].divider)
		assert.are.same({ "Known by Alt", "Known by Crafter" }, { menu[5].text, menu[6].text })
		menu[5].choose()
		assert.are.equal("Known by Alt", parts.buttons.show:GetText())
		assert.are.equal(1, visibleRows())
		assert.matches("Wizard Oil", cell(1, 1))
		assert.matches("known", cell(1, 6))
	end)

	it("shows what an unknown recipe costs to learn", function()
		ns.Seen.Mark(ELIXIR, "trainer", TODAY)
		ns.Store.Recipe(ELIXIR).cost = 250
		slash("")
		parts = ns.Browser._Parts()
		assert.are.equal("Recipe", parts.headers[6].label:GetText())
		assert.are.equal("2s 50c", cell(1, 6))
	end)

	it("keeps cooldown crafts on their own tab", function()
		ns.Browser.state.scope = "all"
		ns.Browser.state.profession = 171
		slash("")
		parts = ns.Browser._Parts()
		assert.are.equal("Listed", parts.headers[8].label:GetText())
		for i = 1, visibleRows() do assert.are_not.matches("Arcanite Bar", cell(i, 1)) end
		parts.tabs[2]:_Click()
		assert.are.equal("cooldowns", ns.Browser.state.tab)
		assert.are.equal("Cooldown", parts.headers[8].label:GetText())
		assert.are.equal("Shared with", parts.headers[2].label:GetText())
		assert.matches("^14 recipes", parts.footer:GetText())   -- 12 transmutes, Gold Bar and Truesilver Bar
		local found = false
		for i = 1, visibleRows() do
			if cell(i, 1):match("Arcanite Bar") then
				found = true
				assert.are.equal("1d 23h", cell(i, 8))
				assert.matches("Transmute", cell(i, 2))
			end
		end
		assert.is_true(found)
		parts.tabs[1]:_Click()
		assert.are.equal("crafts", ns.Browser.state.tab)
	end)

	it("marks the station a recipe needs, and cooldowns of their own", function()
		ns.Browser.state.scope, ns.Browser.state.tab = "all", "cooldowns"
		ns.Browser.state.search = "Mooncloth"
		slash("")
		parts = ns.Browser._Parts()
		assert.are.equal("Station", parts.headers[7].label:GetText())
		assert.matches("Mooncloth", cell(1, 1))
		assert.are.equal("Moonwell", cell(1, 7))
		assert.matches("%-", cell(1, 2))   -- Mooncloth's cooldown is its own
	end)

	it("keeps the filter row inside the window", function()
		slash("")
		parts = ns.Browser._Parts()
		local point, x = parts.buttons.refresh:GetPoint(1)
		assert.are.equal("TOPRIGHT", point)
		assert.is_true(x < 0)
	end)

	it("sorts by a column, and reverses on a second click", function()
		ns.Browser.state.scope = "all"
		ns.Browser.state.profession = 171
		slash("")
		parts = ns.Browser._Parts()
		parts.headers[1]:_Click()               -- name, A to Z
		assert.are.equal("Item ^", parts.headers[1].label:GetText())
		local first = cell(1, 1)
		parts.headers[1]:_Click()               -- Z to A
		assert.are.equal("Item v", parts.headers[1].label:GetText())
		assert.are_not.equal(first, cell(1, 1))
	end)

	it("scrolls with the mouse wheel", function()
		ns.Browser.state.scope = "all"
		slash("")
		parts = ns.Browser._Parts()
		local first = cell(1, 1)
		parts.rows[1]:_Wheel(-1)
		assert.matches("showing 4%-23", parts.footer:GetText())
		parts.rows[1]:_Wheel(5)
		assert.are.equal(first, cell(1, 1))
	end)

	it("redraws after a sync", function()
		slash("")
		parts = ns.Browser._Parts()
		assert.are.equal(0, visibleRows())
		ProfiteerDB.characters["Crafter-5106"] = { known = { [ELIXIR] = true } }
		ns.Seen.Mark(ELIXIR, "profession", TODAY)
		ns.Sync.Run()
		while wow.runTimers() > 0 do end
		assert.are.equal(1, visibleRows())
	end)

	describe("Ledger tab", function()
		local EARTHROOT, OUTPUT = 2449, 3382

		before_each(function()
			local ctx = { t = NOW - 3600, who = "Crafter-5106", market = function(item) return AH[item] end }
			ns.Ledger.Farm(ctx, EARTHROOT, 4)
			ns.Ledger.Buy(ctx, "buy_ah", OUTPUT, 2, 300)
			ctx.t = NOW - 60
			ns.Ledger.Sell(ctx, "sell_ah", OUTPUT, 1, 190)
			ns.Ledger.Sell(ctx, "sell_ah", EARTHROOT, 4, 100)
			ctx.t = NOW - 40 * 86400
			ns.Ledger.Sell(ctx, "sell_vendor", EARTHROOT, 1, 5)   -- outside the last 7 days
			slash("")
			parts = ns.Browser._Parts()
			parts.tabs[3]:_Click()
		end)

		it("swaps the recipe filters for period and view", function()
			assert.are.equal("ledger", ns.Browser.state.tab)
			assert.is_false(parts.buttons.profession:IsShown())
			assert.is_true(parts.buttons.period:IsShown())
			assert.are.equal("Last 7 days", parts.buttons.period:GetText())
			assert.are.equal("Transactions", parts.buttons.view:GetText())
		end)

		it("explains the profit columns and figures on hover", function()
			local shown = {}
			wow.track("GameTooltip")
			_G.GameTooltip = {
				SetOwner = function() end, Show = function() end, Hide = function() shown = {} end,
				SetText = function(_, text) shown[#shown + 1] = text end,
				AddLine = function(_, text) shown[#shown + 1] = text end,
			}
			assert.are.equal("Cash profit", parts.headers[6].label:GetText())
			parts.headers[6]:_RunScript("OnEnter")
			assert.are.equal("Cash profit", shown[1])
			assert.matches("Farmed mats count as free", shown[2])
			parts.headers[6]:_RunScript("OnLeave")
			assert.are.same({}, shown)

			local line
			for _, l in ipairs(parts.details.lines) do
				if l.tipTitle == "Craft profit" then line = l end
			end
			line:_RunScript("OnEnter")                              -- the summary's figure
			assert.matches("over selling the mats", shown[2])
		end)

		it("lists transactions newest first", function()
			assert.are.equal("4 transactions", parts.footer:GetText())
			assert.are.equal("When", parts.headers[1].label:GetText():gsub(" [v^]$", ""))
			assert.are.equal("Sold on AH", cell(1, 2))
			assert.are.equal("Farmed", cell(4, 2))
			assert.matches("Minor Troll's Blood Elixir", cell(1, 3) .. cell(2, 3))
			assert.are.equal("Crafter", cell(1, 8))
		end)

		it("shows a sale's two profits", function()
			for i = 1, visibleRows() do
				if cell(i, 3):match("Earthroot") and cell(i, 2) == "Sold on AH" then
					assert.matches("1s", cell(i, 6))       -- cash: farmed for free
					assert.matches("20c", cell(i, 7))      -- craft: 100 - 4 x 20
					parts.rows[i]:_Click()
				end
			end
			local text = parts.details:Text()
			assert.matches("\nCash profit: 1s\n", text)
			assert.matches("\nCraft profit: 20c\n", text)
			assert.matches("%[Came from%]\nfarmed: 4", text)
		end)

		it("sums the period in the details panel, cash profit first", function()
			local text = parts.details:Text()
			assert.matches("^Last 7 days\n2 sales · 0 crafts\n%[Profit%]\nCash profit: 1s 40c\n", text)
			assert.matches("\nSold for: 2s 90c\n", text)
			local headline = parts.details.sheet.lines[2]
			assert.are.same({ "good", true }, { headline.tone, headline.big })
			parts.buttons.period:_MenuItems()[4].choose()
			assert.matches("^All time\n3 sales", parts.details:Text())
			assert.matches("\nSold for: 2s 95c\n", parts.details:Text())
		end)

		it("totals by item", function()
			parts.buttons.view:_MenuItems()[2].choose()
			assert.are.equal("2 items", parts.footer:GetText())
			assert.are.equal("Item", parts.headers[1].label:GetText())
			assert.are.equal("Crafted", parts.headers[9].label:GetText())
			assert.matches("Earthroot", cell(1, 1))                 -- most cash profit first
			assert.are.equal("4", cell(1, 8))                       -- farmed
		end)

		it("filters to mats and crafted goods, other loot, or sales only", function()
			ns.Ledger.Farm({ t = NOW - 30, who = "Crafter-5106" }, 12345, 1)   -- a sword: other loot
			ns.Browser.Refresh()
			assert.are.equal("5 transactions", parts.footer:GetText())
			parts.buttons.items:_MenuItems()[3].choose()            -- other loot
			assert.are.equal("1 transactions", parts.footer:GetText())
			parts.buttons.items:_MenuItems()[2].choose()            -- mats & crafted goods
			assert.are.equal("4 transactions", parts.footer:GetText())
			parts.buttons.soldOnly:_Click()
			assert.are.equal("2 transactions", parts.footer:GetText())
			for i = 1, visibleRows() do assert.are.equal("Sold on AH", cell(i, 2)) end
			parts.buttons.view:_MenuItems()[2].choose()             -- by item, sold only
			assert.are.equal("2 items", parts.footer:GetText())
		end)

		it("shows whether a recipe paid for itself", function()
			local ctx = { t = NOW - 30, who = "Crafter-5106", market = function(item) return AH[item] end }
			local elixir = ns.Recipes.Get(ELIXIR)
			ns.Ledger.LearnAtTrainer(ctx, elixir, 400)
			ns.Ledger.Craft(ctx, elixir)          -- reagents not held: 10 + 2 x 20 + no price for the vial = 50
			ns.Ledger.Craft(ctx, elixir)
			-- Holding 1 elixir from the AH (the other was sold) and the 2 crafted: sell all 3 at 190 each.
			ns.Ledger.Sell(ctx, "sell_ah", 3382, 3, 570)
			parts.buttons.view:_MenuItems()[3].choose()
			assert.are.equal("1 recipes", parts.footer:GetText())
			assert.are.equal("Recipe", parts.headers[1].label:GetText())
			assert.matches("Minor Troll's Blood Elixir", cell(1, 1))
			assert.are.equal("4s", cell(1, 3))                 -- learned for
			assert.are.equal("2", cell(1, 4))                  -- crafts
			assert.are.equal("2", cell(1, 5))                  -- sold
			-- The 2 crafted sold for 380, less their 100 cost = 280; less 400 to learn = -120.
			assert.matches("2s 80c", cell(1, 7))
			assert.matches("%-1s 20c", cell(1, 9))
			parts.rows[1]:_Click()
			local text = parts.details:Text()
			assert.matches("\nNet: %-1s 20c %(not paid back yet%)\n", text)
			assert.matches("\nLearned for: 4s %(trainer%)\n", text)
			assert.matches("\nTo pay back: ~1 more sale\n", text)
		end)

		it("weighs a dropped recipe against what it would have sold for", function()
			local FORMULA = 20758   -- teaches Minor Wizard Oil
			local ctx = { t = NOW - 30, who = "Crafter-5106", market = function(item) return AH[item] end }
			ns.Ledger.Farm(ctx, FORMULA, 1)
			AH[FORMULA] = 5000                                   -- sells for 50s when you learn it
			ns.Ledger.LearnFromItem(ctx, ns.Recipes.Get(WIZARD_OIL), FORMULA)
			AH[FORMULA] = nil
			parts.buttons.view:_MenuItems()[3].choose()
			assert.matches("Wizard Oil", cell(1, 1))
			assert.are.equal("50s", cell(1, 3))                  -- learning it cost you the sale
			assert.matches("%-50s", cell(1, 9))                  -- nothing crafted and sold yet
			parts.rows[1]:_Click()
			local text = parts.details:Text()
			assert.matches("\nCould have sold for: 50s %(AH, as learned%)\n", text)
			assert.matches("\nPaid: 0c %(dropped%)\n", text)
		end)

		it("counts a spare recipe sold after learning it toward paying it back", function()
			local FORMULA = 20758   -- teaches Minor Wizard Oil
			local ctx = { t = NOW - 30, who = "Crafter-5106", market = function(item) return AH[item] end }
			ns.Ledger.Buy(ctx, "buy_ah", FORMULA, 1, 6000)
			ns.Ledger.LearnFromItem(ctx, ns.Recipes.Get(WIZARD_OIL), FORMULA)
			ns.Ledger.Farm(ctx, FORMULA, 1)                      -- another one drops
			ns.Ledger.Sell(ctx, "sell_ah", FORMULA, 1, 4500)
			parts.buttons.view:_MenuItems()[3].choose()
			assert.are.equal("1 recipes", parts.footer:GetText())
			assert.matches("%-15s", cell(1, 9))                  -- paid 60s, sold the spare for 45s
			parts.rows[1]:_Click()
			assert.matches("\nSpare recipes sold: 45s %(1 sold%)\n", parts.details:Text())
		end)

		it("leaves recipe items sold before learning out of the recipe", function()
			local FORMULA = 20758
			local ctx = { t = NOW - 30, who = "Crafter-5106", market = function(item) return AH[item] end }
			ns.Ledger.Farm(ctx, FORMULA, 1)
			ns.Ledger.Sell(ctx, "sell_ah", FORMULA, 1, 4500)
			parts.buttons.view:_MenuItems()[3].choose()
			assert.are.equal("0 recipes", parts.footer:GetText())
		end)

		it("shows gold by source, and every source's net in the summary", function()
			local today = ns.Store.Today()
			ns.Money.Add(today, "quest", 5000)
			ns.Money.Add(today, "repair", -1200)
			ns.Money.Add(today - 30, "loot", 999)            -- outside the last 7 days
			ns.Browser.Refresh()
			assert.matches("%[Gold, all sources%]\nNet: 38s\nGained: 50s\nSpent: 12s", parts.details:Text())
			parts.buttons.view:_MenuItems()[4].choose()
			assert.are.equal("2 sources", parts.footer:GetText())
			assert.is_false(parts.buttons.items:IsShown())
			assert.is_false(parts.buttons.soldOnly:IsShown())
			assert.are.same({ "Source", "Gained", "Spent" }, { parts.headers[1].label:GetText(),
				parts.headers[2].label:GetText(), parts.headers[3].label:GetText() })
			assert.matches("Quests", cell(1, 1))       -- biggest net first
			assert.matches("50s", cell(1, 4))
			assert.matches("Repairs", cell(2, 1))
			parts.rows[2]:_Click()
			assert.matches("\nSpent: 12s %(100%% of all spent%)", parts.details:Text())
		end)

		it("shows AH sales by the hour they sold", function()
			local ctx = { t = NOW - 30, who = "Crafter-5106" }
			ns.Ledger.Sell(ctx, "sell_ah", 3382, 2, 380).soldAt = NOW - 20 * 3600
			ns.Ledger.Sell(ctx, "sell_ah", 3382, 1, 190).soldAt = NOW - 20 * 3600 + 60
			ns.Ledger.Sell(ctx, "sell_ah", 2449, 1, 100)          -- before sale times were kept
			parts.buttons.view:_MenuItems()[7].choose()
			assert.matches("^24 hours", parts.footer:GetText())
			assert.matches("00:00", cell(1, 1))                   -- in order through the day
			local hour = tonumber(os.date("%H", NOW - 20 * 3600))
			local row = ns.LedgerView.Hours({ period = "7", items = "all" })[hour + 1]
			assert.are.same({ 2, 3, 570, 1 }, { row.sales, row.sold, row.revenue, row.share })
			if hour < 20 then                                     -- a row on the first page
				parts.rows[hour + 1]:_Click()
				assert.matches("\nRevenue: 5s 70c %(100%% of the period's%)\n", parts.details:Text())
				assert.matches("\nMinor Troll's Blood Elixir: x3", parts.details:Text())
			end
		end)

		it("has no hours to show before any sale's time is known", function()
			ns.Ledger.Sell({ t = NOW - 30, who = "Crafter-5106" }, "sell_ah", 2449, 1, 100)
			assert.are.same({}, ns.LedgerView.Hours({ period = "7", items = "all" }))
		end)

		it("sums up all time and the gold on your characters", function()
			ProfiteerDB.characters["Crafter-5106"] = { known = {}, money = 1500000 }
			ns.Browser.Refresh()
			assert.matches("%[All time%]\nCash profit: 1s 25c\n", parts.details:Text())
			assert.matches("\nGold: 150g %(1 character%)", parts.details:Text())
		end)

		it("remembers the tab, view and filters, and where the window was", function()
			parts.buttons.view:_MenuItems()[2].choose()
			parts.buttons.soldOnly:_Click()
			parts.frame:ClearAllPoints()
			parts.frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 120, -80)
			parts.frame:_RunScript("OnDragStop")
			local saved = ProfiteerDB.settings.browser
			assert.are.same({ "ledger", "items", true }, { saved.tab, saved.view, saved.soldOnly })
			assert.are.same({ "TOPLEFT", "TOPLEFT", 120, -80 }, saved.position)

			-- Next session: a fresh addon with the same saved variables.
			local db = ProfiteerDB
			wow.reset({ time = function(t) return t and os.time(t) or NOW end, date = os.date,
				GetRealmName = function() return "" end, UnitName = function() return "Crafter" end,
				UnitGUID = function() return "Player-5106-0A1B2C3D" end,
				UnitFactionGroup = function() return "Horde" end })
			wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "ProfiteerBrowser",
				"Profiteer_OnAddonCompartmentClick")
			_G.ProfiteerDB = db
			ns = loadAddon("Profiteer")
			wow.fire("ADDON_LOADED", "Profiteer")
			slash("")
			parts = ns.Browser._Parts()
			assert.are.same({ "ledger", "items", true }, { ns.Browser.state.tab, ns.Browser.state.view,
				ns.Browser.state.soldOnly })
			assert.are.same({ "TOPLEFT", UIParent, "TOPLEFT", 120, -80 }, { parts.frame:GetPoint(1) })
			assert.are.equal("By item", parts.buttons.view:GetText())
		end)

		it("closes with its close button, even in combat", function()
			wow.inCombat = true
			_G.HideUIPanel = function() error("HideUIPanel is blocked for addons in combat") end
			wow.track("HideUIPanel")
			parts.close:_Click()
			assert.is_false(parts.frame:IsShown())
		end)

		it("puts the recipe columns back on the Crafts tab", function()
			parts.tabs[1]:_Click()
			assert.is_true(parts.buttons.profession:IsShown())
			assert.are.equal("Profession", parts.headers[2].label:GetText())
			assert.is_false(parts.headers[9]:IsShown())
		end)
	end)
end)
