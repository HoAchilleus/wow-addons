-- Is now a good time to sell? Learns when each item usually sells high or
-- low (Model/Timing.lua) and puts it in one line for its tooltip.
--
--   weekdays      from the daily price history (Auctionator's, kept by
--                 Profiteer), available straight away
--   time of day   from each full Auctionator scan: every item's price against
--                 its normal, recorded in the slot of the week it fell in
--   groups        items of the same kind (herbs, potions...) pooled, standing
--                 in for an item without enough data of its own
--   your sales    the weekday you most often sell an item on, as a note
--   patches       scheduled ones (Data/Patches.lua) and new game builds: the
--                 days around them are left out of the patterns, and the line
--                 warns before one and while prices settle after
--
-- ProfiteerDB.realms[auction house].timing = { [item] = slots text }
-- ProfiteerDB.builds = { [day] = "version.build" }
local _, ns = ...
local Timing, History, Store, Events, AuctionatorSource, Ledger =
	ns.Timing, ns.History, ns.Store, ns.Events, ns.AuctionatorSource, ns.Ledger

local MarketTiming = {}
ns.MarketTiming = MarketTiming

MarketTiming.NORMAL_SPAN = 7       -- days the normal price is taken over
MarketTiming.BEFORE_PATCH = 3      -- days before a patch left out of the patterns
MarketTiming.AFTER_PATCH = 7       -- days after a patch left out, and "settling"
MarketTiming.WARN_BEFORE = 14      -- days ahead a patch is mentioned
MarketTiming.MIN_OWN_SALES = 5     -- sales of an item before "you sell most on..."
MarketTiming.LOOKBACK = 120        -- days of history weekday patterns learn from
-- Items listed fewer than this on average have a lowest price that jumps
-- whenever one listing sells: too noisy to learn patterns of their own.
MarketTiming.MIN_LISTED = 3

local function timingTable()
	local realm = ProfiteerDB.realms[Store.RealmKey()] or {}
	ProfiteerDB.realms[Store.RealmKey()] = realm
	realm.timing = realm.timing or {}
	return realm.timing
end

