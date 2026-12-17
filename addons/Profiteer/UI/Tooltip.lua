-- Adds Profiteer's advice to item tooltips: the best thing to do with the
-- item, and what one brings on the AH, at a vendor, or crafted.
--
--   [icon] CRAFT Arcanite Bar              22g
--     AH, after cut                         10g
--     Vendor                                 1s
--     Break even: AH is 8% above            20g   (items you crafted)
--     Sell Arcanite Bar: wait, usually +12% on Thu
--     Hold Shift for the stack of 20
--
-- A blank line sets it apart, and the headline has an icon and colour per
-- action, to read at a glance. The "Sell" line is about selling what the best option sells: the item on
-- the AH, or what the recommended craft makes (none when it's a vendor).
--
-- Holding Shift over a stack shows what the whole stack brings. The game's
-- own "Sell Price" line is left off, as the vendor price is here already.
-- /pf tooltip turns it all off and on.
local _, ns = ...
local Advice, Format, Recipes, Store, Events = ns.Advice, ns.Format, ns.Recipes, ns.Store, ns.Events

local Tooltip = {}
ns.Tooltip = Tooltip

local GOLD = { 1, 0.82, 0 }
local GREY = { 0.7, 0.7, 0.7 }
local WHITE = { 1, 1, 1 }
local GREEN = { 0.2, 0.87, 0.2 }
local RED = { 0.93, 0.27, 0.27 }
-- The sell-timing line's colour by verdict.
local TIMING_COLORS = { good = GREEN, wait = GOLD, poor = RED, average = GREY, learning = GREY }

local function enabled()
	return Store.DB() ~= nil and Store.Setting("tooltip")
end

-- A craft's edge over selling the item the best way (AH or vendor):
-- " (+2% vs AH)", or "" when there's no selling price to compare.
local function edge(craft, options)
	local sell
	for _, option in ipairs(options) do
		if option.how ~= "craft" and (not sell or option.value > sell.value) then sell = option end
	end
	if not sell or sell.value <= 0 then return "" end
	local pct = math.floor((craft.value / sell.value - 1) * 100 + 0.5)
	local text = string.format("%s%d%%", pct >= 0 and "+" or "", pct)
	return string.format(" (%s vs %s)", pct < 0 and Format.Tone("bad", text) or text,
		sell.how == "auction" and "AH" or "vendor")
end

local function describe(option, options)
	if option.how == "auction" then
		return "AH, after cut" .. (option.cheap and (" (under " .. Format.Money(Advice.MinAuction()) .. ")") or "")
	end
	if option.how == "vendor" then return "Vendor" end
	local item = Recipes.Item(option.recipe.item)
	return "Craft " .. (item and item.name or "it") .. edge(option, options)
end

-- The headline's icon and colour by action (a craft has its item's icon).
local ACTIONS = {
	auction = { label = "SELL ON AH", icon = "Interface\\Icons\\INV_Misc_Coin_02", color = { 1, 0.82, 0 } },
	vendor = { label = "VENDOR", icon = "Interface\\Icons\\INV_Misc_Bag_10", color = { 1, 1, 1 } },
	craft = { label = "CRAFT", icon = "Interface\\Icons\\Trade_Engineering", color = { 0.4, 0.8, 1 } },
}

-- The headline: what to do with the item, with its icon.
local function headline(best, options, count)
	local action = ACTIONS[best.how]
	local label, icon = action.label, action.icon
	if best.how == "craft" then
		local made = best.recipe.item
		local info = Recipes.Item(made)
		label = label .. " " .. (info and info.name or "it")
		icon = C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(made) or icon
	end
	if count > 1 then label = label .. " x" .. count end
	if best.how == "craft" then label = label .. edge(best, options) end
	return { "|T" .. icon .. ":18:18|t " .. label, Format.Money(best.value * count), action.color,
		best.value < 0 and RED or GREEN }
end

-- Money, in red when it's a loss.
local function signed(copper)
	local text = Format.Money(copper)
	return copper < 0 and Format.Tone("bad", text) or text
end

-- The colour of an option's figure: `color`, or red when it's a loss.
local function figureColor(value, color)
	return value < 0 and RED or color
end

-- The lines for a recipe worth learning: what it would get from the
-- item(s), what learning it costs, and the profit per craft.
local function learnLines(learn, times)
	local item = Recipes.Item(learn.recipe.item)
	local name = item and item.name or "it"
	local cost = learn.cost and Format.Money(learn.cost) or "price not seen"
	return {
		{ "  Learn " .. name, Format.Money(learn.value * times), GOLD, figureColor(learn.value, GOLD) },
		{ "    recipe " .. cost .. (learn.profit and ", " .. signed(learn.profit) .. " profit a craft" or ""),
			"", GREY, GREY },
	}
end

