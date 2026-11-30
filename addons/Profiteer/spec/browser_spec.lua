-- The profit browser window, against the WoW mock and the real data.
local wow = require("wow")
local loadAddon = require("addon")

local NOW = 1890000000
local DAY0 = os.time({ year = 2020, month = 1, day = 1, hour = 0 })
local TODAY = math.floor((NOW - DAY0) / 86400)

local ELIXIR = 3170       -- Minor Troll's Blood Elixir, profit 1s 36c at these prices
local WIZARD_OIL = 25124  -- Enchanting

local AH = { [2447] = 10, [2449] = 20, [3382] = 200 }

describe("Profiteer browser", function()
	local ns, parts

	local function slash(msg) SlashCmdList.PROFITEER(msg) end
	local function cell(row, column) return parts.rows[row].cells[column]:GetText() end
	local function visibleRows()
		local n = 0
		for _, row in ipairs(parts.rows) do if row:IsShown() then n = n + 1 end end
		return n
	end

	before_each(function()
		wow.reset({
			time = function(t) return t and os.time(t) or NOW end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Auctionator", "ProfiteerBrowser",
			"Profiteer_OnAddonCompartmentClick")
		_G.Auctionator = {
			API = { v1 = { GetAuctionPriceByItemID = function(_, item) return AH[item] end } },
			Database = { GetPriceHistory = function() return {} end },
			State = { CurrentRealm = "PvE Horde" },
		}
		ns = loadAddon("Profiteer")
		wow.fire("ADDON_LOADED", "Profiteer")
		ns.Browser.state.scope, ns.Browser.state.character, ns.Browser.state.profession = "seen", nil, nil
		ns.Browser.state.search, ns.Browser.state.profitableOnly = "", false
		ns.Browser.state.sort, ns.Browser.state.ascending, ns.Browser.state.selected = "profit", nil, nil
		ns.Browser.state.cooldowns, ns.Browser.state.offset = false, 0
	end)

	it("opens and closes with /pf, and closes with Escape", function()
		slash("")
		parts = ns.Browser._Parts()
		assert.is_true(parts.frame:IsShown())
		assert.are.same({ "ProfiteerBrowser" }, UISpecialFrames)
		slash("")
		assert.is_false(parts.frame:IsShown())
	end)

	it("opens from the addon compartment", function()
		Profiteer_OnAddonCompartmentClick()
		assert.is_true(ns.Browser.IsShown())
	end)

	it("says how to see recipes when none are seen yet", function()
		slash("")
		parts = ns.Browser._Parts()
		assert.are.equal(0, visibleRows())
		assert.matches("No recipes seen in the game yet", parts.footer:GetText())
	end)

	it("lists seen recipes with their profit", function()
		ns.Seen.Mark(ELIXIR, "trainer", TODAY)
		slash("")
		parts = ns.Browser._Parts()
		assert.are.equal(1, visibleRows())
		assert.matches("Minor Troll's Blood Elixir", cell(1, 1))
		assert.are.equal("Alchemy", cell(1, 2))
		assert.matches("1s 36c", cell(1, 3))
		assert.are.equal("252%", cell(1, 4))
		assert.are.equal("1 recipes", parts.footer:GetText())
	end)

	it("shows a recipe's details when clicked", function()
		ns.Seen.Mark(ELIXIR, "trainer", TODAY)
		slash("")
		parts = ns.Browser._Parts()
		assert.matches("Pick a recipe", parts.details:GetText())
		parts.rows[1]:_Click()
		assert.matches("Cost: 54c", parts.details:GetText())
		assert.is_true(parts.rows[1].selected:IsShown())
	end)

	it("filters by profession, scope and search", function()
		slash("")
		parts = ns.Browser._Parts()
		assert.are.equal("Seen in game", parts.buttons.show:GetText())
		parts.buttons.show:_MenuItems()[3].choose()
		assert.are.equal("All recipes", parts.buttons.show:GetText())
		assert.are.equal(20, visibleRows())
		assert.matches("showing 1%-20", parts.footer:GetText())
		local menu = parts.buttons.profession:_MenuItems()
		assert.are.equal("All professions", parts.buttons.profession:GetText())
		assert.are.same({ "All professions", "Alchemy", "Blacksmithing" }, { menu[1].text, menu[2].text, menu[3].text })
		menu[2].choose()
		assert.are.equal("Alchemy", parts.buttons.profession:GetText())
		for i = 1, visibleRows() do assert.are.equal("Alchemy", cell(i, 2)) end
		parts.buttons.profession:_MenuItems()[1].choose()
		assert.are.equal("All professions", parts.buttons.profession:GetText())
		parts.buttons.search:_Type("troll's blood")
		for i = 1, visibleRows() do assert.matches("Troll's Blood", cell(i, 1)) end
	end)

	it("shows what one character knows", function()
		ProfiteerDB.characters["Crafter-5106"] = { known = { [ELIXIR] = true } }
		ProfiteerDB.characters["Alt-5106"] = { known = { [WIZARD_OIL] = true } }
		slash("")
		parts = ns.Browser._Parts()
		local menu = parts.buttons.show:_MenuItems()
		assert.is_true(menu[4].divider)
		assert.are.same({ "Known by Alt", "Known by Crafter" }, { menu[5].text, menu[6].text })
		menu[5].choose()
		assert.are.equal("Known by Alt", parts.buttons.show:GetText())
		assert.are.equal(1, visibleRows())
		assert.matches("Wizard Oil", cell(1, 1))
		assert.matches("known", cell(1, 6))
	end)

	it("shows what an unknown recipe costs to learn", function()
		ns.Seen.Mark(ELIXIR, "trainer", TODAY)
		ns.Store.Recipe(ELIXIR).cost = 250
		slash("")
		parts = ns.Browser._Parts()
		assert.are.equal("Recipe", parts.headers[6].label:GetText())
		assert.are.equal("2s 50c", cell(1, 6))
	end)

	it("keeps cooldown crafts on their own tab", function()
		ns.Browser.state.scope = "all"
		ns.Browser.state.profession = 171
		slash("")
		parts = ns.Browser._Parts()
		assert.are.equal("Listed", parts.headers[8].label:GetText())
		for i = 1, visibleRows() do assert.are_not.matches("Arcanite Bar", cell(i, 1)) end
		parts.tabs[2]:_Click()
		assert.is_true(ns.Browser.state.cooldowns)
		assert.are.equal("Cooldown", parts.headers[8].label:GetText())
		assert.are.equal("Shared with", parts.headers[2].label:GetText())
		assert.matches("^14 recipes", parts.footer:GetText())   -- 12 transmutes, Gold Bar and Truesilver Bar
		local found = false
		for i = 1, visibleRows() do
			if cell(i, 1):match("Arcanite Bar") then
				found = true
				assert.are.equal("1d 23h", cell(i, 8))
				assert.matches("Transmute", cell(i, 2))
			end
		end
		assert.is_true(found)
		parts.tabs[1]:_Click()
		assert.is_false(ns.Browser.state.cooldowns)
	end)

	it("marks the station a recipe needs, and cooldowns of their own", function()
		ns.Browser.state.scope, ns.Browser.state.cooldowns = "all", true
		ns.Browser.state.search = "Mooncloth"
		slash("")
		parts = ns.Browser._Parts()
		assert.are.equal("Station", parts.headers[7].label:GetText())
		assert.matches("Mooncloth", cell(1, 1))
		assert.are.equal("Moonwell", cell(1, 7))
		assert.matches("%-", cell(1, 2))   -- Mooncloth's cooldown is its own
	end)

	it("keeps the filter row inside the window", function()
		slash("")
		parts = ns.Browser._Parts()
		local point, x = parts.buttons.refresh:GetPoint(1)
		assert.are.equal("TOPRIGHT", point)
		assert.is_true(x < 0)
	end)

	it("sorts by a column, and reverses on a second click", function()
		ns.Browser.state.scope = "all"
		ns.Browser.state.profession = 171
		slash("")
		parts = ns.Browser._Parts()
		parts.headers[1]:_Click()               -- name, A to Z
		assert.are.equal("Item ^", parts.headers[1].label:GetText())
		local first = cell(1, 1)
		parts.headers[1]:_Click()               -- Z to A
		assert.are.equal("Item v", parts.headers[1].label:GetText())
		assert.are_not.equal(first, cell(1, 1))
	end)

	it("scrolls with the mouse wheel", function()
		ns.Browser.state.scope = "all"
		slash("")
		parts = ns.Browser._Parts()
		local first = cell(1, 1)
		parts.rows[1]:_Wheel(-1)
		assert.matches("showing 4%-23", parts.footer:GetText())
		parts.rows[1]:_Wheel(5)
		assert.are.equal(first, cell(1, 1))
	end)

	it("redraws after a sync", function()
		slash("")
		parts = ns.Browser._Parts()
		assert.are.equal(0, visibleRows())
		ProfiteerDB.characters["Crafter-5106"] = { known = { [ELIXIR] = true } }
		ns.Seen.Mark(ELIXIR, "profession", TODAY)
		ns.Core.Sync()
		assert.are.equal(1, visibleRows())
	end)
end)
