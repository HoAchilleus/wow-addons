-- A few words on what each figure in the window means, shown when you hover
-- over a column header or a label in the details panel. Keyed by the label
-- as shown, with a view's own meaning first where it differs.
local _, ns = ...

local Glossary = {}
ns.Glossary = Glossary

local ALL = {
	["Cash profit"] = "Sold for, minus the gold you actually paid. Farmed mats count as free.",
	["Craft profit"] = "Sold for, minus what the mats were worth when you got them (farmed at that day's AH price): "
		.. "what crafting made over selling the mats.",
	["Profit"] = "Sells for, after the AH cut, minus what it costs to make.",
	["Margin"] = "Profit as a share of the cost.",
	["Cost"] = "The reagents, each bought the cheapest way (AH, vendor or crafted).",
	["Recipe"] = "What learning it costs, or \"known\" if one of your characters knows it.",
	["Listed"] = "Days it was on the AH, of the last two weeks: how readily it sells.",
	["Station"] = "Where it has to be crafted.",
	["Shared with"] = "Recipes that share its cooldown.",
	["Cooldown"] = "How long until it can be crafted again.",
	["Gold"] = "Gold in (green) or out (red).",
	["Revenue"] = "Gold from sales, after the AH cut.",
	["Spent"] = "Gold paid.",
	["Gained"] = "Gold received.",
	["Farmed"] = "Looted or gathered, not bought.",
	["Learned for"] = "What learning it cost: gold paid, or for a drop its AH price then.",
	["Net"] = "Cash profit, minus what learning the recipe cost.",
}

local BY_VIEW = {
	gold = { ["Net"] = "Gained minus spent." },
	flips = {
		["Profit"] = "Selling at its normal price, after the AH cut, minus the price now.",
		["Buy at"] = "The cheapest listing now.",
		["Normal"] = "The median daily low over the last week.",
		["Return"] = "Profit as a share of the price.",
		["Listed"] = "Days it was on the AH, of the last two weeks.",
		["Sell"] = "Where to sell, and when it usually sells best.",
		["Confidence"] = "How reliably it's listed (not how often it sells): nearly every day with plenty up is high.",
	},
}

-- What a label means, or nil. `view` is the browser view it's in, if any.
function Glossary.Explain(label, view)
	local own = view and BY_VIEW[view]
	return own and own[label] or ALL[label]
end