-- When to sell, for what the best option sells: the item itself on the AH,
-- or what the recommended craft makes. None for a vendor: it pays the same
-- whenever.
local function timingLine(best, item)
	if not best or best.how == "vendor" or best.sellTo == "vendor" then return nil end
	local sold, label = item, "  Sell: "
	if best.how == "craft" then
		sold = best.recipe.item
		local made = Recipes.Item(sold)
		label = "  Sell " .. (made and made.name or "it") .. ": "
	end
	local timing = ns.MarketTiming.Line(sold)
	if not timing then return nil end
	return { label .. timing.text, "", TIMING_COLORS[timing.kind] or GREY, GREY }
end

-- For an item you crafted: what to list it at to get back what its mats cost,
-- and how the AH price compares (red when selling now would lose gold).
local function breakEvenLine(item, times)
	local even = Advice.BreakEven(item)
	if not even then return nil end
	local label, color = "  Break even", GREY
	if even.est then label = label .. " (est.)" end
	if even.auction then
		local ratio = even.auction / even.price - 1
		if ratio < 0 then
			label, color = label .. string.format(": AH is %d%% below", math.ceil(-ratio * 100)), RED
		else
			label, color = label .. string.format(": AH is %d%% above", math.floor(ratio * 100)), GREEN
		end
	end
	return { label, Format.Money(even.price * times), color, WHITE }
end

