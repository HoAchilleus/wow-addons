-- Profit against each recipe in the game's profession window.
local wow = require("wow")
local loadAddon = require("addon")

local ELIXIR = 3170   -- Minor Troll's Blood Elixir: 1s 36c profit at these prices

describe("Profiteer profession tags", function()
	local ns, prices, box, rows

	-- The game's recipe list: a scroll box that fills rows in, and walks the
	-- rows showing.
	local function professionsFrame()
		box = { rows = {} }
		function box.RegisterCallback(_, event, fn, owner) box.callback = { event, fn, owner } end
		function box.ForEachFrame(_, fn)
			for _, row in ipairs(box.rows) do fn(row.frame, row.data) end
		end
		return { CraftingPage = { RecipeList = { ScrollBox = box } } }
	end

	local function recipeRow(spell)
		return { GetData = function() return { recipeInfo = { recipeID = spell } } end }
	end
	local function categoryRow()
		return { GetData = function() return { categoryInfo = { name = "Elixirs" } } end }
	end

	-- The scroll box fills a row in.
	local function show(data)
		local frame = wow.newFrame()
		rows[#rows + 1] = frame
		box.rows[#box.rows + 1] = { frame = frame, data = data }
		local callback = box.callback
		callback[2](callback[3], frame, data)
		return frame
	end
	-- A tag's text without colours or coin icons.
	local function tagText(frame)
		local text = frame.ProfiteerTag and ns.Format.Plain(frame.ProfiteerTag:GetText())
		return text and (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
	end

	before_each(function()
		prices, rows = { [2447] = 10, [2449] = 20, [3382] = 200 }, {}
		wow.reset({
			time = function(t) return t and os.time(t) or 1890000000 end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
			ScrollBoxListMixin = { Event = { OnInitializedFrame = "OnInitializedFrame" } },
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Auctionator", "ProfessionsFrame",
			"Profiteer_OnAddonCompartmentClick", "Profiteer_ToggleBrowser", "BINDING_HEADER_PROFITEER",
			"BINDING_NAME_PROFITEER_TOGGLE")
		_G.Auctionator = {
			API = { v1 = { GetAuctionPriceByItemID = function(_, item) return prices[item] end } },
			Database = { GetPriceHistory = function() return {} end },
			State = { CurrentRealm = "PvE Horde" },
		}
		ns = loadAddon("Profiteer")
		wow.fire("ADDON_LOADED", "Profiteer")
		_G.ProfessionsFrame = professionsFrame()   -- the game loads it when you first open a profession
		wow.fire("ADDON_LOADED", "Blizzard_Professions")
	end)

	it("hooks the recipe list when the profession window loads", function()
		assert.are.equal("OnInitializedFrame", box.callback[1])
	end)

	it("tags each recipe row with its profit, coloured", function()
		local row = show(recipeRow(ELIXIR))
		assert.are.equal("1s 36c", tagText(row))
		assert.matches("^|cff33dd33", row.ProfiteerTag:GetText())        -- green
		assert.matches("UI%-SilverIcon", row.ProfiteerTag:GetText())     -- coins
	end)

	it("narrows a long recipe name so it ends before the tag", function()
		-- A 200-wide row; the game's name starts 20 in and is sized to the row.
		local frame = wow.newFrame()
		frame:_SetRect(0, 200, 20, 0)
		frame.Label = frame:CreateFontString()
		frame.Label:_SetRect(20, 200, 20, 0)
		frame.Label._stringWidth = 170
		frame.Count = frame:CreateFontString()
		frame.Count._stringWidth = 20                            -- "[5]" after the name
		box.callback[2](box.callback[3], frame, recipeRow(ELIXIR))
		-- The tag reads "1s 36c" with coin icons: 4 characters and 2 icons, 48 wide.
		assert.are.equal(48, frame.ProfiteerTag:GetStringWidth())
		assert.are.equal(200 - 20 - 20 - 48 - 6 - 6, frame.Label._width)
		assert.is_false(frame.Label._wordWrap)

		local short = wow.newFrame()                           -- a short name is left alone
		short:_SetRect(0, 200, 20, 0)
		short.Label = short:CreateFontString()
		short.Label:_SetRect(20, 200, 20, 0)
		short.Label._stringWidth = 60
		box.callback[2](box.callback[3], short, recipeRow(ELIXIR))
		assert.are.equal(0, short.Label._width)
	end)

	it("leaves category rows alone, and clears a reused row", function()
		local row = show(categoryRow())
		assert.is_nil(row.ProfiteerTag)
		local reused = show(recipeRow(ELIXIR))
		box.callback[2](box.callback[3], reused, categoryRow())
		assert.is_false(reused.ProfiteerTag:IsShown())
	end)

	it("marks a recipe with a missing price", function()
		prices[3382] = nil
		ns.Data.Items[3382][4] = 0   -- and no vendor price
		assert.are.equal("?", tagText(show(recipeRow(ELIXIR))))
	end)

	it("redraws the rows showing when prices change", function()
		local row = show(recipeRow(ELIXIR))
		prices[3382] = 100
		ns.Events.Fire(ns.Events.PRICES_UPDATED)
		assert.are.equal("41c", tagText(row))                  -- 95 after the cut, less 54
	end)

	it("turns off and on with /pf tags", function()
		local row = show(recipeRow(ELIXIR))
		SlashCmdList.PROFITEER("tags")
		assert.is_false(row.ProfiteerTag:IsShown())
		SlashCmdList.PROFITEER("tags")
		assert.is_true(row.ProfiteerTag:IsShown())
	end)
end)
