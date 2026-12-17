-- What to do with an item, and showing it on tooltips.
local wow = require("wow")
local loadAddon = require("addon")

local ELIXIR = 3170                      -- Peacebloom, 2 Earthroot, Empty Vial -> Minor Troll's Blood Elixir
local PEACEBLOOM, EARTHROOT, OUTPUT = 2447, 2449, 3382

describe("Profiteer advice", function()
	local ns, prices, tooltipHook, linePreCalls, shift, refreshed

	-- A tooltip that records the lines added to it.
	local function newTooltip()
		local tooltip = { lines = {}, gaps = 0 }
		function tooltip.AddLine(_, text)
			assert(text == " " and #tooltip.lines == 0, "only a gap, above our lines")
			tooltip.gaps = tooltip.gaps + 1
		end
		function tooltip.GetOwner() return tooltip.owner end
		function tooltip.IsShown() return true end
		function tooltip.RefreshData() refreshed = refreshed + 1 end
		function tooltip.SetRecipeReagentItem() end
		function tooltip.Show() end
		function tooltip.AddDoubleLine(_, left, right)
			tooltip.raw = right
			tooltip.icon = left:match("^|T(.-):18:18|t ") or tooltip.icon
			left = left:gsub("^|T.-:18:18|t ", "")
			tooltip.lines[#tooltip.lines + 1] = ns.Format.Plain(left) .. " = " .. ns.Format.Plain(right)
		end
		return tooltip
	end

	before_each(function()
		prices = { [PEACEBLOOM] = 10, [EARTHROOT] = 60, [OUTPUT] = 200 }   -- Earthroot vendors for 20c
		tooltipHook, linePreCalls, shift, refreshed = nil, {}, false, 0
		wow.reset({
			time = function(t) return t and os.time(t) or 1890000000 end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
			Enum = { TooltipDataType = { Item = 0 }, TooltipDataLineType = { SellPrice = 11 } },
			TooltipDataProcessor = {
				AddTooltipPostCall = function(_, fn) tooltipHook = fn end,
				AddLinePreCall = function(lineType, fn) linePreCalls[lineType] = fn end,
			},
			IsShiftKeyDown = function() return shift end,
			GameTooltip = newTooltip(),
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Auctionator",
			"Profiteer_OnAddonCompartmentClick")
		_G.Auctionator = {
			API = { v1 = { GetAuctionPriceByItemID = function(_, item) return prices[item] end } },
			Database = { GetPriceHistory = function() return {} end },
			State = { CurrentRealm = "PvE Horde" },
		}
		ns = loadAddon("Profiteer")
		wow.fire("ADDON_LOADED", "Profiteer")
		ProfiteerDB.settings.minAuction = 0   -- these prices are all pennies; tested on its own below
	end)

	local function know(spell)
		ProfiteerDB.characters["Crafter-5106"] = { known = { [spell] = true } }
	end

	local function hows(options)
		local out = {}
		for i, option in ipairs(options) do out[i] = option.how end
		return out
	end

	it("compares the AH, after the cut, with a vendor", function()
		local options = ns.Advice.For(EARTHROOT)
		assert.are.same({ "auction", "vendor" }, hows(options))
		assert.are.equal(57, options.best.value)            -- 60 less 5%
	end)

	it("values an item in a known recipe by what it adds to the craft", function()
		know(ELIXIR)
		local options = ns.Advice.For(EARTHROOT)
		-- The elixir sells for 190 after the cut; the other reagents cost 10 + 4 (vial from a vendor),
		-- whatever Earthroot itself costs.
		-- That leaves 176 for the 2 Earthroot: 88 each.
		assert.are.same({ "craft", "auction", "vendor" }, hows(options))
		assert.are.equal(88, options.best.value)
		assert.are.equal(ELIXIR, options.best.recipe.spell)
	end)

	describe("weighing a craft's other reagents", function()
		local MANA_POTION, MAGEROYAL, POTION = 2331, 785, 2455   -- Mageroyal, Peacebloom, Empty Vial

		before_each(function()
			ProfiteerDB.characters["Crafter-5106"] = { known = { [ELIXIR] = true, [MANA_POTION] = true } }
			prices[MAGEROYAL] = 20
		end)

		it("costs a mat you can buy at its price, however well another recipe uses it", function()
			prices[POTION] = 1000                    -- each Peacebloom makes ~9s as a mana potion...
			-- ...but another costs 10c on the AH, so using one in the elixir costs 10c.
			assert.are.equal("craft", ns.Advice.For(EARTHROOT).best.how)
			assert.are.equal(88, ns.Advice.For(EARTHROOT).best.value)
		end)

		it("costs a mat you can't buy at its best use, and gives way when that's worth more", function()
			prices[PEACEBLOOM] = nil                 -- none on the AH: the Peacebloom you have is all there is
			prices[POTION] = 1000
			local options = ns.Advice.For(EARTHROOT)
			-- The elixir would use up a Peacebloom worth ~9s as a mana potion: it loses, selling wins.
			assert.are.equal("auction", options.best.how)
			assert.are.equal(57, options.best.value)
		end)

		it("moves on to the next best craft", function()
			prices[POTION] = 1000
			local options = ns.Advice.For(PEACEBLOOM)
			assert.are.equal("craft", options.best.how)
			assert.are.equal(MANA_POTION, options.best.recipe.spell)
		end)

		it("doesn't count a cheap vendor mat at its best use (Greater Arcane Elixir)", function()
			-- Greater Arcane Elixir: 3 Dreamfoil, Mountain Silversage, Crystal Vial (5s at a vendor).
			-- Elixir of Brute Force also uses a Crystal Vial, and sells for far more.
			local GAE, BRUTE_FORCE = 17573, 17557
			local DREAMFOIL, SILVERSAGE, GAE_ITEM, BRUTE_ITEM = 13463, 13465, 13454, 13453
			ProfiteerDB.characters["Crafter-5106"] = { known = { [GAE] = true, [BRUTE_FORCE] = true } }
			prices[DREAMFOIL], prices[SILVERSAGE], prices[GAE_ITEM] = 2069, 1250, 12485
			prices[BRUTE_ITEM], prices[8846], prices[13466] = 26971, 300, 500
			local options = ns.Advice.For(SILVERSAGE)
			-- 12485 less the cut, less 3 Dreamfoil and the 5s vial: 51s 54c a Silversage.
			assert.are.equal("craft", options.best.how)
			assert.are.equal(GAE, options.best.recipe.spell)
			assert.are.equal("51s 54c", ns.Format.Money(options.best.value))
		end)

		it("costs a mat you'd sell for more than it costs at its price", function()
			prices[PEACEBLOOM] = 150                 -- Elixir: 190 - 150 - 4 = 36 for 2 Earthroot, 18 each
			assert.are.equal("auction", ns.Advice.For(EARTHROOT).best.how)
		end)
	end)

	it("leaves the AH out for a soulbound copy of a tradeable item", function()
		assert.are.same({ "vendor" }, hows(ns.Advice.For(EARTHROOT, nil, true)))
		_G.ITEM_SOULBOUND = "Soulbound"
		tooltipHook(GameTooltip, { id = EARTHROOT, lines = { { leftText = "Earthroot" }, { leftText = "Soulbound" } } })
		assert.are.same({ "VENDOR = 20c" }, GameTooltip.lines)
		_G.ITEM_SOULBOUND = nil
	end)

	it("adds to a reagent's tooltip in the profession window", function()
		GameTooltip.owner = { reagentSlotSchematic = { reagents = { { itemID = EARTHROOT } } } }
		GameTooltip:SetRecipeReagentItem(ELIXIR, 2)
		assert.are.same({ "SELL ON AH = 57c", "  Vendor = 20c" }, GameTooltip.lines)
	end)

	it("copes with a reagent's button having no bag", function()
		_G.C_Container = { GetContainerItemInfo = function(bag)
			assert(type(bag) == "number", "bad argument #1")      -- as the game does
		end }
		GameTooltip.owner = { GetBagID = function() end, GetID = function() return 0 end,
			reagentSlotSchematic = { reagents = { { itemID = EARTHROOT } } } }
		GameTooltip:SetRecipeReagentItem(ELIXIR, 2)
		assert.are.same({ "SELL ON AH = 57c", "  Vendor = 20c" }, GameTooltip.lines)
		_G.C_Container = nil
	end)

	it("says on the tooltip when you're keeping an item", function()
		ns.Store.ToggleKept(EARTHROOT)
		tooltipHook(GameTooltip, { id = EARTHROOT })
		assert.are.equal("  Kept: no sell badge (Alt+right-click to undo) = ", GameTooltip.lines[#GameTooltip.lines])
	end)

	it("knows a bag item is soulbound from its slot", function()
		_G.C_Container = { GetContainerItemInfo = function() return { isBound = true } end }
		GameTooltip.owner = { GetBagID = function() return 0 end, GetID = function() return 1 end }
		tooltipHook(GameTooltip, { id = EARTHROOT })
		assert.are.same({ "VENDOR = 20c" }, GameTooltip.lines)
		_G.C_Container = nil
	end)

	describe("the lowest AH price worth listing at", function()
		it("advises a vendor for things too cheap to bother listing", function()
			ProfiteerDB.settings.minAuction = 100            -- Earthroot's 60c is under 1s
			local options = ns.Advice.For(EARTHROOT)
			assert.are.same({ "vendor", "auction" }, hows(options))
			assert.is_true(options[2].cheap)
			tooltipHook(GameTooltip, { id = EARTHROOT })
			assert.are.same({ "VENDOR = 20c", "  AH, after cut (under 1s) = 57c" }, GameTooltip.lines)
		end)

		it("counts what a craft makes at its vendor price when that's too cheap to list too", function()
			ProfiteerDB.settings.minAuction = 1000           -- 10s: Earthroot and the elixir are both under
			know(ELIXIR)
			ns.Data.Items[OUTPUT][4] = 20                    -- the elixir vendors for 20c: crafting loses
			assert.are.equal("vendor", ns.Advice.For(EARTHROOT).best.how)
			ns.Data.Items[OUTPUT][4] = 150                   -- for 1s 50c: worth crafting, then vendoring
			local craft = ns.Advice.For(EARTHROOT).best
			assert.are.same({ "craft", "vendor" }, { craft.how, craft.sellTo })
			tooltipHook(GameTooltip, { id = EARTHROOT })
			assert.matches("%+19%% vs AH%)", GameTooltip.lines[1])   -- 68c against 57c
			for _, line in ipairs(GameTooltip.lines) do
				assert.is_nil(line:match("^  Sell"))                    -- no AH timing for a vendor sale
			end
		end)

		it("doesn't advise a craft that brings less than listing the mat, however cheap", function()
			ProfiteerDB.settings.minAuction = 100
			prices[OUTPUT] = 195
			ns.Data.Items[OUTPUT][4] = 0                     -- only the AH buys the elixir
			know(ELIXIR)
			prices[EARTHROOT] = 95                           -- 90c on the AH, 86c crafted, 20c at a vendor
			assert.are.same({ "vendor", "auction", "craft" }, hows(ns.Advice.For(EARTHROOT)))
			tooltipHook(GameTooltip, { id = EARTHROOT })
			assert.are.equal("VENDOR = 20c", GameTooltip.lines[1])
			assert.matches("%-5%%|r vs AH", GameTooltip.lines[3])
		end)

		it("doesn't suggest learning a recipe that brings less than listing the mat", function()
			ProfiteerDB.settings.minAuction = 100
			ns.Seen.Mark(ELIXIR, "trainer", ns.Store.Today())
			prices[EARTHROOT] = 95
			assert.is_nil(ns.Advice.For(EARTHROOT).learn)
			prices[EARTHROOT] = 60
			assert.are.equal(ELIXIR, ns.Advice.For(EARTHROOT).learn.recipe.spell)
		end)

		it("still says AH when it's the only way to sell", function()
			ProfiteerDB.settings.minAuction = 100
			ns.Data.Items[EARTHROOT][4] = 0                  -- no vendor price
			assert.are.equal("auction", ns.Advice.For(EARTHROOT).best.how)
		end)

		it("is set with /pf minah, 10s to start with", function()
			assert.are.equal(1000, ns.Store.DEFAULTS.minAuction)
			SlashCmdList.PROFITEER("minah 1g 50s")
			assert.are.equal(15000, ProfiteerDB.settings.minAuction)
			SlashCmdList.PROFITEER("minah 25")                -- a plain number is silver
			assert.are.equal(2500, ProfiteerDB.settings.minAuction)
			SlashCmdList.PROFITEER("minah lots")
			assert.are.equal(2500, ProfiteerDB.settings.minAuction)
			assert.matches("Give an amount", wow.printed[#wow.printed])
			SlashCmdList.PROFITEER("minah 0")
			assert.are.equal(0, ProfiteerDB.settings.minAuction)
		end)
	end)

	describe("the break-even price of crafted items", function()
		local ctx = { t = 1, who = "Crafter-5106" }
		-- The other two mats cost 5c each.
		local function buyAndCraft(earthroot)
			local recipe = ns.Recipes.Get(ELIXIR)
			for _, reagent in ipairs(recipe.reagents) do
				local paid = reagent.item == EARTHROOT and earthroot or 5
				ns.Ledger.Buy(ctx, "buy_ah", reagent.item, reagent.count, paid)
			end
			ns.Ledger.Craft(ctx, recipe, 1)
		end
		local function line()
			GameTooltip.lines = {}
			tooltipHook(GameTooltip, { id = OUTPUT })
			for _, text in ipairs(GameTooltip.lines) do
				if text:match("Break even") then return text end
			end
		end

		it("covers what the mats cost and the AH cut", function()
			buyAndCraft(10490)                               -- 1g 5s in all
			prices[OUTPUT] = 10000
			assert.are.equal("  Break even: AH is 10% below = 1g 10s 53c", line())
			prices[OUTPUT] = 12000
			assert.are.equal("  Break even: AH is 8% above = 1g 10s 53c", line())
			prices[OUTPUT] = nil
			assert.are.equal("  Break even = 1g 10s 53c", line())
		end)

		it("is exact when it divides evenly, and averages your batches", function()
			buyAndCraft(85)                                  -- 95c in all
			assert.are.equal(100, ns.Advice.BreakEven(OUTPUT).price)
			buyAndCraft(275)                                 -- 285c: 190c on average
			assert.are.equal(200, ns.Advice.BreakEven(OUTPUT).price)
		end)

		it("covers the whole stack while Shift is held", function()
			buyAndCraft(85)
			GameTooltip.owner, shift, prices[OUTPUT] = { count = 5 }, true, nil
			assert.are.equal("  Break even = 5s", line())
		end)

		it("says when a mat's cost had to be estimated", function()
			ns.Ledger.Craft({ t = 1, who = "x", market = function() return 10 end }, ns.Recipes.Get(ELIXIR), 1)
			assert.matches("Break even %(est%.%)", line())
		end)

		it("isn't there for free mats, or items you didn't craft", function()
			assert.is_nil(line())
			ns.Ledger.Buy(ctx, "buy_ah", OUTPUT, 1, 500)
			assert.is_nil(line())
			local recipe = ns.Recipes.Get(ELIXIR)
			for _, reagent in ipairs(recipe.reagents) do ns.Ledger.Farm(ctx, reagent.item, reagent.count) end
			ns.Ledger.Craft(ctx, recipe, 1)
			assert.is_nil(line())
		end)
	end)

	it("ignores recipes nobody knows", function()
		assert.are_not.equal("craft", ns.Advice.For(EARTHROOT).best.how)
	end)

	it("says to vendor what the AH doesn't pay for", function()
		prices[EARTHROOT] = 15   -- 14c after the cut, under the 20c a vendor pays
		assert.are.equal("vendor", ns.Advice.For(EARTHROOT).best.how)
	end)

	it("doesn't suggest the AH for bind-on-pickup items", function()
		ns.Data.Items[OUTPUT][3] = 1   -- make it bind on pickup
		prices[OUTPUT] = 999999
		assert.are.equal("vendor", ns.Advice.For(OUTPUT).best.how)
	end)

	describe("tooltips", function()
		it("adds the best use first, then the others", function()
			know(ELIXIR)
			tooltipHook(GameTooltip, { id = EARTHROOT })
			assert.are.same({
				"CRAFT Minor Troll's Blood Elixir (+54% vs AH) = 88c",   -- 88c against 57c
				"  AH, after cut = 57c",
				"  Vendor = 20c",
			}, GameTooltip.lines)
			assert.matches("^20|TInterface\\MoneyFrame\\UI%-CopperIcon", GameTooltip.raw)   -- drawn as coins
		end)

		it("suggests a recipe nobody knows when it would do better, with its cost and profit", function()
			ns.Seen.Mark(ELIXIR, "trainer", ns.Store.Today())   -- the game has shown it exists
			ns.Store.Recipe(ELIXIR).cost = 100                  -- 1s at the trainer
			tooltipHook(GameTooltip, { id = EARTHROOT })
			assert.are.same({
				"SELL ON AH = 57c",
				"  Vendor = 20c",
				"  Learn Minor Troll's Blood Elixir = 88c",
				"    recipe 1s, 56c profit a craft = ",   -- Earthroot at 60c here
			}, GameTooltip.lines)
		end)

		it("sets its part apart, and shows the action with an icon and colour", function()
			tooltipHook(GameTooltip, { id = EARTHROOT })
			assert.are.equal(1, GameTooltip.gaps)
			assert.matches("INV_Misc_Coin_02", GameTooltip.icon)
			assert.are.same({ 1, 0.82, 0 }, ns.Tooltip.Lines(EARTHROOT)[1][3])
			know(ELIXIR)
			assert.are.same({ 0.4, 0.8, 1 }, ns.Tooltip.Lines(EARTHROOT)[1][3])
			wow.track("C_Item")
			_G.C_Item = { GetItemIconByID = function(item) return item == OUTPUT and 134400 or nil end }
			assert.matches("^|T134400:18:18|t CRAFT", ns.Tooltip.Lines(EARTHROOT)[1][1])
		end)

		it("adds no gap when it has nothing to say", function()
			tooltipHook(GameTooltip, { id = 999999 })
			assert.are.equal(0, GameTooltip.gaps)
		end)

		it("shows losses in red", function()
			local RED_CODE = "|cff" .. ns.Format.TONE_COLORS.bad
			local craft = { how = "craft", value = -50, recipe = ns.Recipes.Get(ELIXIR) }
			local auction = { how = "auction", value = 100 }
			ns.Advice.For = function()
				return { auction, craft, best = auction, learn = { recipe = ns.Recipes.Get(ELIXIR), value = 120,
					profit = -30, cost = 100 } }
			end
			local lines = ns.Tooltip.Lines(EARTHROOT)
			assert.are.same({ 0.2, 0.87, 0.2 }, lines[1][4])               -- a gain stays green
			assert.are.same({ 0.93, 0.27, 0.27 }, lines[2][4])             -- the craft's -50c
			assert.matches(RED_CODE .. "-150%|r vs AH", lines[2][1], 1, true)
			assert.matches(RED_CODE .. "-30c|r profit a craft", lines[4][1], 1, true)
		end)

		it("doesn't suggest recipes that aren't better, known, or seen in the game", function()
			assert.is_nil(ns.Advice.For(EARTHROOT).learn)       -- not seen: may not exist
			ns.Seen.Mark(ELIXIR, "trainer", ns.Store.Today())
			prices[EARTHROOT] = 500                             -- selling beats crafting now
			assert.is_nil(ns.Advice.For(EARTHROOT).learn)
			prices[EARTHROOT] = 60
			know(ELIXIR)                                        -- known: it's a craft option instead
			assert.is_nil(ns.Advice.For(EARTHROOT).learn)
		end)

		it("finds the item a profession window reagent shows, whose data is about the recipe", function()
			wow.track("TooltipUtil")
			_G.TooltipUtil = { GetDisplayedItem = function()
				return "Earthroot", "|cffffffff|Hitem:" .. EARTHROOT .. "::::::::60:::::|h[Earthroot]|h|r"
			end }
			tooltipHook(GameTooltip, { id = ELIXIR })               -- the recipe's ID, not the item's
			assert.are.equal("SELL ON AH = 57c", GameTooltip.lines[1])
		end)

		it("hints at the stack's worth, and shows it while Shift is held", function()
			GameTooltip.owner = { count = 20 }
			tooltipHook(GameTooltip, { id = EARTHROOT })
			assert.are.same({
				"SELL ON AH = 57c",
				"  Vendor = 20c",
				"  Hold Shift for the stack of 20 = ",
			}, GameTooltip.lines)
			GameTooltip.lines, shift = {}, true
			tooltipHook(GameTooltip, { id = EARTHROOT })
			assert.are.same({
				"SELL ON AH x20 = 11s 40c",
				"  Vendor = 4s",
			}, GameTooltip.lines)
		end)

		it("finds the stack in a bag slot", function()
			_G.C_Container = { GetContainerItemInfo = function(bag, slot)
				return bag == 0 and slot == 3 and { stackCount = 7 } or nil
			end }
			wow.track("C_Container")
			GameTooltip.owner = { GetBagID = function() return 0 end, GetID = function() return 3 end }
			assert.are.equal(7, ns.Tooltip.StackCount(GameTooltip))
			GameTooltip.owner = nil
			assert.are.equal(1, ns.Tooltip.StackCount(GameTooltip))
		end)

		it("redraws as Shift goes down or up", function()
			wow.fire("MODIFIER_STATE_CHANGED", "LSHIFT", 1)
			wow.fire("MODIFIER_STATE_CHANGED", "LCTRL", 1)
			assert.are.equal(1, refreshed)
		end)

		it("leaves off the game's sell price line, unless the advice is off", function()
			assert.is_true(linePreCalls[11](GameTooltip))
			assert.is_nil(linePreCalls[11](newTooltip()))      -- not one of the main tooltips
			SlashCmdList.PROFITEER("tooltip")
			assert.is_nil(linePreCalls[11](GameTooltip))
		end)

		it("leaves other tooltips, and items without prices, alone", function()
			local comparison = newTooltip()
			tooltipHook(comparison, { id = EARTHROOT })
			assert.are.same({}, comparison.lines)
			tooltipHook(GameTooltip, { id = 999999 })
			assert.are.same({}, GameTooltip.lines)
		end)

		it("can be turned off with /pf tooltip", function()
			SlashCmdList.PROFITEER("tooltip")
			tooltipHook(GameTooltip, { id = EARTHROOT })
			assert.are.same({}, GameTooltip.lines)
			assert.matches("off", wow.printed[#wow.printed])
		end)
	end)
end)
