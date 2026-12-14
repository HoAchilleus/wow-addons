-- The profit browser's table columns for each view, and how each cell reads.
local _, ns = ...
local Format, RecipeList = ns.Format, ns.RecipeList

local Columns = {}
ns.Columns = Columns

local function column(key, title, width, justify, indent)
	return { key = key, title = title, width = width, justify = justify or "RIGHT", indent = indent }
end

-- Per view: the Crafts and Cooldowns tabs, and the Ledger tab's three views.
-- On Cooldowns, the profession (they're all alchemy and Mooncloth) gives way
-- to which cooldown a recipe shares, and "Listed" to the cooldown.
Columns.VIEWS = {
	crafts = {
		column("name", "Item", 190, "LEFT"), column("profession", "Profession", 85, "LEFT"),
		column("profit", "Profit", 78), column("margin", "Margin", 52), column("cost", "Cost", 72),
		column("learn", "Recipe", 72), column("station", "Station", 90, "LEFT", 8), column("days", "Listed", 62),
	},
	cooldowns = {
		column("name", "Item", 190, "LEFT"), column("shared", "Shared with", 85, "LEFT"),
		column("profit", "Profit", 78), column("margin", "Margin", 52), column("cost", "Cost", 72),
		column("learn", "Recipe", 72), column("station", "Station", 90, "LEFT", 8), column("cooldown", "Cooldown", 62),
	},
	events = {
		column("t", "When", 88, "LEFT"), column("what", "What", 100, "LEFT"), column("name", "Item", 170, "LEFT"),
		column("n", "Qty", 35), column("money", "Gold", 78), column("cashProfit", "Cash profit", 80),
		column("craftProfit", "Craft profit", 80), column("who", "Who", 70, "LEFT", 8),
	},
	items = {
		column("name", "Item", 170, "LEFT"), column("sold", "Sold", 40), column("revenue", "Revenue", 78),
		column("cashProfit", "Cash profit", 80), column("craftProfit", "Craft profit", 80),
		column("bought", "Bought", 48), column("spent", "Spent", 78), column("farmed", "Farmed", 50),
		column("crafted", "Crafted", 50),
	},
	recipes = {
		column("name", "Recipe", 160, "LEFT"), column("profession", "Profession", 80, "LEFT"),
		column("learn", "Learned for", 70), column("crafts", "Crafts", 45), column("sold", "Sold", 40),
		column("revenue", "Revenue", 75), column("cashProfit", "Cash profit", 75),
		column("craftProfit", "Craft profit", 75), column("net", "Net", 75),
	},
	sessions = {
		column("t", "When", 88, "LEFT"), column("what", "What", 75, "LEFT"), column("name", "Where", 175, "LEFT"),
		column("duration", "Time", 60), column("net", "Net", 95, nil, 12), column("perHour", "Per hour", 100, nil, 16),
		column("who", "Who", 70, "LEFT", 12),
	},
	activities = {
		column("name", "Where", 190, "LEFT"), column("what", "What", 80, "LEFT"), column("runs", "Runs", 45),
		column("duration", "Avg time", 70), column("net", "Avg net", 95, nil, 12),
		column("perHour", "Per hour", 100, nil, 16), column("total", "Total", 100, nil, 16),
	},
	hours = {
		column("name", "Hour", 70, "LEFT"), column("sales", "Sales", 60), column("sold", "Items", 60),
		column("revenue", "Revenue", 100), column("share", "Share", 70),
	},
	gold = {
		column("name", "Source", 200, "LEFT"), column("gained", "Gained", 100), column("spent", "Spent", 100),
		column("net", "Net", 100),
	},
	flips = {
		column("name", "Item", 180, "LEFT"), column("price", "Buy at", 72), column("normal", "Normal", 72),
		column("profit", "Profit", 72), column("roi", "Return", 52), column("days", "Listed", 50),
		column("when", "Sell", 130, "LEFT", 8), column("confidence", "Confidence", 70, "LEFT"),
	},
}

-- The most columns any view has.
Columns.MAX = 0
for _, cols in pairs(Columns.VIEWS) do Columns.MAX = math.max(Columns.MAX, #cols) end

-- What each view sorts by at first.
Columns.DEFAULT_SORT = { crafts = "profit", cooldowns = "profit", events = "t", items = "cashProfit",
	recipes = "cashProfit", gold = "net", hours = "name", flips = "profit",
	sessions = "t", activities = "perHour" }

-- Columns of text, which sort A to Z first; numbers sort biggest first.
Columns.TEXT = { name = true, profession = true, shared = true, station = true, what = true, who = true,
	when = true, confidence = true }

function Columns.Has(view, key)
	for _, col in ipairs(Columns.VIEWS[view]) do
		if col.key == key then return true end
	end
	return false
end

local function grey(text) return Format.Tone("muted", text) end

local function money(copper, signed)
	if copper == nil then return grey("-") end
	local text = Format.Money(copper)
	if not signed then return text end
	return Format.Tone(copper > 0 and "good" or copper < 0 and "bad" or nil, text)
end

local function count(n)
	return n > 0 and tostring(n) or grey("-")
end

local CELLS = {
	name = function(row) return Format.Color(Format.QUALITY_COLORS[row.quality] or "ffffff", row.name) end,
	profession = function(row) return row.profession end,
	profit = function(row) return money(row.profit, true) end,
	margin = function(row) return row.margin and Format.Percent(row.margin) or grey("-") end,
	cost = function(row) return money(row.cost) end,
	learn = function(row) return row.known and grey("known") or money(row.learn) end,
	days = function(row) return row.days > 0 and (row.days .. "/" .. RecipeList.SALES_SPAN) or grey("-") end,
	cooldown = function(row) return row.cooldown and Format.Duration(row.cooldown) or grey("-") end,
	shared = function(row) return row.shared and Format.Tone("gold", row.shared) or grey("-") end,
	station = function(row) return row.station or grey("-") end,
	-- Ledger
	t = function(row) return date("%d %b %H:%M", row.t) end,
	what = function(row) return row.what end,
	who = function(row) return row.who end,
	n = function(row) return count(row.n) end,
	money = function(row) return money(row.money, true) end,
	cashProfit = function(row) return money(row.cashProfit, true) end,
	craftProfit = function(row) return money(row.craftProfit, true) end,
	net = function(row) return money(row.net, true) end,
	revenue = function(row) return row.revenue > 0 and money(row.revenue) or grey("-") end,
	spent = function(row) return row.spent > 0 and money(row.spent) or grey("-") end,
	gained = function(row) return row.gained > 0 and money(row.gained) or grey("-") end,
	-- Runs and sessions
	duration = function(row) return row.duration > 0 and Format.Duration(row.duration) or grey("-") end,
	perHour = function(row) return money(row.perHour, true) end,
	total = function(row) return money(row.total, true) end,
	runs = function(row) return count(row.runs) end,
	-- Sales by hour
	sales = function(row) return count(row.sales) end,
	share = function(row) return row.share > 0 and Format.Percent(row.share) or grey("-") end,
	-- Flips
	price = function(row) return money(row.price) end,
	normal = function(row) return money(row.normal) end,
	roi = function(row) return Format.Tone("good", Format.Percent(row.roi)) end,
	when = function(row) return row.when end,
	confidence = function(row) return Format.Tone(row.confidence == "high" and "good" or "gold", row.confidence) end,
	sold = function(row) return count(row.sold) end,
	bought = function(row) return count(row.bought) end,
	farmed = function(row) return count(row.farmed) end,
	crafted = function(row) return count(row.crafted) end,
	crafts = function(row) return count(row.crafts) end,
}

-- The text of one cell.
function Columns.Cell(row, key)
	return CELLS[key](row)
end
