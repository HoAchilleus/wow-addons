-- What the browser's Flips tab shows: the deals, filtered and ready to sort,
-- and the details of a picked one. No frames here.
local _, ns = ...
local Flipping, Flips, Format, Sheet, History, Store =
	ns.Flipping, ns.Flips, ns.Format, ns.Sheet, ns.History, ns.Store

local FlipList = {}
ns.FlipList = FlipList

FlipList.MIN_PROFITS = {
	{ key = "any", text = "Any profit", copper = 0 },
	{ key = "1g", text = "1g+ profit", copper = 10000 },
	{ key = "5g", text = "5g+ profit", copper = 50000 },
	{ key = "20g", text = "20g+ profit", copper = 200000 },
}

FlipList.BUDGETS = {
	{ key = "any", text = "Any price" },
	{ key = "10g", text = "Up to 10g", copper = 100000 },
	{ key = "50g", text = "Up to 50g", copper = 500000 },
	{ key = "100g", text = "Up to 100g", copper = 1000000 },
	{ key = "500g", text = "Up to 500g", copper = 5000000 },
}

local function copperOf(list, key)
	for _, entry in ipairs(list) do
		if entry.key == key then return entry.copper end
	end
	return nil
end

-- The deals passing the filters: opts.minProfit, opts.budget (keys above)
-- and opts.search. Nil while the deals are still being worked out.
function FlipList.Rows(opts)
	local deals = Flipping.Deals()
	if not deals then return nil end
	local minProfit = copperOf(FlipList.MIN_PROFITS, opts.minProfit) or 0
	local budget = copperOf(FlipList.BUDGETS, opts.budget)
	local search = opts.search and opts.search ~= "" and opts.search:lower() or nil
	local rows = {}
	for _, deal in ipairs(deals) do
		if deal.profit >= minProfit and (not budget or deal.price <= budget)
			and (not search or deal.name:lower():find(search, 1, true)) then
			rows[#rows + 1] = deal
		end
	end
	return rows
end

-- The details of a deal, as a Sheet.
function FlipList.Details(deal)
	local sheet = Sheet.New(deal.name, deal.quality)
	sheet:Subtitle(deal.sellTo == "vendor" and "Vendor flip: buy on the AH, sell to a vendor"
		or "Buy now, sell at its normal price")
	sheet:Header("Deal")
	sheet:Row("Profit", Format.Money(deal.profit), { tone = "good", big = true,
		note = Format.Percent(deal.roi) .. " return" })
	sheet:Row("Buy at", Format.Money(deal.price), { note = deal.discount and string.format("%d%% under normal",
		math.floor(deal.discount * 100 + 0.5)) or nil, noteTone = "good" })
	sheet:Row("Buy up to", Format.Money(deal.buyUpTo), { note = deal.sellTo == "vendor" and "still a profit"
		or string.format("%d%% return", Flips.MIN_RETURN * 100) })
	sheet:Row("Sell for", Format.Money(deal.sellFor), { note = deal.sellTo == "vendor" and "to a vendor"
		or "each, at normal, after the cut" })

	if deal.normal then
		sheet:Header("Market")
		sheet:Row("Normal price", Format.Money(deal.normal), { note = "7-day median" })
		sheet:Row("Listed", deal.days .. "/" .. Flips.SPAN .. " days", { note = deal.available
			and string.format("~%d up", math.floor(deal.available + 0.5)) or nil })
		sheet:Row("Confidence", deal.confidence, { tone = deal.confidence == "high" and "good" or "gold",
			note = deal.confidence == "high" and "listed nearly every day, plenty up" or "listed most days" })
		local latest = History.Get(Store.History(), deal.item)
		local last = latest[#latest]
		if last and last.day < Store.Today() then
			sheet:Row("Yesterday's low", Format.Money(last.low))
		end
	end

	sheet:Header("Selling")
	sheet:Row("Where and when", deal.when)
	local sold, profit = Flipping.YourFlips(deal.item)
	if sold > 0 then
		sheet:Row("Your flips", sold .. " sold", { note = Format.Money(profit) .. " profit",
			noteTone = Sheet.Tone(profit) })
	end
	sheet:Note("Only the cheapest listing is known: check how many are at this price.", "muted")
	if deal.sellTo == "auction" then sheet:Note("Doesn't count the AH deposit, lost if it doesn't sell.", "muted") end
	return sheet
end
