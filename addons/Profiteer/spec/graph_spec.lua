-- The Graph tab: the series it plots, and drawing them.
local wow = require("wow")
local loadAddon = require("addon")

local NOW = 1890000000

describe("Profiteer graph", function()
	local ns, today

	-- A sale on a day (`ago` days before today) with a cash profit.
	local function saleDaysAgo(ago, profit)
		local t = ns.Store.DayStart(today - ago) + 3600
		ns.Ledger.Sell({ t = t, who = "Crafter-5106" }, "sell_ah", 2447, 1, profit)   -- held nothing: costed at 0
	end

	before_each(function()
		wow.reset({
			time = function(t) return t and os.time(t) or NOW end,
			date = os.date,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "ProfiteerBrowser",
			"Profiteer_OnAddonCompartmentClick", "Profiteer_ToggleBrowser", "BINDING_HEADER_PROFITEER",
			"BINDING_NAME_PROFITEER_TOGGLE")
		ns = loadAddon("Profiteer")
		wow.fire("ADDON_LOADED", "Profiteer")
		today = ns.Store.Today()
	end)

	describe("series", function()
		it("gives profit per day, with a day for every day in the period", function()
			saleDaysAgo(0, 500)
			saleDaysAgo(2, 300)
			saleDaysAgo(2, -100)
			saleDaysAgo(10, 999)                                  -- before the last 7 days
			local series = ns.Graph.Series("profit", "7")
			assert.are.equal(7, #series.days)
			assert.are.equal(today, series.days[7])
			assert.are.same({ 0, 0, 0, 0, 200, 0, 500 }, series.values)
			assert.are.equal("change", series.kind)
		end)

		it("runs a total from everything before the period", function()
			saleDaysAgo(10, 1000)
			saleDaysAgo(1, 200)
			local series = ns.Graph.Series("running", "7")
			assert.are.same({ 1000, 1000, 1000, 1000, 1000, 1200, 1200 }, series.values)
			assert.are.equal("level", series.kind)
		end)

		it("nets every gold source per day", function()
			ns.Money.Add(today, "quest", 800)
			ns.Money.Add(today, "repair", -300)
			assert.are.equal(500, ns.Graph.Series("gold", "7").values[7])
		end)

		it("carries the gold on your characters into days without a figure", function()
			ProfiteerDB.gold = { [today - 9] = 5000, [today - 3] = 7000 }
			assert.are.same({ 5000, 5000, 5000, 7000, 7000, 7000, 7000 }, ns.Graph.Series("balance", "7").values)
		end)

		it("takes running costs off profit, but not purchases", function()
			saleDaysAgo(0, 5000)
			for source, delta in pairs({ trade = -900, travel = -100, repair = -200, training = -300, quest = -400,
				ah_purchase = -7000, vendor_purchase = -8000, loot = 50 }) do
				ns.Money.Add(today, source, delta)
			end
			ns.Money.Add(today, "trade", 100)              -- trades count net
			ns.Money.Add(today, "quest", 1000)             -- rewards don't make up for costs
			local series = ns.Graph.Series("net", "7")
			assert.are.equal(5000 - 800 - 100 - 200 - 300 - 400, series.values[7])
			local text = table.concat(ns.Graph.Summary(series, "7"):Text(), "\n")
			assert.matches("\nSales profit: 50s\n", text)
			assert.matches("\nPlayer trades: %-8s\n", text)
			assert.are.equal(5000, ns.Graph.Series("profit", "7").values[7])
		end)

		it("counts AH deposits less those returned, once both are recorded", function()
			assert.are.equal(today + 1, ProfiteerDB.depositsFrom)
			ns.Money.Add(today, "ah_deposit", -500)
			assert.are.equal(0, ns.Graph.Series("net", "7").values[7])
			ProfiteerDB.depositsFrom = today
			saleDaysAgo(0, 1000)
			ns.Ledger.DB().events[1].deposit = 200
			assert.are.equal(1000 - 300, ns.Graph.Series("net", "7").values[7])
		end)

		it("starts all time at the first day with anything", function()
			saleDaysAgo(3, 100)
			local series = ns.Graph.Series("profit", "all")
			assert.are.equal(4, #series.days)
			assert.are.equal(today - 3, series.days[1])
		end)

		it("sums a period up: total, average, best and worst days", function()
			saleDaysAgo(0, 500)
			saleDaysAgo(1, -200)
			local text = table.concat(ns.Graph.Summary(ns.Graph.Series("profit", "7"), "7"):Text(), "\n")
			assert.matches("^Profit per day\nLast 7 days\n", text)
			assert.matches("\nTotal: 3s\n", text)
			assert.matches("\nAverage: 43c %(a day%)\n", text)
			assert.matches("\nBest: 5s %(", text)
			assert.matches("\nWorst: %-2s %(", text)
		end)

		it("gives a level's latest figure and its change", function()
			ProfiteerDB.gold = { [today - 6] = 10000, [today] = 25000 }
			local text = table.concat(ns.Graph.Summary(ns.Graph.Series("balance", "7"), "7"):Text(), "\n")
			assert.matches("\nGold: 2g 50s\n", text)
			assert.matches("\nChange: 1g 50s %(since", text)
		end)
	end)

	describe("tab", function()
		local parts

		before_each(function()
			saleDaysAgo(0, 500)
			saleDaysAgo(1, -200)
			SlashCmdList.PROFITEER("")
			parts = ns.Browser._Parts()
			parts.tabs[4]:_Click()
		end)

		it("swaps the table for a chart, with series and period dropdowns", function()
			assert.are.equal("graph", ns.Browser.state.tab)
			assert.is_true(parts.chart.frame:IsShown())
			assert.is_false(parts.buttons.search:IsShown())
			assert.is_true(parts.buttons.series:IsShown())
			assert.are.equal("Profit per day", parts.buttons.series:GetText())
			assert.are.equal("Last 30 days", parts.buttons.graphPeriod:GetText())
			assert.matches("^Profit per day, 30 days", parts.footer:GetText())
		end)

		it("draws a bar per day, green up and red down, with the scale and dates", function()
			local chart = parts.chart
			assert.are.equal(30, chart.shown)
			local up, down = chart.bars[30], chart.bars[29]
			assert.is_true(up:IsShown())
			assert.are.same({ 0.2, 0.8, 0.2, 0.9 }, up._color)
			assert.are.same({ 0.9, 0.25, 0.25, 0.9 }, down._color)
			assert.is_false(chart.bars[1]:IsShown())          -- nothing that day
			assert.are.equal("5s", ns.Format.Plain(chart.labels.top:GetText()))
			assert.are.equal("-2s", ns.Format.Plain(chart.labels.bottom:GetText()))
			assert.are.equal(ns.Graph.DayText(today), chart.dates[3]:GetText())
		end)

		it("shows the series summed up in the details panel", function()
			assert.matches("\nTotal: 3s\n", parts.details:Text())
		end)

		it("says when there's nothing to plot", function()
			parts.buttons.series:_MenuItems()[4].choose()     -- gold on characters: none recorded
			assert.matches("Nothing recorded yet", parts.chart.empty:GetText())
		end)

		it("goes back to the table on another tab, and remembers the series", function()
			parts.buttons.series:_MenuItems()[2].choose()
			parts.tabs[3]:_Click()
			assert.is_false(parts.chart.frame:IsShown())
			assert.are.equal("running", ProfiteerDB.settings.browser.series)
		end)
	end)
end)
