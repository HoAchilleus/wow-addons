-- When an item usually sells high or low: patterns by day of the week and
-- time of day, learnt from prices, as ratios to the item's normal price. No
-- game API here.
--
-- Prices are compared on a log scale (so +10% and -10% weigh the same), and a
-- pattern only counts when it stands clear of the item's own day-to-day
-- noise: its average at least twice its standard error, from at least
-- MIN_SAMPLES samples.
--
-- Slots: the week split into 42 four-hour blocks, numbered from 0: slot =
-- weekday * 6 + block, where weekday 0 is Sunday and block 0 is midnight to
-- 4am. Each slot keeps a running count, mean and spread (Welford's method),
-- stored as text: "slot:n:mean:m2;..."
local _, ns = ...

local Timing = {}
ns.Timing = Timing

Timing.BLOCKS = 6                -- four-hour blocks a day
Timing.SLOTS = 7 * Timing.BLOCKS
Timing.MIN_SAMPLES = 4          -- e.g. four Wednesdays, or four scans in a slot
Timing.MIN_DAYS = 14             -- days of history before weekday patterns count
Timing.WINDOW = 3                -- days either side for a day's "normal" in history
Timing.GOOD = math.log(1.10)     -- 10% over normal is worth calling out

Timing.DAY_NAMES = { [0] = "Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat" }
Timing.BLOCK_NAMES = { [0] = "night", "early morning", "morning", "afternoon", "evening", "late evening" }

-- The slot a local time falls in, from date("*t") fields.
function Timing.Slot(t)
	return (t.wday - 1) * Timing.BLOCKS + math.floor(t.hour / 4)
end

function Timing.SlotText(slot)
	return Timing.DAY_NAMES[math.floor(slot / Timing.BLOCKS)] .. " " .. Timing.BLOCK_NAMES[slot % Timing.BLOCKS]
end

---------------------------------------------------------------------------
-- Running statistics
---------------------------------------------------------------------------

-- Adds a sample to a { n, mean, m2 } (Welford's method).
function Timing.Add(stat, x)
	stat.n = stat.n + 1
	local delta = x - stat.mean
	stat.mean = stat.mean + delta / stat.n
	stat.m2 = stat.m2 + delta * (x - stat.mean)
	return stat
end

-- Combines two { n, mean, m2 }.
function Timing.Merge(a, b)
	if a.n == 0 then return { n = b.n, mean = b.mean, m2 = b.m2 } end
	if b.n == 0 then return { n = a.n, mean = a.mean, m2 = a.m2 } end
	local n = a.n + b.n
	local delta = b.mean - a.mean
	return { n = n, mean = a.mean + delta * b.n / n, m2 = a.m2 + b.m2 + delta * delta * a.n * b.n / n }
end

function Timing.New() return { n = 0, mean = 0, m2 = 0 } end

-- The stat's mean if it's a real pattern (clear of its noise), else nil.
function Timing.Significant(stat)
	if not stat or stat.n < Timing.MIN_SAMPLES then return nil end
	local variance = stat.m2 / (stat.n - 1)
	local se = math.sqrt(variance / stat.n)
	if math.abs(stat.mean) < 2 * se then return nil end
	return stat.mean
end

---------------------------------------------------------------------------
-- Slots, stored as text
---------------------------------------------------------------------------

function Timing.Decode(text)
	local slots = {}
	for slot, n, mean, m2 in (text or ""):gmatch("(%d+):(%d+):([%-%d%.e]+):([%-%d%.e]+)") do
		slots[tonumber(slot)] = { n = tonumber(n), mean = tonumber(mean), m2 = tonumber(m2) }
	end
	return slots
end

function Timing.Encode(slots)
	local parts = {}
	for slot = 0, Timing.SLOTS - 1 do
		local s = slots[slot]
		if s and s.n > 0 then
			parts[#parts + 1] = string.format("%d:%d:%.5f:%.5f", slot, s.n, s.mean, s.m2)
		end
	end
	return table.concat(parts, ";")
end

-- Adds a price, as a ratio to normal, to an item's slots text. Returns the new text.
function Timing.Record(text, slot, ratio)
	if not ratio or ratio <= 0 then return text end
	local slots = Timing.Decode(text)
	slots[slot] = Timing.Add(slots[slot] or Timing.New(), math.log(ratio))
	return Timing.Encode(slots)
end

---------------------------------------------------------------------------
-- Weekdays, from daily history
---------------------------------------------------------------------------

local function median(values)
	table.sort(values)
	local mid = (#values + 1) / 2
	return (values[math.floor(mid)] + values[math.ceil(mid)]) / 2
end

-- Weekday statistics ([0..6] = { n, mean, m2 } of log ratios) from an item's
-- daily history ({ { day, low }, ... }): each day's low against the median of
-- the days around it. `weekdayOf(day)` gives 0 (Sunday) to 6; `skip(day)`
-- leaves out days (around patches). Also returns how many days were used.
function Timing.Weekdays(days, weekdayOf, skip)
	local byDay = {}
	for _, d in ipairs(days) do byDay[d.day] = d.low end
	local stats, used = {}, 0
	for _, d in ipairs(days) do
		if not (skip and skip(d.day)) then
			local around = {}
			for other = d.day - Timing.WINDOW, d.day + Timing.WINDOW do
				if other ~= d.day and byDay[other] and not (skip and skip(other)) then
					around[#around + 1] = byDay[other]
				end
			end
			if #around >= Timing.WINDOW then
				local weekday = weekdayOf(d.day)
				stats[weekday] = Timing.Add(stats[weekday] or Timing.New(), math.log(d.low / median(around)))
				used = used + 1
			end
		end
	end
	return stats, used
end

---------------------------------------------------------------------------
-- Expectation and verdict
---------------------------------------------------------------------------

-- What a slot usually brings (log ratio to normal), from the most specific
-- real pattern: the item's slot, its group's slot, the item's weekday, its
-- group's weekday. `p` = { slots, groupSlots, weekdays, groupWeekdays }.
-- Also says whether that came from a time of day ("slot") or only a day
-- ("weekday"). Nil when nothing's known.
function Timing.Expected(p, slot)
	local weekday = math.floor(slot / Timing.BLOCKS)
	local v = Timing.Significant(p.slots and p.slots[slot])
		or Timing.Significant(p.groupSlots and p.groupSlots[slot])
	if v then return v, "slot" end
	v = Timing.Significant(p.weekdays and p.weekdays[weekday])
		or Timing.Significant(p.groupWeekdays and p.groupWeekdays[weekday])
	if v then return v, "weekday" end
	return nil
end

-- The slot that usually brings the most, how much (log ratio), and whether
-- that's known down to the time of day; nil when no slot has a real pattern.
function Timing.Best(p)
	local best, value, level
	for slot = 0, Timing.SLOTS - 1 do
		local v, l = Timing.Expected(p, slot)
		if v and (not value or v > value) then best, value, level = slot, v, l end
	end
	return best, value, level
end

-- When, in words: "Wed evening", or just "Wed" when only the day is known.
function Timing.WhenText(slot, level)
	if level == "weekday" then return Timing.DAY_NAMES[math.floor(slot / Timing.BLOCKS)] end
	return Timing.SlotText(slot)
end

local function percent(logRatio)
	return math.floor((math.exp(math.abs(logRatio)) - 1) * 100 + 0.5)
end

-- The verdict on selling now: { kind = "good" | "wait" | "poor" | "average",
-- text }. `ratio` is the price now against normal; `slot` is now.
function Timing.Verdict(p, ratio, slot)
	local now = math.log(ratio)
	if now >= Timing.GOOD then
		return { kind = "good", text = string.format("good time, +%d%% vs usual", percent(now)) }
	end
	local best, value, level = Timing.Best(p)
	local sameTime = best == slot
		or (level == "weekday" and math.floor(best / Timing.BLOCKS) == math.floor(slot / Timing.BLOCKS))
	if best and not sameTime and value - now >= Timing.GOOD then
		return { kind = "wait", text = string.format("wait, usually +%d%% on %s", percent(value - now),
			Timing.WhenText(best, level)) }
	end
	if now <= -Timing.GOOD then
		return { kind = "poor", text = string.format("poor time, -%d%% vs usual", percent(now)) }
	end
	return { kind = "average", text = "average time" }
end
