-- What the browser's Graph tab plots: a value per day for one series, over a
-- period, and a summary of it. No frames here.
local _, ns = ...
local Ledger, Money, Store, Format, Sheet = ns.Ledger, ns.Money, ns.Store, ns.Format, ns.Sheet

local Graph = {}
ns.Graph = Graph

Graph.SERIES = {
	{ key = "profit", text = "Profit per day" },
	{ key = "running", text = "Profit, running total" },
	{ key = "gold", text = "Gold in and out per day" },
	{ key = "balance", text = "Gold on characters" },
	{ key = "net", text = "Profit after costs" },
}

Graph.PERIODS = {
	{ key = "7", text = "Last 7 days" },
	{ key = "30", text = "Last 30 days" },
	{ key = "90", text = "Last 90 days" },
	{ key = "all", text = "All time" },
}

local function textOf(list, key)
	for _, entry in ipairs(list) do
		if entry.key == key then return entry.text end
	end
	return key
end

-- Cash profit from sales, by day: { [day] = copper }.
local function profitByDay()
	local byDay = {}
	for _, e in ipairs(Ledger.DB().events) do
		local cashProfit = Ledger.Profit(e)
		if cashProfit then
			local day = Store.DayOf(e.t)
			byDay[day] = (byDay[day] or 0) + cashProfit
		end
	end
	return byDay
end

-- Net gold from every source, by day.
local function goldByDay()
	local byDay = {}
	for day, sources in pairs(ProfiteerDB.money or {}) do
		local net = 0
		for _, totals in pairs(sources) do net = net + totals[1] - totals[2] end
		byDay[day] = net
	end
	return byDay
end

-- Cash profit from sales less running costs, by day.
local function netByDay()
	local byDay = profitByDay()
	for day, costs in pairs(Money.CostsByDay()) do
		for _, copper in pairs(costs) do byDay[day] = (byDay[day] or 0) - copper end
	end
	return byDay
end

local function firstDay(byDay)
	local first
	for day in pairs(byDay) do
		if not first or day < first then first = day end
	end
	return first
end

-- The series for a period: { key, text, days = { day, ... }, values = { copper, ... },
-- kind = "change" (a day's gain or loss) or "level" (an amount held) }.
-- Days run without gaps from the period's start to today.
function Graph.Series(key, period)
	local today = Store.Today()
	local byDay, kind
	if key == "gold" then
		byDay, kind = goldByDay(), "change"
	elseif key == "net" then
		byDay, kind = netByDay(), "change"
	elseif key == "balance" then
		byDay, kind = ProfiteerDB.gold or {}, "level"
	else
		byDay, kind = profitByDay(), "change"
	end
	local first
	if period == "all" then
		first = math.min(firstDay(byDay) or today, today)
	else
		first = today - (tonumber(period) or 30) + 1
	end

	local series = { key = key, text = textOf(Graph.SERIES, key), kind = kind, days = {}, values = {} }
	-- A running total starts from everything before the period; a balance
	-- carries the last one known into days without one.
	local carried = 0
	if key == "running" or key == "balance" then
		local lastDay
		for day, value in pairs(byDay) do
			if day < first then
				if key == "running" then
					carried = carried + value
				elseif not lastDay or day > lastDay then
					carried, lastDay = value, day
				end
			end
		end
		if key == "running" then series.kind = "level" end
	end
	for day = first, today do
		local value = byDay[day]
		if key == "running" then
			carried = carried + (value or 0)
			value = carried
		elseif key == "balance" then
			carried = value or carried
			value = carried
		end
		series.days[#series.days + 1] = day
		series.values[#series.values + 1] = value or 0
	end
	return series
end

-- A date for a day: "30 Nov".
function Graph.DayText(day)
	return date("%d %b", Store.DayStart(day) + 43200)
end

-- What the profit after costs is made of, over the series' days.
local function addCosts(sheet, series)
	local first, last, profit, sums = series.days[1], series.days[#series.days], 0, {}
	for day, copper in pairs(profitByDay()) do
		if day >= first and day <= last then profit = profit + copper end
	end
	for day, costs in pairs(Money.CostsByDay()) do
		if day >= first and day <= last then
			for source, copper in pairs(costs) do sums[source] = (sums[source] or 0) + copper end
		end
	end
	sheet:Header("Made up of")
	sheet:Row("Sales profit", Format.Money(profit), { tone = Sheet.Tone(profit) })
	for _, source in ipairs(Money.COSTS) do
		local cost = sums[source]
		if cost and cost ~= 0 then
			sheet:Row(Money.SourceText(source), Format.Money(-cost), { tone = Sheet.Tone(-cost) })
		end
	end
end

-- The details panel: the series over the period, summed up.
function Graph.Summary(series, period)
	local sheet = Sheet.New(series.text)
	sheet:Subtitle(textOf(Graph.PERIODS, period))
	local n = #series.values
	local values = series.values
	if series.kind == "level" then
		local now, start = values[n], values[1]
		sheet:Header("Now")
		sheet:Row(series.key == "running" and "Total" or "Gold", Format.Money(now), { tone = "gold", big = true })
		sheet:Row("Change", Format.Money(now - start), { tone = Sheet.Tone(now - start),
			note = "since " .. Graph.DayText(series.days[1]) })
	else
		local total, best, worst = 0, 1, 1
		for i, v in ipairs(values) do
			total = total + v
			if v > values[best] then best = i end
			if v < values[worst] then worst = i end
		end
		sheet:Header("Over the period")
		sheet:Row("Total", Format.Money(total), { tone = Sheet.Tone(total), big = true })
		sheet:Row("Average", Format.Money(math.floor(total / n + 0.5)), { note = "a day" })
		sheet:Header("Days")
		sheet:Row("Best", Format.Money(values[best]), { tone = Sheet.Tone(values[best]),
			note = Graph.DayText(series.days[best]) })
		sheet:Row("Worst", Format.Money(values[worst]), { tone = Sheet.Tone(values[worst]),
			note = Graph.DayText(series.days[worst]) })
	end
	if series.key == "net" then addCosts(sheet, series) end
	if series.key == "profit" or series.key == "running" then
		sheet:Note("Cash profit from sales (farmed mats free).", "muted")
		sheet:Note("For all your gold (quests, repairs...), pick Gold in and out.", "muted")
	elseif series.key == "gold" then
		sheet:Note("Every gold change: trades, quests, loot, repairs...", "muted")
	end
	return sheet
end
