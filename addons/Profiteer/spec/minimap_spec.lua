-- The minimap button.
local wow = require("wow")
local loadAddon = require("addon")

describe("Profiteer minimap button", function()
	local ns, cursor

	local function login()
		wow.fire("ADDON_LOADED", "Profiteer")
		wow.fire("PLAYER_LOGIN")
	end
	local function button() return ns.MinimapButton.Button() end
	local function offset()
		local _, _, _, x, y = button():GetPoint(1)
		return x, y
	end

	before_each(function()
		cursor = { 0, 0 }
		wow.reset({
			time = function(t) return t and os.time(t) or 1890000000 end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
			GetCursorPosition = function() return cursor[1], cursor[2] end,
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "ProfiteerBrowser",
			"ProfiteerMinimapButton", "Profiteer_OnAddonCompartmentClick", "Minimap")
		local minimap = wow.newFrame("Minimap")
		minimap:_SetRect(1000, 1140, 800, 660)   -- 140 wide, centred on 1070, 730
		ns = loadAddon("Profiteer")
	end)

	it("sits on the minimap's edge at the saved angle", function()
		login()
		assert.is_true(button():IsShown())
		assert.are.equal("Interface\\AddOns\\Profiteer\\media\\pound", button().icon:GetTexture())
		local x, y = offset()
		local radius = 70 + 10
		assert.are.near(math.cos(math.rad(200)) * radius, x, 1e-9)
		assert.are.near(math.sin(math.rad(200)) * radius, y, 1e-9)
	end)

	it("opens the profit browser on a click", function()
		login()
		button():_Click()
		assert.is_true(ns.Browser.IsShown())
		button():_Click()
		assert.is_false(ns.Browser.IsShown())
	end)

	it("follows the mouse round the minimap while dragged, and remembers where", function()
		login()
		button():_RunScript("OnDragStart")
		cursor = { 1070, 830 }                 -- straight above the centre
		button():_RunScript("OnUpdate", 0.01)
		button():_RunScript("OnDragStop")
		assert.are.near(90, ProfiteerDB.settings.minimapAngle, 1e-9)
		local x, y = offset()
		assert.are.near(0, x, 1e-9)
		assert.are.near(80, y, 1e-9)
		assert.is_nil(button():GetScript("OnUpdate"))
	end)

	it("hides and comes back with /pf minimap", function()
		login()
		SlashCmdList.PROFITEER("minimap")
		assert.is_false(button():IsShown())
		assert.is_false(ProfiteerDB.settings.minimap)
		assert.matches("hidden", wow.printed[#wow.printed])
		SlashCmdList.PROFITEER("minimap")
		assert.is_true(button():IsShown())
	end)

	it("stays hidden at login when turned off", function()
		_G.ProfiteerDB = { settings = { minimap = false } }
		login()
		assert.is_nil(button())
	end)
end)
