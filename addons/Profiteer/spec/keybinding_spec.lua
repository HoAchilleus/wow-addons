-- The key binding that opens the profit browser.
local wow = require("wow")
local loadAddon = require("addon")

describe("Profiteer key binding", function()
	local ns, bindings, saved

	local function login()
		wow.fire("ADDON_LOADED", "Profiteer")
		wow.fire("PLAYER_LOGIN")
	end

	before_each(function()
		bindings, saved = {}, 0
		wow.reset({
			time = function(t) return t and os.time(t) or 1890000000 end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
			GetBindingKey = function(action)
				for key, bound in pairs(bindings) do if bound == action then return key end end
			end,
			GetBindingAction = function(key) return bindings[key] or "" end,
			SetBinding = function(key, action) bindings[key] = action end,
			SaveBindings = function() saved = saved + 1 end,
			GetCurrentBindingSet = function() return 1 end,
			BINDING_NAME_TOGGLESPELLBOOK = "Spellbook",
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "ProfiteerBrowser",
			"Profiteer_OnAddonCompartmentClick", "Profiteer_ToggleBrowser", "BINDING_HEADER_PROFITEER",
			"BINDING_NAME_PROFITEER_TOGGLE")
		ns = loadAddon("Profiteer")
	end)

	it("sets Ctrl+P the first time, if it's free", function()
		login()
		assert.are.equal("PROFITEER_TOGGLE", bindings["CTRL-P"])
		assert.are.equal(1, saved)
		assert.matches("Ctrl%+P now opens the profit browser", wow.printed[#wow.printed])
	end)

	it("only does it once, so a change or a cleared binding stays", function()
		login()
		bindings["CTRL-P"] = nil   -- you cleared it
		assert.is_nil(ns.KeyBinding.SetDefault())
		assert.is_nil(bindings["CTRL-P"])
	end)

	it("leaves Ctrl+P alone if something else uses it, and says so", function()
		bindings["CTRL-P"] = "TOGGLESPELLBOOK"
		login()
		assert.are.equal("TOGGLESPELLBOOK", bindings["CTRL-P"])
		assert.matches("Ctrl%+P is already used for Spellbook", wow.printed[#wow.printed])
	end)

	it("keeps a key you already set", function()
		bindings["ALT-F"] = "PROFITEER_TOGGLE"
		login()
		assert.is_nil(bindings["CTRL-P"])
		assert.are.equal(0, saved)
	end)

	it("waits until out of combat", function()
		wow.inCombat = true
		login()
		assert.is_nil(bindings["CTRL-P"])
		wow.inCombat = false
		assert.are.equal("set", ns.KeyBinding.SetDefault())
	end)

	it("opens and closes the profit browser", function()
		login()
		Profiteer_ToggleBrowser()
		assert.is_true(ns.Browser.IsShown())
		Profiteer_ToggleBrowser()
		assert.is_false(ns.Browser.IsShown())
	end)

	it("is declared in Bindings.xml", function()
		local file = assert(io.open("addons/Profiteer/Bindings.xml"))
		local xml = file:read("*a")
		file:close()
		assert.matches('<Binding name="PROFITEER_TOGGLE"', xml)
		assert.matches("Profiteer_ToggleBrowser%(%)", xml)
	end)
end)
