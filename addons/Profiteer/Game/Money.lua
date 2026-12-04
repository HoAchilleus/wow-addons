-- Where your gold comes from and goes: every change in a character's gold,
-- put down to a source (quests, looted coin, AH sales and deposits, vendors,
-- repairs, flights, training, mail, trades...).
--
-- The game doesn't say why gold changed, so each change is put down to the
-- best evidence around it, waiting a moment for evidence that comes late:
--   1. a trade the ledger just recorded for exactly that amount
--   2. a quest just handed in, or coin just looted
--   3. the window open at the time: merchant, AH, mailbox, flight master,
--      trade, trainer, loot
--   4. otherwise "other"
--
-- ProfiteerDB.money = { [day] = { [source] = { gained, spent } } }
local _, ns = ...
local Store, Events = ns.Store, ns.Events

local Money = {}
ns.Money = Money

Money.SETTLE = 0.5    -- seconds to wait for late evidence
Money.WINDOW = 3      -- seconds evidence counts for, either side of a change

-- Sources, in the order summaries list them.
Money.SOURCES = {
	{ key = "ah_sale", text = "AH sales" },
	{ key = "vendor_sale", text = "Vendor sales" },
	{ key = "quest", text = "Quests" },
	{ key = "loot", text = "Looted gold" },
	{ key = "mail", text = "Mail" },
	{ key = "trade", text = "Player trades" },
	{ key = "ah_purchase", text = "AH purchases" },
	{ key = "ah_deposit", text = "AH deposits" },
	{ key = "vendor_purchase", text = "Vendor purchases" },
	{ key = "repair", text = "Repairs" },
	{ key = "travel", text = "Flights" },
	{ key = "training", text = "Training" },
	{ key = "other", text = "Other" },
}
-- Gold moved between your own characters, by mail: left out, as your gold
-- hasn't changed.
Money.ALTS = "alts"

local TEXT = {}
for _, source in ipairs(Money.SOURCES) do TEXT[source.key] = source.text end
function Money.SourceText(key) return TEXT[key] or key end

-- Windows open now (merchant, auction, mail, taxi, trade, trainer, loot,
-- quest), and recent evidence: { t, source, amount (signed, or nil) }.
local open, evidence = {}, {}
Money._open, Money._evidence = open, evidence

local function now() return GetTime() end

