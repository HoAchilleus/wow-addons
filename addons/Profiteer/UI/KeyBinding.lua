-- A key binding to open the profit browser (Bindings.xml), listed in the
-- game's Key Bindings under AddOns > Profiteer. The first time Profiteer
-- runs, it sets Ctrl+P for it if that key is free; after that the binding is
-- yours to change or clear.
local _, ns = ...
local Store, Events = ns.Store, ns.Events

local KeyBinding = {}
ns.KeyBinding = KeyBinding

KeyBinding.ACTION = "PROFITEER_TOGGLE"
KeyBinding.DEFAULT_KEY = "CTRL-P"

BINDING_HEADER_PROFITEER = "Profiteer"
BINDING_NAME_PROFITEER_TOGGLE = "Open the profit browser"

-- What the binding runs.
function Profiteer_ToggleBrowser()
	ns.Browser.Toggle()
end

local function say(msg)
	print("|cff33cc99Profiteer|r: " .. msg)
end

-- Sets Ctrl+P, once. Returns what happened: "set", "taken", "had", or nil
-- when it's been done before (or can't be done in combat, so try next time).
function KeyBinding.SetDefault()
	local settings = Store.DB().settings
	if settings.keyBindingOffered or not SetBinding then return nil end
	if InCombatLockdown() then return nil end   -- bindings can't change in combat
	settings.keyBindingOffered = true
	if GetBindingKey(KeyBinding.ACTION) then return "had" end
	local current = GetBindingAction(KeyBinding.DEFAULT_KEY)
	if current and current ~= "" then
		local name = _G["BINDING_NAME_" .. current] or current
		say("Ctrl+P is already used for " .. name .. ". Set a key for Profiteer under Key Bindings, AddOns.")
		return "taken"
	end
	SetBinding(KeyBinding.DEFAULT_KEY, KeyBinding.ACTION)
	SaveBindings(GetCurrentBindingSet())
	say("Ctrl+P now opens the profit browser (change it under Key Bindings, AddOns).")
	return "set"
end

Events.On("PLAYER_LOGIN", KeyBinding.SetDefault)
