-- Records each trade with another player that moves gold (a portal, a tip, an
-- item sold by hand) in the ledger. The gold is only known while the trade
-- window is open, and whether it went through only afterwards.
local _, ns = ...
local Ledger, Store, Events = ns.Ledger, ns.Store, ns.Events

local PlayerTrades = {}
ns.PlayerTrades = PlayerTrades

local COMPLETE = LE_GAME_ERR_TRADE_COMPLETE or 251
local CANCELLED = LE_GAME_ERR_TRADE_CANCELLED or 250

-- The trade under way: { partner, offered (net copper to you), agreed (the
-- same, once both accepted), closed }.
local pending

-- A value, unless the game is hiding it from addons.
local function plain(value)
	if issecretvalue and issecretvalue(value) then return nil end
	return value
end

local function money(read)
	return read and plain(read()) or 0
end

local function accepted(value)
	value = plain(value)
	return value == 1 or value == true
end

local function update()
	if not pending or pending.closed then return end
	pending.offered = money(GetTargetTradeMoney) - money(GetPlayerTradeMoney)
end

Events.On("TRADE_SHOW", function()
	pending = { partner = plain(UnitName("NPC")), offered = 0 }
	update()
end)
Events.On("TRADE_MONEY_CHANGED", update)
Events.On("TRADE_ACCEPT_UPDATE", function(player, target)
	if not pending or pending.closed then return end
	update()
	pending.agreed = accepted(player) and accepted(target) and pending.offered or nil
end)
-- Also fires on the way out of a trade that went through, before the message
-- saying so.
Events.On("TRADE_CLOSED", function()
	if pending then pending.closed = true end
end)
Events.On("UI_INFO_MESSAGE", function(message)
	message = plain(message)
	if not pending or (message ~= COMPLETE and message ~= CANCELLED) then return end
	local trade = pending
	pending = nil
	local net = trade.agreed or trade.offered
	if message == CANCELLED or net == 0 then return end
	local event = Ledger.Trade({ t = time(), who = Store.CharacterKey() }, trade.partner, net)
	Events.Fire(Events.LEDGER_UPDATED, event)
end)