function Money.Evidence(source, amount)
	evidence[#evidence + 1] = { t = now(), source = source, amount = amount }
end

-- What a change of `delta` at time `t`, with `windows` open then, was.
function Money.Classify(delta, t, windows)
	-- Forget old evidence.
	for i = #evidence, 1, -1 do
		if now() - evidence[i].t > Money.WINDOW * 2 then table.remove(evidence, i) end
	end
	local function near(e) return math.abs(e.t - t) <= Money.WINDOW end
	-- 1. A recorded trade of this amount (used up, so it counts once). Vendor
	-- prices are worked out per item, so allow a copper or so of rounding.
	local slack = math.max(1, math.abs(delta) * 0.01)
	for i, e in ipairs(evidence) do
		if near(e) and e.amount and (e.amount > 0) == (delta > 0) and math.abs(e.amount - delta) <= slack then
			table.remove(evidence, i)
			return e.source
		end
	end
	-- 2. A quest handed in or coin looted, for gold coming in.
	if delta > 0 then
		for _, e in ipairs(evidence) do
			if near(e) and e.amount == nil and (e.source == "quest" or e.source == "loot") then return e.source end
		end
	end
	-- 3. The window open at the time.
	local gained = delta > 0
	if windows.trade then return "trade" end
	if windows.merchant then
		-- Purchases and sales come as recorded trades above; gold going out
		-- at a merchant otherwise is a repair.
		return gained and "vendor_sale" or "repair"
	end
	if windows.auction then
		if gained then return "other" end
		for _, e in ipairs(evidence) do
			if near(e) and e.source == "ah_deposit" then return "ah_deposit" end
		end
		return "ah_purchase"
	end
	-- Gold sent or received by mail (and postage), other than between your
	-- own characters.
	if windows.mail then return "mail" end
	if windows.taxi and not gained then return "travel" end
	if windows.trainer and not gained then return "training" end
	if windows.loot and gained then return "loot" end
	if windows.quest then return "quest" end
	-- Gold a quest took as it was handed in.
	for _, e in ipairs(evidence) do
		if near(e) and e.source == "quest" then return "quest" end
	end
	return "other"
end

-- Adds a change to the day's totals.
function Money.Add(day, source, delta)
	ProfiteerDB.money = ProfiteerDB.money or {}
	local days = ProfiteerDB.money
	days[day] = days[day] or {}
	local totals = days[day][source] or { 0, 0 }
	if delta > 0 then totals[1] = totals[1] + delta else totals[2] = totals[2] - delta end
	days[day][source] = totals
end

-- Totals per source since a day: { [source] = { gained, spent } }, plus
-- gained and spent overall.
function Money.Totals(sinceDay)
	local out, gained, spent = {}, 0, 0
	for day, sources in pairs(ProfiteerDB.money or {}) do
		if day >= sinceDay then
			for source, totals in pairs(sources) do
				local sum = out[source] or { 0, 0 }
				sum[1], sum[2] = sum[1] + totals[1], sum[2] + totals[2]
				out[source] = sum
				gained, spent = gained + totals[1], spent + totals[2]
			end
		end
	end
	return out, gained, spent
end

-- What running costs are: gold spent on the way to a profit. Trades with
-- players count net, the others what you spent.
Money.COSTS = { "trade", "travel", "repair", "training", "quest", "ah_deposit", "consumables" }
TEXT.consumables = "Consumables used"

-- Running costs: { [day] = { [source] = copper } }. Deposits count less those
-- returned as auctions sold, from the day both started being recorded.
-- Consumables used count at what they cost you.
function Money.CostsByDay()
	local byDay = {}
	local function add(day, source, copper)
		if copper == 0 then return end
		byDay[day] = byDay[day] or {}
		byDay[day][source] = (byDay[day][source] or 0) + copper
	end
	local depositsFrom = ProfiteerDB.depositsFrom or math.huge
	for day, sources in pairs(ProfiteerDB.money or {}) do
		for _, source in ipairs(Money.COSTS) do
			local totals = sources[source]
			if totals and (source ~= "ah_deposit" or day >= depositsFrom) then
				add(day, source, totals[2] - (source == "trade" and totals[1] or 0))
			end
		end
	end
	for _, e in ipairs(ns.Ledger.DB().events) do
		if e.deposit then
			local day = Store.DayOf(e.t)
			if day >= depositsFrom then add(day, "ah_deposit", -e.deposit) end
		end
		if e.kind == "use" then add(Store.DayOf(e.t), "consumables", e.cash or 0) end
	end
	return byDay
end

---------------------------------------------------------------------------
-- From the game
---------------------------------------------------------------------------

local last   -- this character's gold, as last seen

local function onMoney()
	if not GetMoney then return end
	local money = GetMoney()
	if not last then
		last = money
		return
	end
	local delta = money - last
	last = money
	if delta == 0 then return end
	local t, day, windows = now(), Store.Today(), {}
	for name, isOpen in pairs(open) do windows[name] = isOpen end
	C_Timer.After(Money.SETTLE, function()
		local source = Money.Classify(delta, t, windows)
		if source ~= Money.ALTS then Money.Add(day, source, delta) end
		Events.Fire(Events.MONEY_UPDATED, source, delta)
	end)
end

-- Windows, opened and closed.
local WINDOWS = {
	merchant = { "MERCHANT_SHOW", "MERCHANT_CLOSED" },
	auction = { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" },
	mail = { "MAIL_SHOW", "MAIL_CLOSED" },
	taxi = { "TAXIMAP_OPENED", "TAXIMAP_CLOSED" },
	trade = { "TRADE_SHOW", "TRADE_CLOSED" },
	trainer = { "TRAINER_SHOW", "TRAINER_CLOSED" },
	loot = { "LOOT_OPENED", "LOOT_CLOSED" },
	quest = { "QUEST_COMPLETE", "QUEST_FINISHED" },
}
for name, pair in pairs(WINDOWS) do
	Events.On(pair[1], function() open[name] = true end)
	Events.On(pair[2], function()
		-- Gold from the last moment in the window arrives just after it closes.
		C_Timer.After(Money.SETTLE * 2, function() open[name] = nil end)
	end)
end

-- Evidence: trades the ledger records as gold changes hands (not AH
-- purchases, whose gold left when you bought, before the mail came).
local LEDGER_SOURCES = { sell_ah = "ah_sale", sell_vendor = "vendor_sale", buy_vendor = "vendor_purchase",
	learn = "training", trade = "trade" }
Events.On(Events.LEDGER_UPDATED, function(event)
	local source = LEDGER_SOURCES[event.kind]
	local amount = event.money + (event.deposit or 0)   -- an AH sale's mail returns its deposit too
	if source and amount ~= 0 then Money.Evidence(source, amount) end
end)
Events.On("QUEST_TURNED_IN", function() Money.Evidence("quest") end)
Events.On("CHAT_MSG_MONEY", function() Money.Evidence("loot") end)

-- Posting an auction takes a deposit.
function Money.Init()
	-- From tomorrow: some of today's deposits may already have been returned.
	ProfiteerDB.depositsFrom = ProfiteerDB.depositsFrom or Store.Today() + 1
	if C_AuctionHouse then
		for _, name in ipairs({ "PostItem", "PostCommodity" }) do
			if type(C_AuctionHouse[name]) == "function" then
				hooksecurefunc(C_AuctionHouse, name, function() Money.Evidence("ah_deposit") end)
			end
		end
	end
end

Events.OnLoad(Money.Init)
Events.On("PLAYER_LOGIN", function() last = GetMoney and GetMoney() end)
Events.On("PLAYER_MONEY", onMoney)
