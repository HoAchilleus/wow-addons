-- Background work: the batch runner (Core/Batches.lua), and the price sync
-- (Game/Sync.lua) reading Auctionator's records directly and only what's new.
local wow = require("wow")
local loadAddon = require("addon")

local NOW = 1890000000

local function drain()
	local frames = 0
	while wow.runTimers() > 0 do frames = frames + 1 end
	return frames
end

describe("Batches", function()
	local Batches, ms

	before_each(function()
		ms = nil
		wow.reset()
		Batches = loadAddon("Profiteer", { "Core/Batches.lua" }).Batches
	end)

	local function numbers(n)
		local list = {}
		for i = 1, n do list[i] = i end
		return list
	end

	it("works through items a slice per frame, then says it's done", function()
		Batches.MAX_ITEMS = 10
		local seen, finished = {}, false
		Batches.Run("job", numbers(25), function(i) seen[#seen + 1] = i end, function() finished = true end)
		assert.are.same({ 0, 25 }, { Batches.Progress("job") })
		wow.runTimers()
		assert.are.same({ 10, 25 }, { Batches.Progress("job") })
		assert.are.equal(3, drain())                          -- two more slices, then done
		assert.are.same(numbers(25), seen)
		assert.is_true(finished)
		assert.is_nil(Batches.Progress("job"))
	end)

	it("gives each frame a time budget when there's a clock", function()
		ms = 0
		_G.debugprofilestop = function() return ms end
		local done = 0
		Batches.Run("job", numbers(10), function() ms = ms + 1; done = done + 1 end)
		wow.runTimers()
		assert.are.equal(Batches.BUDGET_MS, done)             -- 1ms each: four fit in a frame
		drain()
		assert.are.equal(10, done)
		_G.debugprofilestop = nil
	end)

	it("drops a run when a newer one of the same name starts, or it's stopped", function()
		Batches.MAX_ITEMS = 1
		local old, new, oldDone = 0, 0, false
		Batches.Run("job", numbers(5), function() old = old + 1 end, function() oldDone = true end)
		wow.runTimers()
		Batches.Run("job", numbers(3), function() new = new + 1 end)
		drain()
		assert.are.same({ 1, 3, false }, { old, new, oldDone })
		Batches.Run("other", numbers(3), function() error("stopped runs don't go on") end)
		Batches.Stop("other")
		drain()
		local finished = false
		Batches.Run("last", numbers(1), function() end, function() finished = true end)
		wow.runTimers()                                       -- all items done, not yet finished
		Batches.Stop("last")
		drain()
		assert.is_false(finished)                             -- stopped: its result is out of date
	end)
end)

describe("Profiteer price sync", function()
	local ns, today, db

	local HERB, NEW_HERB, GONE = 2447, 2449, 999002

	-- An Auctionator record as it saves them: day keys as text, the low only
	-- when below the high.
	local function record(days)
		local entry = { h = {}, l = {}, a = {}, m = 0 }
		for day, d in pairs(days) do
			local key = tostring(day)
			entry.h[key], entry.a[key] = d[2], d[3]
			if d[1] < d[2] then entry.l[key] = d[1] end
		end
		return entry
	end

	local function sync()
		local result
		assert.is_true(ns.Sync.Run(function(copied, newRecipes) result = { copied, newRecipes } end))
		drain()
		return result[1], result[2]
	end

	before_each(function()
		wow.reset({
			time = function(t) return t and os.time(t) or NOW end,
			date = function(fmt, t) return os.date(fmt, t or NOW) end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Auctionator", "ProfiteerBrowser",
			"Profiteer_OnAddonCompartmentClick", "Profiteer_ToggleBrowser", "BINDING_HEADER_PROFITEER",
			"BINDING_NAME_PROFITEER_TOGGLE")
		db = {}
		_G.Auctionator = {
			API = { v1 = {
				GetAuctionPriceByItemID = function() return nil end,
				GetAuctionAgeByItemID = function() error("reads the record instead") end,
			} },
			Database = { db = db, GetPriceHistory = function() error("reads the record instead") end },
			State = { CurrentRealm = "PvE Horde" },
		}
		ns = loadAddon("Profiteer")
		ns.Data.Patches = {}
		wow.fire("ADDON_LOADED", "Profiteer")
		today = ns.Store.Today()
	end)

	it("copies an item's whole history the first time, from Auctionator's record", function()
		db[tostring(HERB)] = record({ [today - 2] = { 8, 12, 40 }, [today] = { 10, 10, 5 } })
		assert.are.equal(2, (sync()))
		assert.are.same({
			{ day = today - 2, low = 8, high = 12, available = 40 },
			{ day = today, low = 10, high = 10, available = 5 },
		}, ns.History.Get(ns.Store.History(), HERB))
	end)

	it("then reads only the days since the last sync", function()
		db[tostring(HERB)] = record({ [today - 2] = { 8, 12, 40 }, [today] = { 10, 10, 5 } })
		sync()
		db[tostring(HERB)].h[tostring(today - 2)] = 99        -- past days don't change: not read again
		db[tostring(HERB)].h[tostring(today)] = 11            -- today's do, with each scan
		db[tostring(HERB)].l[tostring(today)] = 10
		db[tostring(NEW_HERB)] = record({ [today - 9] = { 3, 3, 1 } })   -- new to the history: all of it
		assert.are.equal(2, (sync()))
		local herb = ns.Store.History()[HERB]
		assert.are.equal("8:12:40", herb[today - 2])
		assert.are.equal("10:11:5", herb[today])
		assert.are.equal("3:3:1", ns.Store.History()[NEW_HERB][today - 9])
	end)

	it("forgets days past the history setting, once a day", function()
		ProfiteerDB.settings.historyDays = 30
		ns.Store.History()[GONE] = { [today - 31] = "1:1:", [today - 5] = "2:2:" }
		sync()
		assert.are.same({ [today - 5] = "2:2:" }, ns.Store.History()[GONE])
		assert.are.equal(today, ProfiteerDB.realms["PvE Horde"].synced.pruned)
		ns.Store.History()[GONE][today - 40] = "1:1:"
		sync()                                                -- already pruned today
		assert.are.equal("1:1:", ns.Store.History()[GONE][today - 40])
	end)

	it("knows what Auctionator saw today from its record", function()
		db[tostring(HERB)] = record({ [today] = { 10, 10, 5 } })
		db[tostring(NEW_HERB)] = record({ [today - 3] = { 3, 3, 1 } })
		assert.is_true(ns.AuctionatorSource.SeenOn(HERB, today))
		assert.is_false(ns.AuctionatorSource.SeenOn(NEW_HERB, today))
		assert.is_false(ns.AuctionatorSource.SeenOn(GONE, today))
	end)

	it("says when /pf sync is done", function()
		db[tostring(HERB)] = record({ [today] = { 10, 10, 5 } })
		SlashCmdList.PROFITEER("sync")
		assert.matches("Syncing", wow.printed[#wow.printed])
		drain()
		assert.matches("Copied 1 item%-days", wow.printed[#wow.printed])
	end)
end)
