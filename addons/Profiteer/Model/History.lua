-- Daily auction price history, kept longer than Auctionator keeps it.
--
-- Auctionator records, per item and day, the lowest and highest minimum
-- buyout it saw and the most units listed. It drops days after a few weeks;
-- Profiteer copies them into its own saved variables (see Store) on every
-- merge, so the history builds up for as long as you like.
local _, ns = ...

local History = {}
ns.History = History

local function pack(low, high, available)
	return string.format("%d:%d:%s", low, high, available and string.format("%d", available) or "")
end

local function unpackDay(value)
	local low, high, available = value:match("^(%d+):(%d+):(%d*)$")
	return tonumber(low), tonumber(high), tonumber(available)
end

-- Copies days into `history` ([item] = { [day] = packed }). `source(item)`
-- returns that item's days as a list of { day, low, high, available }.
-- A day already stored is replaced: the source saw the whole day.
-- Returns how many item-days were added or changed.
function History.Merge(history, items, source)
	local changed = 0
	for _, item in ipairs(items) do changed = changed + History.MergeItem(history, item, source(item)) end
	return changed
end

-- The same for one item's `days`.
function History.MergeItem(history, item, days)
	if not days or #days == 0 then return 0 end
	local stored, changed = history[item] or {}, 0
	for _, d in ipairs(days) do
		if d.day and d.low and d.high then
			local value = pack(d.low, d.high, d.available)
			if stored[d.day] ~= value then
				stored[d.day] = value
				changed = changed + 1
			end
		end
	end
	if next(stored) then history[item] = stored end
	return changed
end

-- An item's history, oldest day first: { day, low, high, available }.
function History.Get(history, item)
	local list = {}
	for day, value in pairs(history[item] or {}) do
		local low, high, available = unpackDay(value)
		list[#list + 1] = { day = day, low = low, high = high, available = available }
	end
	table.sort(list, function(a, b) return a.day < b.day end)
	return list
end

-- Forgets days before `firstDay`. Returns how many were dropped.
function History.Prune(history, firstDay)
	local items, dropped = {}, 0
	for item in pairs(history) do items[#items + 1] = item end
	for _, item in ipairs(items) do dropped = dropped + History.PruneItem(history, item, firstDay) end
	return dropped
end

-- The same for one item.
function History.PruneItem(history, item, firstDay)
	local days, dropped = history[item], 0
	if not days then return 0 end
	for day in pairs(days) do
		if day < firstDay then
			days[day] = nil
			dropped = dropped + 1
		end
	end
	if not next(days) then history[item] = nil end
	return dropped
end

-- How an item has been trading over the `span` days up to and including today:
--   days       how many of those days it was listed
--   available  the average number listed on those days (nil if unknown)
--   latest     the most recent day's low
-- Looks the span's days up one by one: far cheaper than History.Get, which
-- unpacks and sorts every day kept (up to a year), for thousands of items.
function History.Stats(history, item, today, span)
	local stored = history[item] or {}
	local days, availableSum, availableDays = 0, 0, 0
	for day = today - span + 1, today do
		local value = stored[day]
		if value then
			days = days + 1
			local _, _, available = unpackDay(value)
			if available then
				availableSum, availableDays = availableSum + available, availableDays + 1
			end
		end
	end
	local latest, latestDay
	for day, value in pairs(stored) do
		if not latestDay or day > latestDay then latest, latestDay = value, day end
	end
	latest = latest and (unpackDay(latest))
	return {
		days = days,
		available = availableDays > 0 and availableSum / availableDays or nil,
		latest = latest,
	}
end

-- The median of the daily lows over the last `span` days before `today`
-- (today not counted): a "normal" price that one odd day doesn't move.
function History.Normal(history, item, today, span)
	local stored = history[item] or {}
	local lows = {}
	for day = today - span, today - 1 do
		local value = stored[day]
		if value then lows[#lows + 1] = (unpackDay(value)) end
	end
	if #lows == 0 then return nil, 0 end
	table.sort(lows)
	local mid = (#lows + 1) / 2
	local median = (lows[math.floor(mid)] + lows[math.ceil(mid)]) / 2
	return median, #lows
end