-- The weekday (0 = Sunday) of a day. Days are consecutive, so it's the day
-- plus a fixed offset, found once from the calendar (rather than asking it
-- for every day of every item's history).
local weekdayOffset
function MarketTiming.Weekday(day)
	if not weekdayOffset then
		weekdayOffset = (date("*t", Store.DayStart(0) + 43200).wday - 1) % 7
	end
	return (day + weekdayOffset) % 7
end

---------------------------------------------------------------------------
-- Patches
---------------------------------------------------------------------------

local function dayOfDate(text)
	local y, m, d = text:match("^(%d+)-(%d+)-(%d+)$")
	return y and Store.DayOf(time({ year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 }))
end

-- Every patch: { day, name }, scheduled or seen as a new build, oldest first.
-- Worked out once until something changes (MarketTiming.Forget).
local patchCache
function MarketTiming.Patches()
	if patchCache then return patchCache end
	local patches = {}
	for _, patch in ipairs(ns.Data.Patches or {}) do
		local day = dayOfDate(patch.date)
		if day then patches[#patches + 1] = { day = day, name = patch.name } end
	end
	local days = {}
	for day in pairs(ProfiteerDB.builds or {}) do days[#days + 1] = day end
	table.sort(days)
	for i = 2, #days do
		if ProfiteerDB.builds[days[i]] ~= ProfiteerDB.builds[days[i - 1]] then
			patches[#patches + 1] = { day = days[i], name = "Patch " .. ProfiteerDB.builds[days[i]] }
		end
	end
	table.sort(patches, function(a, b) return a.day < b.day end)
	patchCache = patches
	return patches
end

-- Whether a day is too close to a patch to learn normal patterns from.
function MarketTiming.NearPatch(day, patches)
	for _, patch in ipairs(patches or MarketTiming.Patches()) do
		if day >= patch.day - MarketTiming.BEFORE_PATCH and day <= patch.day + MarketTiming.AFTER_PATCH then
			return true
		end
	end
	return false
end

-- The game build, noted for the day (the day a new one appears is a patch).
function MarketTiming.RecordBuild()
	if not GetBuildInfo then return end
	local version, build = GetBuildInfo()
	ProfiteerDB.builds = ProfiteerDB.builds or {}
	ProfiteerDB.builds[Store.Today()] = version .. "." .. build
	patchCache = nil
end

---------------------------------------------------------------------------
-- Learning from scans
---------------------------------------------------------------------------

-- After a full scan: every item seen today, as a ratio to its normal price,
-- added to the slot of the week it's now. Not near a patch. Returns how many
-- items were recorded.
function MarketTiming.RecordScan()
	local today = Store.Today()
	if MarketTiming.NearPatch(today) then return 0 end
	local slot = Timing.Slot(date("*t", time()))
	local history, timing, recorded = Store.History(), timingTable(), 0
	for _, item in ipairs(AuctionatorSource.Items()) do
		local price = AuctionatorSource.Price(item)
		local normal = price and AuctionatorSource.Age(item) == 0
			and History.Normal(history, item, today, MarketTiming.NORMAL_SPAN)
		if normal and normal > 0 then
			timing[item] = Timing.Record(timing[item], slot, price / normal)
			recorded = recorded + 1
		end
	end
	-- New prices for everything: patterns, deals and the window all refresh.
	Events.Fire(Events.PRICES_UPDATED)
	return recorded
end

---------------------------------------------------------------------------
-- Patterns, per item and per group (cached until prices change)
---------------------------------------------------------------------------

-- Items a frame when working out group patterns: about 4ms of work, measured
-- on 7,600 items of real history (0.6s in one go, a visible stall).
MarketTiming.BATCH = 50

local itemCache, groupCache = {}, nil
local generation = 0      -- bumped by Forget, so a build under way for old data stops

function MarketTiming.Forget()
	itemCache, groupCache, patchCache = {}, nil, nil
	generation = generation + 1
end

-- Items of the same kind: the game's item class and subclass.
local function groupOf(item)
	if not (C_Item and C_Item.GetItemInfoInstant) then return nil end
	local _, _, _, _, _, class, subclass = C_Item.GetItemInfoInstant(item)
	return class and (class .. ":" .. (subclass or 0))
end

local function itemPatterns(item)
	local cached = itemCache[item]
	if cached then return cached end
	local patches, since = MarketTiming.Patches(), Store.Today() - MarketTiming.LOOKBACK
	local recent, listed, listedDays = {}, 0, 0
	for _, d in ipairs(History.Get(Store.History(), item)) do
		if d.day >= since then
			recent[#recent + 1] = d
			if d.available then listed, listedDays = listed + d.available, listedDays + 1 end
		end
	end
	local thin = listedDays > 0 and listed / listedDays < MarketTiming.MIN_LISTED
	local weekdays, used = Timing.Weekdays(recent, MarketTiming.Weekday,
		function(day) return MarketTiming.NearPatch(day, patches) end)
	cached = thin and { slots = {}, weekdays = {}, days = used, thin = true }
		or { slots = Timing.Decode(timingTable()[item]), weekdays = weekdays, days = used }
	itemCache[item] = cached
	return cached
end

local function mergeInto(into, from)
	for key, stat in pairs(from) do into[key] = Timing.Merge(into[key] or Timing.New(), stat) end
end

-- Works out the pooled patterns per group from every item with a history, a
-- batch of items a frame so the game doesn't stall (thousands of items, each
-- with up to a year of history). Started after each price sync; the first
-- tooltip shown before it's done uses the item's own pattern alone.
function MarketTiming.Prepare()
	if groupCache then return end
	local mine = generation
	if MarketTiming.preparing == mine then return end
	MarketTiming.preparing = mine
	local history, timing = Store.History(), timingTable()
	local seen, items = {}, {}
	for item in pairs(history) do seen[item] = true end
	for item in pairs(timing) do seen[item] = true end
	for item in pairs(seen) do items[#items + 1] = item end
	local built, from = {}, 1
	local function step()
		if generation ~= mine then return end   -- the data changed: a newer build takes over
		for i = from, math.min(from + MarketTiming.BATCH - 1, #items) do
			local key = groupOf(items[i])
			if key then
				local group = built[key] or { slots = {}, weekdays = {} }
				local p = itemPatterns(items[i])
				mergeInto(group.slots, p.slots)
				mergeInto(group.weekdays, p.weekdays)
				built[key] = group
			end
		end
		from = from + MarketTiming.BATCH
		if from > #items then
			groupCache, MarketTiming.preparing = built, nil
		else
			C_Timer.After(0, step)
		end
	end
	C_Timer.After(0, step)
end

-- The pooled patterns per group, or {} while they're still being worked out.
local function groups()
	if groupCache then return groupCache end
	MarketTiming.Prepare()
	return {}
end

-- What's known about when an item sells high or low:
-- { slots, groupSlots, weekdays, groupWeekdays, days } for Model/Timing.lua.
function MarketTiming.Patterns(item)
	local p = itemPatterns(item)
	local key = groupOf(item)
	local group = key and groups()[key]
	return {
		slots = p.slots, weekdays = p.days >= Timing.MIN_DAYS and p.weekdays or nil, days = p.days, thin = p.thin,
		groupSlots = group and group.slots, groupWeekdays = group and group.weekdays,
	}
end

---------------------------------------------------------------------------
-- Your own sales
---------------------------------------------------------------------------

-- The weekday you most often sell an item on the AH, once you've sold it
-- enough; nil before.
function MarketTiming.YourBestDay(item)
	local counts, total = {}, 0
	for _, e in ipairs(Ledger.DB().events) do
		if e.kind == "sell_ah" and e.item == item then
			local weekday = MarketTiming.Weekday(Store.DayOf(e.t))
			counts[weekday] = (counts[weekday] or 0) + 1
			total = total + 1
		end
	end
	if total < MarketTiming.MIN_OWN_SALES then return nil end
	local best
	for weekday, n in pairs(counts) do
		if not best or n > counts[best] then best = weekday end
	end
	return best
end

---------------------------------------------------------------------------
-- The tooltip line
---------------------------------------------------------------------------

-- One line on whether now is a good time to sell an item on the AH:
-- { kind = "good" | "wait" | "poor" | "average" | "learning" | "patch", text }
-- or nil when it has no AH price.
function MarketTiming.Line(item)
	local price = AuctionatorSource.Price(item)
	local today = Store.Today()
	local normal = History.Normal(Store.History(), item, today, MarketTiming.NORMAL_SPAN)
	if not (price and normal and normal > 0) then return nil end

	local notes = {}
	local yourDay = MarketTiming.YourBestDay(item)
	if yourDay then notes[#notes + 1] = "you sell most on " .. Timing.DAY_NAMES[yourDay] end
	local line
	for _, patch in ipairs(MarketTiming.Patches()) do
		local daysTo = patch.day - today
		if daysTo >= -MarketTiming.AFTER_PATCH and daysTo < 0 then
			line = { kind = "patch", text = string.format("prices settling after %s (%d days ago)", patch.name, -daysTo) }
		end
	end

	if not line then
		local p = MarketTiming.Patterns(item)
		local known = Timing.Best(p)
		if not known and p.thin then
			line = { kind = "learning", text = "too few listed to see a pattern" }
		elseif not known and p.days < Timing.MIN_DAYS then
			line = { kind = "learning", text = string.format("learning (%d of %d days)", p.days, Timing.MIN_DAYS) }
		else
			line = Timing.Verdict(p, price / normal, Timing.Slot(date("*t", time())))
		end
	end
	if #notes > 0 then line.text = line.text .. " · " .. table.concat(notes, " · ") end
	return line
end

-- A note on a patch near today, for the browser window: one coming within
-- two weeks ("Raid release in 8 days (9 Dec)"), or prices settling after one
-- in the past week. Nil when there's none.
function MarketTiming.PatchNote()
	local today = Store.Today()
	for _, patch in ipairs(MarketTiming.Patches()) do
		local daysTo = patch.day - today
		if daysTo >= 0 and daysTo <= MarketTiming.WARN_BEFORE then
			local when = daysTo == 0 and "today" or daysTo == 1 and "tomorrow" or ("in " .. daysTo .. " days")
			return string.format("%s %s (%s)", patch.name, when, date("%d %b", Store.DayStart(patch.day) + 43200))
		elseif daysTo < 0 and daysTo >= -MarketTiming.AFTER_PATCH then
			return string.format("Prices settling after %s (%d day%s ago)", patch.name, -daysTo,
				daysTo == -1 and "" or "s")
		end
	end
	return nil
end

Events.On("PLAYER_LOGIN", MarketTiming.RecordBuild)
-- New prices: forget the old patterns and work out the new ones in the
-- background, ready before they're needed.
Events.On(Events.PRICES_UPDATED, function()
	MarketTiming.Forget()
	MarketTiming.Prepare()
end)
Events.On("PLAYER_LOGIN", function()
	-- Auctionator sets up its events at login too; wait a moment for it.
	C_Timer.After(5, function() AuctionatorSource.OnFullScan(MarketTiming.RecordScan) end)
end)
