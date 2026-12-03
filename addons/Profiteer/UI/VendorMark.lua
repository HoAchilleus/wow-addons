-- While a vendor is open, a badge at the top right of the items in your bags
-- that the tooltip advises selling to one: bright, to stand out from the item
-- art. Works on Baganator's bags. /pf vendor turns it off.
--
-- Baganator's item buttons are reused as bags change: each one is checked
-- again whenever Baganator fills it in. Advice takes a moment to work out, so
-- it's done a slice per frame, once per item while prices stay the same.
local _, ns = ...
local Advice, Batches, Store, Events = ns.Advice, ns.Batches, ns.Store, ns.Events

local VendorMark = {}
ns.VendorMark = VendorMark

local TEXTURE = "Interface\\GossipFrame\\VendorGossipIcon"   -- the game's own for vendors
local SCALE = 0.5                -- of the button's size
local FILL = { 1, 0, 0.8 }       -- bright pink: hardly any item art or quality border is
local EDGE = 2                   -- the black edge round it
local LAST_BAG = 5               -- 0 the backpack, 1-4 bags, 5 the reagent bag
local BATCH = "vendormark"

local buttons, known = {}, {}    -- every item button, as a list and a set
local icons = {}                 -- [button] = its badge
local verdicts = {}              -- [item] = whether to sell it to a vendor
local open, queued = false, false

-- Whether the advice for an item is to sell it to a vendor.
function VendorMark.IsForVendor(item)
	if verdicts[item] == nil then
		local best = Advice.For(item).best
		verdicts[item] = best ~= nil and best.how == "vendor"
	end
	return verdicts[item]
end

-- The item a button holds, if it's in your bags and a vendor would buy it.
-- (Buttons showing the bank, or another character's bags, aren't.)
local function itemOf(button)
	local parent = button:GetParent()
	local bag, slot = parent and parent.GetID and parent:GetID(), button:GetID()
	local shown = button.BGR and button.BGR.itemID
	if not (shown and bag and slot and bag >= 0 and bag <= LAST_BAG and slot > 0) then return nil end
	local info = C_Container.GetContainerItemInfo(bag, slot)
	if info and info.itemID == shown and not info.hasNoValue then return shown end
	return nil
end

-- The badge: a black edge, a bright fill and the vendor bag.
local function createBadge(button)
	local badge = CreateFrame("Frame", nil, button)
	badge:SetPoint("TOPRIGHT")
	badge:SetFrameLevel(button:GetFrameLevel() + 10)   -- over Baganator's own corner texts
	local function layer(level, inset)
		local texture = badge:CreateTexture(nil, level)
		texture:SetPoint("TOPLEFT", inset, -inset)
		texture:SetPoint("BOTTOMRIGHT", -inset, inset)
		return texture
	end
	layer("BACKGROUND", 0):SetColorTexture(0, 0, 0, 1)
	layer("BORDER", EDGE):SetColorTexture(FILL[1], FILL[2], FILL[3], 1)
	layer("ARTWORK", EDGE):SetTexture(TEXTURE)
	return badge
end

local function show(button, shown)
	local icon = icons[button]
	if not shown then
		if icon then icon:Hide() end
		return
	end
	if not icon then
		icon = createBadge(button)
		icons[button] = icon
	end
	icon:SetSize(button:GetWidth() * SCALE, button:GetHeight() * SCALE)
	icon:Show()
end

local function enabled()
	return open and Store.Setting("vendorMark")
end

local function paint(button)
	local item = enabled() and itemOf(button)
	show(button, item and VendorMark.IsForVendor(item))
end

-- Checks every button again: straight off to clear them, otherwise a slice
-- per frame.
function VendorMark.Refresh()
	queued = false
	if enabled() then
		Batches.Run(BATCH, buttons, paint)
	else
		Batches.Stop(BATCH)
		for button in pairs(icons) do show(button, false) end
	end
end

-- Baganator filled a button in.
local function filled(button)
	if not enabled() then return end
	local item = itemOf(button)
	if item and verdicts[item] == nil then
		show(button, false)
		if not queued then   -- the whole bag is often filled in at once
			queued = true
			C_Timer.After(0, VendorMark.Refresh)
		end
	else
		paint(button)
	end
end

local function add(details)
	local button = details.region
	if details.regionType ~= "ItemButton" or known[button] or not button.SetItemDetails then return end
	known[button] = true
	buttons[#buttons + 1] = button
	hooksecurefunc(button, "SetItemDetails", filled)
end

-- Finds Baganator's item buttons, those it has and those it makes later.
function VendorMark.Hook()
	local skins = Baganator and Baganator.API and Baganator.API.Skins
	if not (skins and skins.GetAllFrames and skins.RegisterListener) then return false end
	for _, details in ipairs(skins.GetAllFrames()) do add(details) end
	skins.RegisterListener(add)
	return true
end

-- /pf vendor
function VendorMark.Toggle()
	local settings = Store.DB().settings
	settings.vendorMark = not settings.vendorMark
	VendorMark.Refresh()
	return settings.vendorMark
end

local function forget()
	verdicts = {}
	if open then VendorMark.Refresh() end
end

Events.On("PLAYER_LOGIN", function() VendorMark.Hook() end)
Events.On("MERCHANT_SHOW", function()
	open = true
	forget()
end)
Events.On("MERCHANT_CLOSED", function()
	open = false
	VendorMark.Refresh()
end)
Events.On(Events.PRICES_UPDATED, forget)