-- The lines to add for `count` of an item (a stack; 1 if not), each
-- { left, right, leftColor, rightColor }; none when there's no price at all.
-- With `whole`, the figures are for the whole stack; with `bound`, the copy
-- shown is soulbound and can't go on the AH.
function Tooltip.Lines(item, count, whole, bound)
	count = count or 1
	local times = whole and count or 1
	local options = Advice.For(item, nil, bound)
	local lines = {}
	local title = (whole and count > 1) and ("Profiteer (x" .. count .. ")") or "Profiteer"
	if options.best then
		lines[1] = headline(options.best, options, times)
		for i = 2, #options do
			lines[#lines + 1] = { "  " .. describe(options[i], options), Format.Money(options[i].value * times),
				GREY, figureColor(options[i].value, WHITE) }
		end
	end
	if options.learn then
		if not options.best then lines[1] = { title, "", GOLD, GOLD } end
		for _, line in ipairs(learnLines(options.learn, times)) do lines[#lines + 1] = line end
	end
	local breakEven = breakEvenLine(item, times)
	if breakEven then
		if #lines == 0 then lines[1] = { title, "", GOLD, GOLD } end
		lines[#lines + 1] = breakEven
	end
	local timing = timingLine(options.best, item)
	if timing then lines[#lines + 1] = timing end
	if #lines > 0 and Store.IsKept(item) then
		lines[#lines + 1] = { "  Kept: no sell badge (Alt+right-click to undo)", "", GREY, GREY }
	end
	if #lines > 0 and count > 1 and not whole then
		lines[#lines + 1] = { "  Hold Shift for the stack of " .. count, "", GREY, GREY }
	end
	return lines
end

-- What's in the bag slot a tooltip is for, or nil when it isn't over one.
-- Reagents in the profession window are item buttons too, with no bag: the
-- game raises an error if asked about those.
local function bagSlotInfo(owner)
	if type(owner) ~= "table" or not (owner.GetBagID and owner.GetID) then return nil end
	if not (C_Container and C_Container.GetContainerItemInfo) then return nil end
	local bag, slot = owner:GetBagID(), owner:GetID()
	if type(bag) ~= "number" or type(slot) ~= "number" then return nil end
	local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
	return ok and info or nil
end

-- How many are in the stack the tooltip is for: the item button it's over
-- (a bag slot), or 1.
function Tooltip.StackCount(tooltip)
	local owner = tooltip.GetOwner and tooltip:GetOwner()
	if type(owner) ~= "table" then return 1 end
	if type(owner.count) == "number" and owner.count > 0 then return owner.count end
	local info = bagSlotInfo(owner)
	if info and info.stackCount and info.stackCount > 0 then return info.stackCount end
	return 1
end

-- Whether the copy a tooltip shows is soulbound (or account bound): its
-- bag slot says so, or the tooltip has the game's line for it. A link or a
-- vendor's item isn't.
local BOUND_LINES = { "ITEM_SOULBOUND", "ITEM_ACCOUNTBOUND", "ITEM_BNETACCOUNTBOUND" }
function Tooltip.IsBound(tooltip, data)
	local info = bagSlotInfo(tooltip.GetOwner and tooltip:GetOwner())
	if info and info.isBound then return true end
	for _, line in ipairs(data and data.lines or {}) do
		for _, name in ipairs(BOUND_LINES) do
			if _G[name] and line.leftText == _G[name] then return true end
		end
	end
	return false
end

-- The tooltips Profiteer has added to since they were last cleared: a
-- tooltip can come through more than one hook, and gets our lines once.
-- Only for those whose clearing we hear about (`guarded`).
local added, guarded = {}, {}

local function add(tooltip, item, data)
	if not (item and enabled()) then return end
	if issecretvalue and issecretvalue(item) then return end
	if guarded[tooltip] then
		if added[tooltip] then return end
		added[tooltip] = true
	end
	local whole = IsShiftKeyDown and IsShiftKeyDown()
	local lines = Tooltip.Lines(item, Tooltip.StackCount(tooltip), whole, Tooltip.IsBound(tooltip, data))
	if #lines > 0 then tooltip:AddLine(" ") end   -- sets Profiteer's part apart
	for _, line in ipairs(lines) do
		local l, r = line[3], line[4]
		tooltip:AddDoubleLine(Format.Coins(line[1]), Format.Coins(line[2]), l[1], l[2], l[3], r[1], r[2], r[3])
	end
end

local function itemFromLink(link)
	return link and tonumber(link:match("item:(%d+)"))
end

-- The item a tooltip shows. The tooltip's own data names it for most, but
-- not all: for a reagent in the profession window it's about the recipe. So
-- ask the tooltip which item it displays first, as other addons do.
local function itemOf(tooltip, data)
	if TooltipUtil and TooltipUtil.GetDisplayedItem then
		local ok, _, link = pcall(TooltipUtil.GetDisplayedItem, tooltip)
		local item = ok and itemFromLink(link)
		if item then return item end
	end
	return itemFromLink(data and data.hyperlink) or (data and data.id)
end

-- Only the main tooltips: not the comparison ones beside them.
local function wanted(tooltip)
	return tooltip == GameTooltip or tooltip == ItemRefTooltip
end

-- A reagent in the profession window: the item in that reagent slot.
local function reagentItem(tooltip, recipe, slot)
	local api = C_TradeSkillUI
	if api and api.GetRecipeFixedReagentItemLink and recipe and slot then
		local ok, link = pcall(api.GetRecipeFixedReagentItemLink, recipe, slot)
		local item = ok and itemFromLink(link)
		if item then return item end
	end
	-- The slot's own record of its reagents, on the button or the slot it's in.
	local owner = tooltip.GetOwner and tooltip:GetOwner()
	for _, frame in ipairs({ owner, owner and owner.GetParent and owner:GetParent() }) do
		local schematic = type(frame) == "table" and frame.reagentSlotSchematic
		local first = schematic and schematic.reagents and schematic.reagents[1]
		if first and first.itemID then return first.itemID end
	end
	return nil
end

-- Tooltips the game fills in some other way than as an item, for an item:
-- reagents in the profession window, on some clients.
local function hookOthers(processor)
	if processor.AllTypes then
		processor.AddTooltipPostCall(processor.AllTypes, function(tooltip, data)
			if not wanted(tooltip) or (data and data.type == Enum.TooltipDataType.Item) then return end
			if TooltipUtil and TooltipUtil.GetDisplayedItem then
				local ok, _, link = pcall(TooltipUtil.GetDisplayedItem, tooltip)
				if ok then add(tooltip, itemFromLink(link), data) end
			end
		end)
	end
	if GameTooltip and GameTooltip.SetRecipeReagentItem then
		hooksecurefunc(GameTooltip, "SetRecipeReagentItem", function(tooltip, recipe, slot)
			add(tooltip, reagentItem(tooltip, recipe, slot))
			tooltip:Show()   -- fits the tooltip round the lines added
		end)
	end
end

function Tooltip.Init()
	local processor = TooltipDataProcessor
	for _, tooltip in ipairs({ GameTooltip, ItemRefTooltip }) do
		if tooltip and tooltip.HookScript then
			guarded[tooltip] = true
			tooltip:HookScript("OnTooltipCleared", function(self) added[self] = nil end)
			tooltip:HookScript("OnHide", function(self) added[self] = nil end)
		end
	end
	if processor and processor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
		processor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
			if wanted(tooltip) then add(tooltip, itemOf(tooltip, data), data) end
		end)
		hookOthers(processor)
		-- Leave the game's "Sell Price" line off: the vendor price is in ours.
		local lineTypes = Enum.TooltipDataLineType
		if processor.AddLinePreCall and lineTypes and lineTypes.SellPrice then
			processor.AddLinePreCall(lineTypes.SellPrice, function(tooltip)
				if wanted(tooltip) and enabled() then return true end
			end)
		end
	elseif GameTooltip and GameTooltip.HookScript then
		GameTooltip:HookScript("OnTooltipSetItem", function(tooltip)
			add(tooltip, itemFromLink(select(2, tooltip:GetItem())))
		end)
	end
end

-- Pressing or letting go of Shift redraws the tooltip showing.
function Tooltip.OnModifier(key)
	if key ~= "LSHIFT" and key ~= "RSHIFT" then return end
	if GameTooltip and GameTooltip:IsShown() and GameTooltip.RefreshData then GameTooltip:RefreshData() end
end

-- /pf tooltip
function Tooltip.Toggle()
	local settings = Store.DB().settings
	settings.tooltip = not settings.tooltip
	return settings.tooltip
end

Events.OnLoad(Tooltip.Init)
Events.On("MODIFIER_STATE_CHANGED", Tooltip.OnModifier)
