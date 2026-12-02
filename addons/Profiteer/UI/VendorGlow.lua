-- While a vendor is open, a gold glow around the items in your bags that the
-- tooltip advises selling to one. Works on Baganator's bags. /pf vendor turns
-- it off.
--
-- Baganator's item buttons are reused as bags change: each one is checked
-- again whenever Baganator fills it in. Advice takes a moment to work out, so
-- it's done a slice per frame, once per item while prices stay the same.
local _, ns = ...
local Advice, Batches, Store, Events = ns.Advice, ns.Batches, ns.Store, ns.Events

local VendorGlow = {}
ns.VendorGlow = VendorGlow

local TEXTURE = "Interface\\Buttons\\UI-ActionButton-Border"
local SCALE = 1.7                -- the texture has a wide empty edge
local COLOR = { 1, 0.75, 0 }
local LAST_BAG = 5               -- 0 the backpack, 1-4 bags, 5 the reagent bag
local BATCH = "vendorglow"

local buttons, known = {}, {}    -- every item button, as a list and a set
local glows = {}                 -- [button] = its glow
local verdicts = {}              -- [item] = whether to sell it to a vendor
local open, queued = false, false

-- Whether the advice for an item is to sell it to a vendor.
function VendorGlow.IsForVendor(item)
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

local function show(button, shown)
	local glow = glows[button]
	if not shown then
		if glow then glow:Hide() end
		return
	end
	if not glow then
		glow = button:CreateTexture(nil, "OVERLAY", nil, 7)
		glow:SetTexture(TEXTURE)
		glow:SetBlendMode("ADD")
		glow:SetVertexColor(unpack(COLOR))
		glow:SetPoint("CENTER")
		glows[button] = glow
	end
	glow:SetSize(button:GetWidth() * SCALE, button:GetHeight() * SCALE)
	glow:Show()
end

local function enabled()
	return open and Store.Setting("vendorGlow")
end

local function paint(button)
	local item = enabled() and itemOf(button)
	show(button, item and VendorGlow.IsForVendor(item))
end

-- Checks every button again: straight off to clear them, otherwise a slice
-- per frame.
function VendorGlow.Refresh()
	queued = false
	if enabled() then
		Batches.Run(BATCH, buttons, paint)
	else
		Batches.Stop(BATCH)
		for button in pairs(glows) do show(button, false) end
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
			C_Timer.After(0, VendorGlow.Refresh)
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
function VendorGlow.Hook()
	local skins = Baganator and Baganator.API and Baganator.API.Skins
	if not (skins and skins.GetAllFrames and skins.RegisterListener) then return false end
	for _, details in ipairs(skins.GetAllFrames()) do add(details) end
	skins.RegisterListener(add)
	return true
end

-- /pf vendor
function VendorGlow.Toggle()
	local settings = Store.DB().settings
	settings.vendorGlow = not settings.vendorGlow
	VendorGlow.Refresh()
	return settings.vendorGlow
end

local function forget()
	verdicts = {}
	if open then VendorGlow.Refresh() end
end

Events.On("PLAYER_LOGIN", function() VendorGlow.Hook() end)
Events.On("MERCHANT_SHOW", function()
	open = true
	forget()
end)
Events.On("MERCHANT_CLOSED", function()
	open = false
	VendorGlow.Refresh()
end)
Events.On(Events.PRICES_UPDATED, forget)
