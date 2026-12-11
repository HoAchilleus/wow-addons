-- Shift-clicking items in the profit browser (UI/ItemLink.lua).
local wow = require("wow")
local loadAddon = require("addon")

local ELIXIR, OUTPUT = 3170, 3382   -- Minor Troll's Blood Elixir

describe("Profiteer item links", function()
	local ns, inserted, shift, chat, tabClicks

	local function frame(shown)
		return { IsVisible = function() return shown end }
	end

	before_each(function()
		inserted, shift, chat, tabClicks = {}, true, nil, 0
		wow.reset({
			time = function(t) return t and os.time(t) or 1890000000 end,
			date = os.date,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
			IsModifiedClick = function(action) return action == "CHATLINK" and shift end,
			ChatFrameUtil = {
				InsertLink = function(text) inserted[#inserted + 1] = text end,
				GetActiveWindow = function() return chat end,
			},
			C_Item = { GetItemInfo = function() return nil end },
			AuctionHouseFrame = frame(false),
			AuctionatorShoppingFrame = frame(false),
			AuctionatorTabs_Shopping = { Click = function() tabClicks = tabClicks + 1 end },
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Profiteer_OnAddonCompartmentClick",
			"Profiteer_ToggleBrowser", "BINDING_HEADER_PROFITEER", "BINDING_NAME_PROFITEER_TOGGLE", "ProfiteerBrowser")
		ns = loadAddon("Profiteer")
		wow.fire("ADDON_LOADED", "Profiteer")
	end)

	it("links the item, by name until the game has loaded it", function()
		ns.ItemLink.Insert(OUTPUT, "Minor Troll's Blood Elixir")
		_G.C_Item.GetItemInfo = function() return "name", "|Hitem:3382|h[name]|h" end
		ns.ItemLink.Insert(OUTPUT, "Minor Troll's Blood Elixir")
		assert.are.same({ "Minor Troll's Blood Elixir", "|Hitem:3382|h[name]|h" }, inserted)
		assert.are.equal(0, tabClicks)
	end)

	it("opens Auctionator's Shopping tab first, from another of the AH's tabs", function()
		_G.AuctionHouseFrame = frame(true)
		ns.ItemLink.Insert(OUTPUT, "x")
		assert.are.equal(1, tabClicks)
		_G.AuctionatorShoppingFrame = frame(true)          -- already there
		ns.ItemLink.Insert(OUTPUT, "x")
		_G.AuctionatorShoppingFrame = frame(false)
		_G.AuctionHouseFrame.SearchBar = frame(true)       -- the game's own search
		ns.ItemLink.Insert(OUTPUT, "x")
		_G.AuctionHouseFrame.SearchBar, chat = nil, {}     -- typing in chat
		ns.ItemLink.Insert(OUTPUT, "x")
		assert.are.equal(1, tabClicks)
		assert.are.equal(4, #inserted)
	end)

	it("works on the browser's rows, which a plain click still picks", function()
		ns.Seen.Mark(ELIXIR, "trainer", ns.Store.Today())
		ns.Browser.state.scope, ns.Browser.state.profession = "seen", nil
		SlashCmdList.PROFITEER("")
		local row = ns.Browser._Parts().rows[1]
		row:_Click()
		assert.are.same({ "Minor Troll's Blood Elixir" }, inserted)
		assert.is_nil(ns.Browser.state.selected)
		shift = false
		row:_Click()
		assert.are.equal(1, #inserted)
		assert.is_not_nil(ns.Browser.state.selected)
	end)

	it("works on a recipe's reagent lines in the details panel", function()
		ns.Seen.Mark(ELIXIR, "trainer", ns.Store.Today())
		ns.Browser.state.scope, ns.Browser.state.profession = "seen", nil
		SlashCmdList.PROFITEER("")
		shift = false
		ns.Browser._Parts().rows[1]:_Click()
		local details = ns.Browser._Parts().details
		local earthroot, cost
		for _, line in ipairs(details.lines) do
			if line:IsShown() and line.item == 2449 then earthroot = line end
			if line:IsShown() and line.tipTitle == "Cost" then cost = line end
		end
		earthroot:_RunScript("OnMouseUp", "LeftButton")    -- not shifted: nothing
		shift = true
		cost:_RunScript("OnMouseUp", "LeftButton")         -- not about an item
		earthroot:_RunScript("OnMouseUp", "LeftButton")
		assert.are.same({ "Earthroot" }, inserted)
	end)
end)
