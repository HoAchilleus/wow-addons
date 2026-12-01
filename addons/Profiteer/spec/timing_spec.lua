-- Sell timing: the patterns (Model/Timing.lua) and learning them in the game
-- (Game/MarketTiming.lua).
local wow = require("wow")
local loadAddon = require("addon")

local NOW = 1890000000

describe("Timing model", function()
	local Timing

	before_each(function()
		Timing = loadAddon("Profiteer", { "Model/Timing.lua" }).Timing
	end)

	local function stats(values)
		local s = Timing.New()
		for _, v in ipairs(values) do Timing.Add(s, v) end
		return s
	end

	it("names slots of the week", function()
		local slot = Timing.Slot({ wday = 4, hour = 18 })    -- Wednesday, 6pm
		assert.are.equal(3 * 6 + 4, slot)
		assert.are.equal("Wed evening", Timing.SlotText(slot))
		assert.are.equal("Sun night", Timing.SlotText(Timing.Slot({ wday = 1, hour = 1 })))
	end)

	it("keeps running statistics, and merges them", function()
		local s = stats({ 1, 2, 3, 4 })
		assert.are.equal(4, s.n)
		assert.are.near(2.5, s.mean, 1e-9)
		assert.are.near(5, s.m2, 1e-9)               -- the sum of squared differences from the mean
		local merged = Timing.Merge(stats({ 1, 2 }), stats({ 3, 4 }))
		assert.are.near(2.5, merged.mean, 1e-9)
		assert.are.near(5, merged.m2, 1e-9)
	end)

	it("only calls a pattern real when it stands clear of its noise", function()
		assert.is_nil(Timing.Significant(stats({ 0.2, 0.2 })))                     -- too few
		assert.are.near(0.2, Timing.Significant(stats({ 0.19, 0.2, 0.21, 0.2 })), 1e-9)
		assert.is_nil(Timing.Significant(stats({ 0.5, -0.4, 0.3, -0.3 })))         -- all over the place
	end)

	it("stores slots as text and reads them back", function()
		local text = Timing.Record(nil, 22, 1.2)
		text = Timing.Record(text, 22, 1.2)
		text = Timing.Record(text, 5, 0.9)
		local slots = Timing.Decode(text)
		assert.are.equal(2, slots[22].n)
		assert.are.near(math.log(1.2), slots[22].mean, 1e-5)
		assert.are.near(math.log(0.9), slots[5].mean, 1e-5)
	end)

	-- Four weeks of daily lows, 100 every day but 120 on Wednesdays (weekday 3).
	local function wednesdaysHigh()
		local days = {}
		for day = 1, 28 do days[#days + 1] = { day = day, low = day % 7 == 3 and 120 or 100 } end
		return days
	end
	local function weekdayOf(day) return day % 7 end

	it("finds the days of the week an item sells high", function()
		local weekdays, used = Timing.Weekdays(wednesdaysHigh(), weekdayOf)
		assert.are.near(math.log(1.2), Timing.Significant(weekdays[3]), 1e-9)
		assert.are.equal(0, Timing.Significant(weekdays[1]))
		assert.is_true(used >= 20)
	end)

	it("leaves out days near a patch", function()
		local _, used = Timing.Weekdays(wednesdaysHigh(), weekdayOf, function(day) return day > 14 end)
		assert.is_true(used <= 14)
	end)

	describe("verdict", function()
		local p
		before_each(function()
			p = { weekdays = Timing.Weekdays(wednesdaysHigh(), weekdayOf) }
		end)
		local MONDAY_NOON = Timing.Slot({ wday = 2, hour = 12 })
		local WEDNESDAY = Timing.Slot({ wday = 4, hour = 12 })

		it("says to wait for the usual best day, by day when that's all that's known", function()
			assert.are.same({ kind = "wait", text = "wait, usually +20% on Wed" }, Timing.Verdict(p, 1.0, MONDAY_NOON))
		end)

		it("says now's good when the price is well over normal", function()
			assert.are.same({ kind = "good", text = "good time, +15% vs usual" }, Timing.Verdict(p, 1.15, MONDAY_NOON))
		end)

		it("says average on the best day itself, at the usual price", function()
			assert.are.same({ kind = "average", text = "average time" }, Timing.Verdict(p, 1.05, WEDNESDAY))
		end)

		it("says poor when the price is low and there's nothing better coming", function()
			assert.are.same({ kind = "poor", text = "poor time, -15% vs usual" }, Timing.Verdict({}, 0.87, MONDAY_NOON))
		end)

		it("names the time of day when scans show it", function()
			local evening = Timing.Slot({ wday = 6, hour = 19 })   -- Friday evening
			local text
			for _, ratio in ipairs({ 1.3, 1.31, 1.29, 1.3 }) do text = Timing.Record(text, evening, ratio) end
			p.slots = Timing.Decode(text)
			assert.are.same({ kind = "wait", text = "wait, usually +30% on Fri evening" }, Timing.Verdict(p, 1.0, MONDAY_NOON))
		end)
	end)
end)

describe("Profiteer sell timing", function()
	local ns, today, prices, ages, scanListener, build

	local HERB, OTHER_HERB, POTION = 13463, 13465, 13454

	before_each(function()
		prices, ages, build = { [HERB] = 2000, [OTHER_HERB] = 1200, [POTION] = 12000 }, {}, "71139"
		wow.reset({
			time = function(t) return t and os.time(t) or NOW end,
			date = function(fmt, t) return os.date(fmt, t or NOW) end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
			GetBuildInfo = function() return "1.60.1", build end,
			C_Item = { GetItemInfoInstant = function(item)
				local class = item == POTION and 0 or 7                    -- herbs: trade goods
				return item, nil, nil, nil, nil, class, item == POTION and 1 or 9
			end },
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Auctionator", "ProfiteerBrowser",
			"Profiteer_OnAddonCompartmentClick", "Profiteer_ToggleBrowser", "BINDING_HEADER_PROFITEER",
			"BINDING_NAME_PROFITEER_TOGGLE")
		_G.Auctionator = {
			API = { v1 = {
				GetAuctionPriceByItemID = function(_, item) return prices[item] end,
				GetAuctionAgeByItemID = function(_, item) return ages[item] or 0 end,
			} },
			Database = { db = { [tostring(HERB)] = {}, [tostring(OTHER_HERB)] = {}, ["gr:1:2"] = {} },
				GetPriceHistory = function() return {} end },
			State = { CurrentRealm = "PvE Horde" },
			EventBus = { Register = function(_, listener) scanListener = listener end },
			FullScan = { Events = { ScanComplete = "replicate_scan_complete" } },
		}
		ns = loadAddon("Profiteer")
		ns.Data.Patches = {}
		wow.fire("ADDON_LOADED", "Profiteer")
		wow.fire("PLAYER_LOGIN")
		wow.runTimers()
		today = ns.Store.Today()
	end)

	-- Daily history for an item: `low(day)` for each of the last `n` days before today.
	local function history(item, n, low)
		local days = {}
		for day = today - n, today - 1 do days[day] = low(day) .. ":" .. low(day) .. ":" end
		ns.Store.History()[item] = days
		ns.MarketTiming.Forget()
	end
	local function onWeekday(weekday, high, normal)
		return function(day) return ns.MarketTiming.Weekday(day) == weekday and high or normal end
	end
	local todayWeekday

	before_each(function() todayWeekday = ns.MarketTiming.Weekday(today) end)

	it("listens for full scans, and lists every plain item Auctionator prices", function()
		assert.is_not_nil(scanListener)
		local items = ns.AuctionatorSource.Items()
		table.sort(items)
		assert.are.same({ HERB, OTHER_HERB }, items)            -- not the gear kept per suffix
	end)

	it("records each full scan into the slot of the week it's in", function()
		history(HERB, 10, function() return 1600 end)            -- normally 16s; 20s now
		scanListener.ReceiveEvent()
		while wow.runTimers() > 0 do end
		local slots = ns.Timing.Decode(ProfiteerDB.realms["PvE Horde"].timing[HERB])
		local slot = ns.Timing.Slot(os.date("*t", NOW))
		assert.are.equal(1, slots[slot].n)
		assert.are.near(math.log(2000 / 1600), slots[slot].mean, 1e-5)
		assert.is_nil(ProfiteerDB.realms["PvE Horde"].timing[OTHER_HERB])   -- no normal price yet
	end)

	it("skips items not seen today", function()
		history(HERB, 10, function() return 1600 end)
		ages[HERB] = 2
		scanListener.ReceiveEvent()
		while wow.runTimers() > 0 do end
		assert.is_nil(ProfiteerDB.realms["PvE Horde"].timing[HERB])
	end)

	it("says it's learning until there's enough history", function()
		history(HERB, 5, function() return 2000 end)
		assert.are.same({ kind = "learning", text = "learning (5 of 14 days)" }, ns.MarketTiming.Line(HERB))
	end)

	it("says to wait for the weekday an item usually sells high", function()
		local best = (todayWeekday + 3) % 7
		history(HERB, 35, onWeekday(best, 2400, 2000))
		local line = ns.MarketTiming.Line(HERB)
		assert.are.equal("wait", line.kind)
		assert.are.equal("wait, usually +20% on " .. ns.Timing.DAY_NAMES[best], line.text)
	end)

	it("says now's a good time when today's price is well over normal", function()
		history(HERB, 35, function() return 1700 end)
		assert.are.same({ kind = "good", text = "good time, +18% vs usual" }, ns.MarketTiming.Line(HERB))
	end)

	it("doesn't learn from items too thinly listed to read", function()
		local best = (todayWeekday + 3) % 7
		local days = {}
		for day = today - 35, today - 1 do
			local low = ns.MarketTiming.Weekday(day) == best and 2400 or 2000
			days[day] = low .. ":" .. low .. ":1"                -- one listed: its low jumps when it sells
		end
		ns.Store.History()[POTION] = days
		ns.MarketTiming.Forget()
		assert.are.same({ kind = "learning", text = "too few listed to see a pattern" }, ns.MarketTiming.Line(POTION))
	end)

	it("borrows its group's pattern for an item without enough history", function()
		local best = (todayWeekday + 3) % 7
		history(HERB, 35, onWeekday(best, 2400, 2000))
		ns.Store.History()[OTHER_HERB] = { [today - 1] = "1200:1200:" }   -- one day: not enough alone
		ns.MarketTiming.Forget()
		ns.MarketTiming.Prepare()
		while wow.runTimers() > 0 do end                          -- the group patterns, worked out
		local line = ns.MarketTiming.Line(OTHER_HERB)
		assert.are.equal("wait", line.kind)
	end)

	it("works out group patterns a batch a frame, without holding up a tooltip", function()
		local best = (todayWeekday + 3) % 7
		history(HERB, 35, onWeekday(best, 2400, 2000))
		ns.Store.History()[OTHER_HERB] = { [today - 1] = "1200:1200:" }
		for item = 1, 50 do ns.Store.History()[100000 + item] = { [today - 1] = "5:5:" } end
		ns.Batches.MAX_ITEMS = 10
		ns.MarketTiming.Forget()
		-- The first tooltip doesn't wait: the item's own pattern, alone, for now.
		assert.are.equal("learning", ns.MarketTiming.Line(OTHER_HERB).kind)
		local frames = 0
		while wow.runTimers() > 0 do frames = frames + 1 end
		assert.is_true(frames >= 5)                                -- 52 items, 10 a frame
		assert.are.equal("wait", ns.MarketTiming.Line(OTHER_HERB).kind)
	end)

	it("starts again when prices change partway through", function()
		history(HERB, 35, function() return 2000 end)
		ns.Batches.MAX_ITEMS = 1
		ns.MarketTiming.Forget()
		ns.MarketTiming.Prepare()
		wow.runTimers()                                            -- one batch in
		ns.Events.Fire(ns.Events.PRICES_UPDATED)                   -- new prices: start over
		while wow.runTimers() > 0 do end
		assert.is_nil(ns.Batches.Progress("patterns"))          -- finished, with the new data
	end)

	describe("patches", function()
		it("notes a scheduled patch coming up in the window, not on tooltips", function()
			history(HERB, 35, function() return 2000 end)
			ns.Data.Patches = { { date = os.date("%Y-%m-%d", NOW + 8 * 86400), name = "Raid release" } }
			assert.are.equal("average time", ns.MarketTiming.Line(HERB).text)
			local note = "Raid release in 8 days (" .. os.date("%d %b", NOW + 8 * 86400) .. ")"
			assert.are.equal(note, ns.MarketTiming.PatchNote())
			SlashCmdList.PROFITEER("")
			assert.are.equal(note, ns.Browser._Parts().patchNote:GetText())
		end)

		it("notes nothing with no patch near", function()
			ns.Data.Patches = { { date = os.date("%Y-%m-%d", NOW + 30 * 86400), name = "Raid release" } }
			assert.is_nil(ns.MarketTiming.PatchNote())
			SlashCmdList.PROFITEER("")
			assert.are.equal("", ns.Browser._Parts().patchNote:GetText())
		end)

		it("says prices are settling just after one", function()
			history(HERB, 35, function() return 2000 end)
			ns.Data.Patches = { { date = os.date("%Y-%m-%d", NOW - 2 * 86400), name = "Raid release" } }
			assert.are.same({ kind = "patch", text = "prices settling after Raid release (2 days ago)" },
				ns.MarketTiming.Line(HERB))
			assert.are.equal("Prices settling after Raid release (2 days ago)", ns.MarketTiming.PatchNote())
		end)

		it("doesn't learn from scans near a patch", function()
			history(HERB, 10, function() return 1600 end)
			ns.Data.Patches = { { date = os.date("%Y-%m-%d", NOW + 2 * 86400), name = "Raid release" } }
			scanListener.ReceiveEvent()
			while wow.runTimers() > 0 do end
			assert.is_nil((ProfiteerDB.realms["PvE Horde"].timing or {})[HERB])
		end)

		it("notices a new game build as a patch", function()
			ProfiteerDB.builds = { [today - 3] = "1.60.1.70000" }
			build = "71139"
			ns.MarketTiming.RecordBuild()
			local patches = ns.MarketTiming.Patches()
			assert.are.same({ day = today, name = "Patch 1.60.1.71139" }, patches[1])
		end)
	end)

	it("notes the weekday you sell an item most, after enough sales", function()
		history(HERB, 35, function() return 2000 end)
		local onTuesday = NOW - ((todayWeekday - 2) % 7) * 86400
		for _ = 1, 5 do
			ns.Ledger.Sell({ t = onTuesday, who = "Crafter-5106" }, "sell_ah", HERB, 1, 2000)
		end
		assert.matches(" · you sell most on Tue$", ns.MarketTiming.Line(HERB).text)
	end)

	describe("on tooltips, for what the best use sells", function()
		local function sellLine(item)
			for _, line in ipairs(ns.Tooltip.Lines(item)) do
				if line[1]:match("^  Sell") then return line[1] end
			end
		end

		it("times the crafted item when the advice is to craft", function()
			-- Greater Arcane Elixir (13454): 3 Dreamfoil, Mountain Silversage, Crystal Vial. Known, and
			-- worth far more than selling the Dreamfoil.
			ProfiteerDB.characters["Crafter-5106"] = { known = { [17573] = true } }
			history(POTION, 35, function() return 10000 end)        -- the elixir: 120s now, normally 100s
			history(HERB, 35, function() return 2000 end)
			assert.are.equal("craft", ns.Advice.For(HERB).best.how)
			assert.are.equal("  Sell Greater Arcane Elixir: good time, +20% vs usual", sellLine(HERB))
		end)

		it("leaves it off when the advice is to vendor", function()
			history(HERB, 35, function() return 2000 end)
			prices[HERB] = 1                                           -- the AH pays less than a vendor
			assert.are.equal("vendor", ns.Advice.For(HERB).best.how)
			assert.is_nil(sellLine(HERB))
		end)
	end)

	it("adds the line to the item's tooltip", function()
		history(HERB, 35, function() return 1700 end)
		local found
		for _, line in ipairs(ns.Tooltip.Lines(HERB)) do
			if line[1]:match("^  Sell: ") then found = line[1] end
		end
		assert.are.equal("  Sell: good time, +18% vs usual", found)
	end)
end)
