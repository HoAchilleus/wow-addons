-- Adds Profiteer's advice to item tooltips: the best thing to do with the
-- item, and what one brings on the AH, at a vendor, or crafted.
--
--   Profiteer: Craft Arcanite Bar          22g
--     AH, after cut                         10g
--     Vendor                                 1s
--
-- /pf tooltip turns it off and on.
local _, ns = ...
local Advice, Format, Recipes, Store, Events = ns.Advice, ns.Format, ns.Recipes, ns.Store, ns.Events

local Tooltip = {}
ns.Tooltip = Tooltip

local GOLD = { 1, 0.82, 0 }
local GREY = { 0.7, 0.7, 0.7 }
local WHITE = { 1, 1, 1 }
local GREEN = { 0.2, 0.87, 0.2 }

local function describe(option)
	if option.how == "auction" then return "AH, after cut" end
	if option.how == "vendor" then return "Vendor" end
	local item = Recipes.Item(option.recipe.item)
	return "Craft " .. (item and item.name or "it")
end

-- The line for a recipe worth learning: what it would get from the item,
-- what learning it costs, and the profit per craft.
local function learnLines(learn)
	local item = Recipes.Item(learn.recipe.item)
	local name = item and item.name or "it"
	local cost = learn.cost and Format.Money(learn.cost) or "price not seen"
	local lines = {
		{ "  Learn " .. name, Format.Money(learn.value), GOLD, GOLD },
		{ "    recipe " .. cost .. (learn.profit and ", " .. Format.Money(learn.profit) .. " profit a craft" or ""),
			"", GREY, GREY },
	}
	return lines
end

-- The lines to add for an item: { left, right, leftColor, rightColor }, or
-- nothing when there's no price at all.
function Tooltip.Lines(item)
	local options = Advice.For(item)
	local lines = {}
	if options.best then
		lines[1] = { "Profiteer: " .. describe(options.best), Format.Money(options.best.value), GOLD, GREEN }
		for i = 2, #options do
			lines[#lines + 1] = { "  " .. describe(options[i]), Format.Money(options[i].value), GREY, WHITE }
		end
	end
	if options.learn then
		if not options.best then lines[1] = { "Profiteer", "", GOLD, GOLD } end
		for _, line in ipairs(learnLines(options.learn)) do lines[#lines + 1] = line end
	end
	return lines
end

local function add(tooltip, item)
	if not (item and Store.DB() and Store.Setting("tooltip")) then return end
	if issecretvalue and issecretvalue(item) then return end
	for _, line in ipairs(Tooltip.Lines(item)) do
		local l, r = line[3], line[4]
		tooltip:AddDoubleLine(Format.Coins(line[1]), Format.Coins(line[2]), l[1], l[2], l[3], r[1], r[2], r[3])
	end
end

local function itemFromLink(link)
	return link and tonumber(link:match("item:(%d+)"))
end

-- Only the main tooltips: not the comparison ones beside them.
local function wanted(tooltip)
	return tooltip == GameTooltip or tooltip == ItemRefTooltip
end

function Tooltip.Init()
	if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			if wanted(tooltip) then add(tooltip, data and data.id) end
		end)
	elseif GameTooltip and GameTooltip.HookScript then
		GameTooltip:HookScript("OnTooltipSetItem", function(tooltip)
			add(tooltip, itemFromLink(select(2, tooltip:GetItem())))
		end)
	end
end

-- /pf tooltip
function Tooltip.Toggle()
	local settings = Store.DB().settings
	settings.tooltip = not settings.tooltip
	return settings.tooltip
end

Events.OnLoad(Tooltip.Init)
