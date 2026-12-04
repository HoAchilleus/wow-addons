-- Consumables you use up (potions, elixirs, flasks, food, bandages, scrolls),
-- as costs for the run or session you used them in.
--
-- The game doesn't say when you drink a potion, as action bars are protected,
-- so this watches how many of each consumable are in your bags. One that's
-- gone without being sold, mailed, traded, listed, banked or used in a craft
-- was used up. Destroying one counts as using it.
local _, ns = ...
local Ledger, Sessions, Store, Events = ns.Ledger, ns.Sessions, ns.Store, ns.Events

local Consumables = {}
ns.Consumables = Consumables

local CONSUMABLE = 0     -- Enum.ItemClass.Consumable
local LAST_BAG = 5       -- 0 the backpack, 1-4 bags, 5 the reagent bag
local SETTLE = 1         -- seconds to wait after the bags change
local QUIET = 3          -- seconds after a craft or a window closing to leave alone

local counts             -- [item] = how many are in your bags, as last seen
local classes = {}       -- [item] = whether it's a consumable
local open = {}          -- windows where items leave your bags other ways
local quietUntil = 0
local queued = false

local function consumable(item)
	if classes[item] == nil then
		local classID = C_Item and C_Item.GetItemInfoInstant and select(6, C_Item.GetItemInfoInstant(item))
		if classID == nil then return false end   -- not loaded yet: ask again next time
		classes[item] = classID == CONSUMABLE
	end
	return classes[item]
end

-- How many of each consumable are in your bags.
function Consumables.Count()
	local out = {}
	for bag = 0, LAST_BAG do
		for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.itemID and consumable(info.itemID) then
				out[info.itemID] = (out[info.itemID] or 0) + (info.stackCount or 1)
			end
		end
	end
	return out
end

-- Used up `n` of an item: takes them out of the ledger at what they cost,
-- against the session under way.
function Consumables.Used(item, n)
	local s = Sessions.For("use")
	local ctx = { t = time(), who = Store.CharacterKey(), market = ns.Trades.Worth, session = s and s.id }
	local event = Ledger.Use(ctx, item, n)
	Events.Fire(Events.LEDGER_UPDATED, event)
	return event
end

-- Looks at the bags again, recording what was used since last time.
function Consumables.Check()
	queued = false
	if not (C_Container and C_Container.GetContainerNumSlots) then return end
	if CursorHasItem and CursorHasItem() then return end   -- being moved: look once it's put down
	local now = Consumables.Count()
	if counts and next(open) == nil and GetTime() >= quietUntil then
		for item, n in pairs(counts) do
			local used = n - (now[item] or 0)
			if used > 0 then Consumables.Used(item, used) end
		end
	end
	counts = now
end

local function quiet() quietUntil = math.max(quietUntil, GetTime() + QUIET) end

Events.On("BAG_UPDATE_DELAYED", function()
	if queued then return end
	queued = true
	C_Timer.After(SETTLE, Consumables.Check)
end)
Events.On("PLAYER_ENTERING_WORLD", function() counts = nil end)

local WINDOWS = {
	merchant = { "MERCHANT_SHOW", "MERCHANT_CLOSED" },
	mail = { "MAIL_SHOW", "MAIL_CLOSED" },
	trade = { "TRADE_SHOW", "TRADE_CLOSED" },
	auction = { "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" },
	bank = { "BANKFRAME_OPENED", "BANKFRAME_CLOSED" },
	guildBank = { "GUILDBANKFRAME_OPENED", "GUILDBANKFRAME_CLOSED" },
}
for name, pair in pairs(WINDOWS) do
	Events.On(pair[1], function() open[name] = true end)
	Events.On(pair[2], function()
		open[name] = nil
		quiet()
	end)
end
Events.On(Events.LEDGER_UPDATED, function(event)
	if event and event.kind == "craft" then quiet() end
end)
