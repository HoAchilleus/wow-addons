-- Badges at the top right of the items in your bags that the tooltip advises
-- selling where you are: pink with a vendor open, light blue at the AH. They're
-- bright, to stand out from the item art. Work on Baganator's bags. /pf vendor
-- and /pf ahmark turn them off. Alt+right-click an item to keep it: no badge
-- on it again (and again to undo); /pf keep lists what's kept.
--
-- Baganator's item buttons are reused as bags change: each one is checked
-- again whenever Baganator fills it in. Advice takes a moment to work out, so
-- it's done a slice per frame, once per item while prices stay the same.
local _, ns = ...
local Advice, Batches, Store, Events = ns.Advice, ns.Batches, ns.Store, ns.Events

local BagMarks = {}
ns.BagMarks = BagMarks

-- Where you can sell, by the advice (option.how) to mark there. `allows` says
-- whether a bag item can be sold there at all.
local PLACES = {
	vendor = {
		setting = "vendorMark", shown = "MERCHANT_SHOW", closed = "MERCHANT_CLOSED",
		icon = "Interface\\GossipFrame\\VendorGossipIcon", fill = { 1, 0, 0.8 },
		allows = function(info) return not info.hasNoValue end,
	},
	auction = {
		setting = "auctionMark", shown = "AUCTION_HOUSE_SHOW", closed = "AUCTION_HOUSE_CLOSED",
		icon = "Interface\\Icons\\INV_Misc_Coin_02", fill = { 0, 0.9, 1 },
		allows = function(info) return not info.isBound end,
	},
}

local SCALE = 0.5                -- of the button's size
local EDGE = 2                   -- the black edge round a badge
local LAST_BAG = 5               -- 0 the backpack, 1-4 bags, 5 the reagent bag
local BATCH = "bagmarks"

local buttons, known = {}, {}    -- every item button, as a list and a set
local badges = {}                -- [button] = its badge
local verdicts = {}              -- [item, -item if soulbound] = the best way to sell it (option.how), or false
local here, queued = nil, false  -- the place open now (a key of PLACES)

-- A soulbound copy of a tradeable item (an equipped BoE) can't go on the AH,
-- so its verdict is kept apart from the item's.
local function verdictKey(item, bound) return bound and -item or item end

local function bestWay(item, bound)
	local k = verdictKey(item, bound)
	if verdicts[k] == nil then
		local best = Advice.For(item, nil, bound).best
		verdicts[k] = best and best.how or false
	end
	return verdicts[k]
end

local function enabled()
	return here ~= nil and Store.Setting(PLACES[here].setting)
end

-- The item a button holds, if it's in your bags and can be sold here, and
-- whether that copy is soulbound. (Buttons showing the bank, or another
-- character's bags, aren't.)
local function itemOf(button)
	local parent = button:GetParent()
	local bag, slot = parent and parent.GetID and parent:GetID(), button:GetID()
	local shown = button.BGR and button.BGR.itemID
	if not (shown and bag and slot and bag >= 0 and bag <= LAST_BAG and slot > 0) then return nil end
	local info = C_Container.GetContainerItemInfo(bag, slot)
	if info and info.itemID == shown and PLACES[here].allows(info) then return shown, info.isBound == true end
	return nil
end

-- A badge: a black edge, a bright fill and an icon.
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
	badge.fill = layer("BORDER", EDGE)
	badge.icon = layer("ARTWORK", EDGE * 2)
	return badge
end

-- Shows the badge for a place on a button, or hides it (no place).
local function show(button, place)
	local badge = badges[button]
	if not place then
		if badge then badge:Hide() end
		return
	end
	if not badge then
		badge = createBadge(button)
		badges[button] = badge
	end
	local fill = place.fill
	badge.fill:SetColorTexture(fill[1], fill[2], fill[3], 1)
	badge.icon:SetTexture(place.icon)
	badge:SetSize(button:GetWidth() * SCALE, button:GetHeight() * SCALE)
	badge:Show()
end

local function paint(button)
	local item, bound
	if enabled() then item, bound = itemOf(button) end
	if item and Store.IsKept(item) then item = nil end
	show(button, item and bestWay(item, bound) == here and PLACES[here] or nil)
end

-- Checks every button again: straight off to clear them, otherwise a slice
-- per frame.
function BagMarks.Refresh()
	queued = false
	if enabled() then
		Batches.Run(BATCH, buttons, paint)
	else
		Batches.Stop(BATCH)
		for button in pairs(badges) do show(button, nil) end
	end
end

-- Baganator filled a button in.
local function filled(button)
	if not enabled() then return end
	local item, bound = itemOf(button)
	if item and verdicts[verdictKey(item, bound)] == nil then
		show(button, nil)
		if not queued then   -- the whole bag is often filled in at once
			queued = true
			C_Timer.After(0, BagMarks.Refresh)
		end
	else
		paint(button)
	end
end

local function say(msg)
	print("|cff33cc99Profiteer|r: " .. msg)
end

-- Keeps an item, or stops keeping it, and says so.
function BagMarks.ToggleKept(item)
	local name = ns.LedgerView.ItemName(item)
	if Store.ToggleKept(item) then
		say("Keeping " .. name .. ": no sell badge on it. Alt+right-click it again to undo.")
	else
		say("Not keeping " .. name .. ": it gets a sell badge again.")
	end
	BagMarks.Refresh()
end

-- Alt+right-click keeps the item (a modified click: the game doesn't use or
-- sell it).
local function clicked(button, mouse)
	if mouse ~= "RightButton" or not (IsAltKeyDown and IsAltKeyDown()) then return end
	local item = button.BGR and button.BGR.itemID
	if item then BagMarks.ToggleKept(item) end
end

local function add(details)
	local button = details.region
	if details.regionType ~= "ItemButton" or known[button] or not button.SetItemDetails then return end
	known[button] = true
	buttons[#buttons + 1] = button
	hooksecurefunc(button, "SetItemDetails", filled)
	button:HookScript("OnClick", clicked)
end

-- Finds Baganator's item buttons, those it has and those it makes later.
function BagMarks.Hook()
	local skins = Baganator and Baganator.API and Baganator.API.Skins
	if not (skins and skins.GetAllFrames and skins.RegisterListener) then return false end
	for _, details in ipairs(skins.GetAllFrames()) do add(details) end
	skins.RegisterListener(add)
	return true
end

-- /pf vendor and /pf ahmark: `how` is "vendor" or "auction".
function BagMarks.Toggle(how)
	local settings, key = Store.DB().settings, PLACES[how].setting
	settings[key] = not settings[key]
	BagMarks.Refresh()
	return settings[key]
end

local function forget()
	verdicts = {}
	if here then BagMarks.Refresh() end
end

Events.On("PLAYER_LOGIN", function() BagMarks.Hook() end)
for how, place in pairs(PLACES) do
	Events.On(place.shown, function()
		here = how
		forget()
	end)
	Events.On(place.closed, function()
		if here ~= how then return end   -- another place opened since
		here = nil
		BagMarks.Refresh()
	end)
end
Events.On(Events.PRICES_UPDATED, forget)
Events.On(Events.AH_PRICE_CHANGED, forget)
