-- A small event bus, so each module wires up its own events.
--
--   Events.OnLoad(fn)          once the saved variables are loaded, in .toc order
--   Events.On(event, fn)       a game event ("MERCHANT_SHOW"), or one of ours
--   Events.Fire(event, ...)    one of ours ("PROFITEER_LEDGER_UPDATED")
--
-- Listeners run in the order they were added. An error in one goes to the
-- game's error handler and doesn't stop the others.
local ADDON, ns = ...

local Events = {}
ns.Events = Events

-- Events the addon raises itself.
Events.PRICES_UPDATED = "PROFITEER_PRICES_UPDATED"   -- auction prices or seen recipes changed
Events.AH_PRICE_CHANGED = "PROFITEER_AH_PRICE_CHANGED"  -- a search at the AH changed some prices, before the next sync
Events.LEDGER_UPDATED = "PROFITEER_LEDGER_UPDATED"   -- a trade was recorded
Events.MONEY_UPDATED = "PROFITEER_MONEY_UPDATED"     -- a change in gold was recorded (source, delta)
Events.DEALS_UPDATED = "PROFITEER_DEALS_UPDATED"     -- the flips on the AH were worked out afresh

local listeners, onLoad = {}, {}
local frame = CreateFrame("Frame")

local function call(fn, ...)
	if not geterrorhandler then return fn(...) end   -- tests: let errors through
	local n, args = select("#", ...), { ... }
	xpcall(function() fn(unpack(args, 1, n)) end, geterrorhandler())
end

local function dispatch(event, ...)
	for _, fn in ipairs(listeners[event] or {}) do call(fn, ...) end
end

local function ours(event)
	return event:sub(1, 10) == "PROFITEER_"
end

function Events.On(event, fn)
	if not listeners[event] then
		listeners[event] = {}
		if not ours(event) then frame:RegisterEvent(event) end
	end
	table.insert(listeners[event], fn)
end

function Events.Fire(event, ...)
	dispatch(event, ...)
end

function Events.OnLoad(fn)
	table.insert(onLoad, fn)
end

frame:RegisterEvent("ADDON_LOADED")
frame:SetScript("OnEvent", function(_, event, ...)
	if event == "ADDON_LOADED" then
		if ... == ADDON then
			for _, fn in ipairs(onLoad) do call(fn) end
		end
		if not listeners.ADDON_LOADED then return end
	end
	dispatch(event, ...)
end)
