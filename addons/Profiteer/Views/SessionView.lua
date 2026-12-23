-- The Ledger tab's "Runs & sessions" and "By activity" views: what each
-- dungeon run, raid and stretch of questing or farming made, and per hour.
-- No frames here.
--
-- A session's net is its loot at what it sold for (after the AH cut), or until
-- it sells at what it was worth as it dropped (the AH price, or a vendor's for
-- what has none), plus gold looted and from quests,
-- less the consumables used (at what they'd have sold for), repairs, flights
-- and trades with players.
local _, ns = ...
local Ledger, Sessions, Format, Sheet = ns.Ledger, ns.Sessions, ns.Format, ns.Sheet

local SessionView = {}
ns.SessionView = SessionView

-- The gold a session counts, by source, in the order the details list them.
SessionView.MONEY = {
	{ key = "loot", text = "Looted gold" },
	{ key = "quest", text = "Quests" },
	{ key = "repair", text = "Repairs" },
	{ key = "travel", text = "Flights" },
	{ key = "trade", text = "Player trades" },
}

local MIN_TIME = 60     -- seconds: shorter sessions count as this long, per hour
local BEST_LOOT = 5     -- items listed in a session's details

local function money(copper) return Format.Money(math.floor((copper or 0) + 0.5)) end

local function shortName(characterKey)
	return characterKey and (characterKey:gsub("%-[^%-]*$", "")) or "?"
end

local function matches(name, search)
	return not search or search == "" or name:lower():find(search:lower(), 1, true) ~= nil
end

local function emptyLedger()
	return { worth = 0, items = 0, used = 0, usedCash = 0, sold = 0, soldN = 0, loot = {} }
end

-- Counts what sold of a session's loot at what it sold for, and the rest at
-- its average worth as it dropped.
local function settle(s)
	for _, loot in pairs(s.loot) do
		if loot.soldN > loot.n then
			loot.sold, loot.soldN = loot.sold * loot.n / loot.soldN, loot.n
		end
		loot.value = loot.sold + loot.dropped * (loot.n - loot.soldN) / loot.n
		s.worth, s.items = s.worth + loot.value, s.items + loot.n
		s.sold, s.soldN = s.sold + loot.sold, s.soldN + loot.soldN
	end
end

-- From the ledger, per session: { worth (of its loot: sold and not), items,
-- used, usedCash, sold, soldN,
-- loot = { [item] = { n, dropped (worth then), sold, soldN, value } } }.
local function fromLedger()
	local out = {}
	local function of(id)
		out[id] = out[id] or emptyLedger()
		return out[id]
	end
	local function lootOf(id, item)
		local all = of(id).loot
		all[item] = all[item] or { n = 0, dropped = 0, sold = 0, soldN = 0 }
		return all[item]
	end
	for _, e in ipairs(Ledger.DB().events) do
		if e.session and e.kind == "farm" then
			local loot = lootOf(e.session, e.item)
			loot.n, loot.dropped = loot.n + e.n, loot.dropped + (e.value or 0)
		elseif e.session and e.kind == "use" then
			local s = of(e.session)
			s.used, s.usedCash = s.used + (e.value or 0), s.usedCash + (e.cash or 0)
		end
		-- A sale of items that came from sessions: each one's share.
		if e.sessions and e.n > 0 then
			for id, n in pairs(e.sessions) do
				local loot = lootOf(id, e.item)
				loot.sold, loot.soldN = loot.sold + e.money * n / e.n, loot.soldN + n
			end
		end
	end
	for _, s in pairs(out) do settle(s) end
	return out
end

-- What a session made: { worth, items, gold, used, usedCash, sold, soldN,
-- loot, net, perHour }. `ledger` is its part of fromLedger().
function SessionView.Figures(s, ledger)
	ledger = ledger or fromLedger()[s.id] or emptyLedger()
	local gold = 0
	for _, source in ipairs(SessionView.MONEY) do gold = gold + ((s.money or {})[source.key] or 0) end
	local net = ledger.worth + gold - ledger.used
	return {
		worth = ledger.worth, items = ledger.items, gold = gold, used = ledger.used, usedCash = ledger.usedCash,
		sold = ledger.sold, soldN = ledger.soldN, loot = ledger.loot, net = net,
		perHour = net * 3600 / math.max(s.active, MIN_TIME),
	}
end

-- One row per session started in the period, newest first.
function SessionView.Rows(opts)
	local since = ns.LedgerView.Since(opts.period or "7")
	local ledger, rows = fromLedger(), {}
	for _, s in ipairs(Sessions.All()) do
		local figures = SessionView.Figures(s, ledger[s.id])
		local empty = figures.worth == 0 and figures.gold == 0 and figures.used == 0
		if s.start >= since and not empty and matches(s.place or "", opts.search) then
			rows[#rows + 1] = {
				session = s, figures = figures, t = s.start, what = Sessions.KindText(s), name = s.place or "?",
				quality = 1, duration = s.active, net = math.floor(figures.net + 0.5),
				perHour = math.floor(figures.perHour + 0.5), who = shortName(s.who),
			}
		end
	end
	return rows
end

-- What sessions are grouped by: each dungeon, raid and zone farmed on its own,
-- and questing as one.
local function activityOf(s)
	local kind = Sessions.Kind(s)
	if kind == "questing" then return kind, Sessions.KindText(s) end
	return kind .. ":" .. (s.place or "?"), s.place or "?"
end

-- One row per activity in the period: { activity, name, what, runs, duration
-- (average), net (average), total, perHour, rows }.
function SessionView.Activities(opts)
	local byKey, out = {}, {}
	for _, row in ipairs(SessionView.Rows({ period = opts.period })) do
		local key, name = activityOf(row.session)
		local a = byKey[key]
		if not a then
			a = { activity = key, name = name, quality = 1, what = row.what, runs = 0, time = 0, total = 0, rows = {} }
			byKey[key] = a
		end
		a.runs, a.time, a.total = a.runs + 1, a.time + row.duration, a.total + row.net
		a.rows[#a.rows + 1] = row
	end
	for _, a in pairs(byKey) do
		a.duration = math.floor(a.time / a.runs + 0.5)
		a.net = math.floor(a.total / a.runs + 0.5)
		a.perHour = math.floor(a.total * 3600 / math.max(a.time, MIN_TIME) + 0.5)
		if matches(a.name, opts.search) or matches(a.what, opts.search) then out[#out + 1] = a end
	end
	return out
end

local function tone(copper) return { tone = Sheet.Tone(copper) } end

-- The details panel for a picked session.
function SessionView.Details(row)
	local s, f = row.session, row.figures
	local sheet = Sheet.New(row.name)
	sheet:Subtitle(string.format("%s · %s · %s", row.what, date("%d %b %H:%M", s.start), row.who))
	sheet:Header("Gold")
	sheet:Row("Net", money(f.net), { tone = Sheet.Tone(f.net), big = true })
	sheet:Row("Per hour", money(f.perHour), tone(f.perHour))
	sheet:Row("Time", Format.Duration(s.active), { note = s.open and "still going" or nil })

	sheet:Header("Made up of")
	if f.soldN > 0 then sheet:Row("Loot sold", money(f.sold), { note = f.soldN .. " of " .. f.items }) end
	if f.soldN < f.items then
		sheet:Row("Loot not sold", money(f.worth - f.sold), { note = (f.items - f.soldN) .. " of " .. f.items })
	end
	for _, source in ipairs(SessionView.MONEY) do
		local copper = (s.money or {})[source.key]
		if copper and copper ~= 0 then sheet:Row(source.text, money(copper), tone(copper)) end
	end
	if f.used > 0 then
		sheet:Row("Consumables used", money(-f.used), { tone = "bad", note = "you paid " .. money(f.usedCash) })
	end

	if f.items > 0 then
		sheet:Header("Loot")
		local best = {}
		for item, loot in pairs(f.loot) do best[#best + 1] = { item = item, loot = loot } end
		table.sort(best, function(a, b) return a.loot.value > b.loot.value end)
		for i = 1, math.min(BEST_LOOT, #best) do
			local name = ns.LedgerView.ItemName(best[i].item)
			local loot = best[i].loot
			local sold = loot.soldN == loot.n and ", sold" or loot.soldN > 0 and (", " .. loot.soldN .. " sold") or ""
			sheet:Row(name, money(loot.value), { note = loot.n .. "x" .. sold })
		end
	end

	if Sessions.IsWorld(s) then
		if s.label then
			sheet:Note("Counted as " .. Sessions.KindText(s):lower() .. " by you.", "muted")
		elseif s.kind == "questing" then
			sheet:Note("Questing: quest progress in it" .. (s.quests > 0 and (", " .. s.quests .. " handed in.") or "."),
				"muted")
		else
			sheet:Note("Farming: no quest progress in it.", "muted")
		end
	end
	sheet:Note("Sold loot counts at what it sold for, the rest at its AH price as it dropped.", "muted")
	return sheet
end

-- The details panel for a picked activity.
function SessionView.ActivityDetails(row, opts)
	local sheet = Sheet.New(row.name)
	sheet:Subtitle(row.what .. " · " .. ns.LedgerView.PeriodText(opts and opts.period or "7"))
	sheet:Header("Gold")
	sheet:Row("Per hour", money(row.perHour), { tone = Sheet.Tone(row.perHour), big = true })
	sheet:Row("Average", money(row.net), { tone = Sheet.Tone(row.net), note = "a run" })
	sheet:Row("Total", money(row.total), tone(row.total))
	sheet:Header("Runs")
	sheet:Row("Runs", tostring(row.runs))
	sheet:Row("Average time", Format.Duration(row.duration))
	local best
	for _, r in ipairs(row.rows) do
		if not best or r.perHour > best.perHour then best = r end
	end
	if best and row.runs > 1 then
		sheet:Row("Best", money(best.perHour), { tone = Sheet.Tone(best.perHour),
			note = "an hour, " .. date("%d %b", best.t) })
	end
	return sheet
end
