-- The parts that talk to the game and Auctionator, against the WoW mock and
-- the real recipe data.
local wow = require("wow")
local loadAddon = require("addon")

local NOW = 1890000000                     -- a fixed "now" for time()
local DAY0 = os.time({ year = 2020, month = 1, day = 1, hour = 0 })
local TODAY = math.floor((NOW - DAY0) / 86400)

local ELIXIR = 3170           -- Minor Troll's Blood Elixir: Peacebloom, 2 Earthroot, Empty Vial
local WIZARD_OIL = 25124      -- taught by Formula: Minor Wizard Oil (item 20758)
local OIL_FORMULA = 20758

-- A small Auctionator: prices from `prices`, history from `history`.
local function fakeAuctionator(prices, history)
	return {
		API = { v1 = {
			GetAuctionPriceByItemID = function(_, item) return prices[item] end,
			GetAuctionAgeByItemID = function() return 0 end,
		} },
		Database = {
			GetPriceHistory = function(_, key) return history[key] or {} end,
		},
		State = { CurrentRealm = "PvE Horde" },
	}
end

local function itemLink(item)
	return "|cffffffff|Hitem:" .. item .. "::::::::60:::::|h[x]|h|r"
end

describe("Profiteer in the game", function()
	local ns, merchant, trainer, profession

	local function login()
		wow.fire("ADDON_LOADED", "Profiteer")
		wow.fire("PLAYER_LOGIN")
	end

	before_each(function()
		merchant, trainer, profession = {}, {}, { recipes = {}, learned = {}, yields = {}, slots = {} }
		wow.reset({
			time = function(t) return t and os.time(t) or NOW end,
			GetRealmName = function() return "" end,   -- as in Forever
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
			GetMerchantNumItems = function() return #merchant end,
			GetMerchantItemID = function(i) return merchant[i] and merchant[i].item end,
			C_MerchantFrame = { GetItemInfo = function(i) return merchant[i] and merchant[i].info end },
			GetNumTrainerServices = function() return #trainer end,
			GetTrainerServiceItemLink = function(i) return itemLink(trainer[i].item) end,
			GetTrainerServiceSkillReq = function(i) return "Alchemy", trainer[i].skill, true end,
			GetTrainerServiceCost = function(i) return trainer[i].cost end,
			GetTrainerServiceInfo = function(i) return "x", trainer[i].type end,
			C_TradeSkillUI = {
				GetAllRecipeIDs = function()
					profession.reads = (profession.reads or 0) + 1
					return profession.recipes
				end,
				IsTradeSkillLinked = function() return profession.linked or false end,
				GetRecipeInfo = function(spell) return { learned = profession.learned[spell] or false } end,
				GetRecipeSchematic = function(spell)
					local y = profession.yields[spell] or { 1, 1 }
					return { quantityMin = y[1], quantityMax = y[2], reagentSlotSchematics = profession.slots[spell] }
				end,
			},
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Auctionator")
		ns = loadAddon("Profiteer")
		login()
	end)

	describe("Store", function()
		it("sets up the saved variables with defaults", function()
			assert.are.equal(2, ProfiteerDB.version)
			assert.are.equal(365, ProfiteerDB.settings.historyDays)
			assert.are.same({}, ProfiteerDB.vendor)
		end)

		it("counts days the way Auctionator does", function()
			assert.are.equal(TODAY, ns.Store.Today())
		end)

		it("keeps history under Auctionator's name for the auction house", function()
			_G.Auctionator = fakeAuctionator({}, {})
			ns.Store.History()[1] = {}
			assert.is_truthy(ProfiteerDB.realms["PvE Horde"].history[1])
		end)

		it("keys by server ID without Auctionator, as the realm name is blank", function()
			assert.are.equal("server 5106 Horde", ns.Store.RealmKey())
			assert.are.equal("Crafter-5106", ns.Store.CharacterKey())
		end)

		it("moves data saved under blank realm names", function()
			ProfiteerDB.realms["-Horde"] = { history = { [7] = { [TODAY] = "1:1:" } } }
			ProfiteerDB.characters["Crafter-"] = { known = { [ELIXIR] = true } }
			ProfiteerDB.characters["Crafter-5106"] = { known = { [WIZARD_OIL] = true } }
			_G.Auctionator = fakeAuctionator({}, {})
			ns.Sync.Run()
			while wow.runTimers() > 0 do end
			assert.is_nil(ProfiteerDB.realms["-Horde"])
			assert.are.same({ [TODAY] = "1:1:" }, ProfiteerDB.realms["PvE Horde"].history[7])
			assert.is_nil(ProfiteerDB.characters["Crafter-"])
			assert.are.same({ [ELIXIR] = true, [WIZARD_OIL] = true }, ProfiteerDB.characters["Crafter-5106"].known)
		end)

		it("keeps what it already saved", function()
			_G.ProfiteerDB = { version = 1, settings = { historyDays = 30 }, vendor = { [1] = { price = 5 } } }
			ns.Store.Init()
			assert.are.equal(30, ProfiteerDB.settings.historyDays)
			assert.are.equal(5, ProfiteerDB.vendor[1].price)
		end)
	end)

	describe("Format", function()
		it("formats money", function()
			assert.are.equal("12g 34s 56c", ns.Format.Money(123456))
			assert.are.equal("5s", ns.Format.Money(500))
			assert.are.equal("0c", ns.Format.Money(0))
			assert.are.equal("-1g 5c", ns.Format.Money(-10005))
		end)

		it("puts coin icons in for money, and only money", function()
			local gold = "|TInterface\\MoneyFrame\\UI-GoldIcon:0:0:2:0|t"
			local copper = "|TInterface\\MoneyFrame\\UI-CopperIcon:0:0:2:0|t"
			assert.are.equal("12" .. gold .. " 5" .. copper .. " each", ns.Format.Coins("12g 5c each"))
			assert.are.equal("-3" .. gold, ns.Format.Coins("-3g"))
			for _, text in ipairs({ "1d 23h", "252%", "2 sales", "10 crafts", "|cff33cc99Profiteer|r", "2x Earthroot" }) do
				assert.are.equal(text, ns.Format.Coins(text))
			end
			assert.are.equal("12g 5c each", ns.Format.Plain(ns.Format.Coins("12g 5c each")))
		end)

		it("formats durations", function()
			assert.are.equal("1d 23h", ns.Format.Duration(169200))
			assert.are.equal("3d 23h", ns.Format.Duration(342000))
			assert.are.equal("1h", ns.Format.Duration(3600))
			assert.are.equal("10m", ns.Format.Duration(600))
			assert.are.equal("<1m", ns.Format.Duration(21))   -- not "21s", which reads as silver
		end)
	end)

	describe("History", function()
		local History = function() return ns.History end

		it("merges days, replacing a day already stored", function()
			local history = { [7] = { [100] = "1:1:" } }
			local days = { [7] = { { day = 100, low = 5, high = 9, available = 20 }, { day = 101, low = 6, high = 6 } } }
			local changed = History().Merge(history, { 7, 8 }, function(item) return days[item] end)
			assert.are.equal(2, changed)
			assert.are.same({
				{ day = 100, low = 5, high = 9, available = 20 },
				{ day = 101, low = 6, high = 6 },
			}, History().Get(history, 7))
			assert.is_nil(history[8])
			assert.are.equal(0, History().Merge(history, { 7 }, function(item) return days[item] end))
		end)

		it("prunes old days and empty items", function()
			local history = { [7] = { [10] = "1:1:", [20] = "2:2:" }, [8] = { [5] = "1:1:" } }
			assert.are.equal(2, History().Prune(history, 15))
			assert.are.same({ [7] = { [20] = "2:2:" } }, history)
		end)

		it("takes the normal price as the median low, without today", function()
			local history = { [7] = { [96] = "10:10:", [97] = "30:30:", [98] = "20:20:", [99] = "500:500:",
				[100] = "1:1:" } }
			assert.are.same({ 25, 4 }, { History().Normal(history, 7, 100, 7) })
			assert.is_nil(History().Normal(history, 8, 100, 7))
		end)
	end)

	describe("Vendor", function()
		it("learns a merchant's prices per item, skipping currency items", function()
			merchant = {
				{ item = 3371, info = { price = 25, stackCount = 5, numAvailable = -1 } },
				{ item = 8925, info = { price = 450, stackCount = 1, numAvailable = 3 } },
				{ item = 999, info = { price = 10, stackCount = 1, hasExtendedCost = true } },
			}
			wow.fire("MERCHANT_SHOW")
			assert.are.same({ price = 5, time = NOW }, ProfiteerDB.vendor[3371])
			assert.is_true(ProfiteerDB.vendor[8925].limited)
			assert.is_nil(ProfiteerDB.vendor[999])
		end)

		it("prefers learned prices over the data", function()
			assert.are.equal(4, ns.Vendor.Buy(ProfiteerDB.vendor, 3371))
			ProfiteerDB.vendor[3371] = { price = 3 }
			assert.are.equal(3, ns.Vendor.Buy(ProfiteerDB.vendor, 3371))
			assert.is_nil(ns.Vendor.Buy(ProfiteerDB.vendor, 2447))
		end)

		it("marks recipes whose recipe item a merchant sells", function()
			merchant = { { item = OIL_FORMULA, info = { price = 1000, stackCount = 1 } } }
			wow.fire("MERCHANT_SHOW")
			assert.are.equal(TODAY, ProfiteerDB.recipes[WIZARD_OIL].seen.vendor)
		end)
	end)

	describe("Seen", function()
		it("reads profession windows: learned recipes and yields", function()
			profession.recipes = { ELIXIR, WIZARD_OIL, 1 }   -- 1 isn't a recipe in the data
			profession.learned[ELIXIR] = true
			profession.yields[ELIXIR] = { 2, 4 }
			while wow.runTimers() > 0 do end   -- the sync after login
			wow.fire("TRADE_SKILL_SHOW")
			wow.fire("TRADE_SKILL_DATA_SOURCE_CHANGED")
			wow.fire("TRADE_SKILL_LIST_UPDATE")
			wow.runTimers()
			assert.are.equal(1, profession.reads)   -- once the updates stop
			assert.is_true(ns.Seen.IsSeen(ELIXIR))
			assert.is_nil(ProfiteerDB.recipes[1])
			assert.are.same({ [ELIXIR] = true }, ProfiteerDB.characters["Crafter-5106"].known)
			assert.is_true(ns.Seen.KnownByAnyone(ELIXIR))
			assert.are.equal(3, ns.Seen.Yield(ns.Recipes.Get(ELIXIR)))
		end)

		it("takes a recipe's reagents from the profession window when the server changed them", function()
			-- Minor Troll's Blood Elixir in the data: Peacebloom, 2 Earthroot, Empty Vial.
			local function slot(item, n, extra)
				local s = { reagents = { { itemID = item } }, quantityRequired = n, required = true }
				for k, v in pairs(extra or {}) do s[k] = v end
				return s
			end
			profession.recipes = { ELIXIR }
			profession.slots[ELIXIR] = { slot(2447, 1), slot(2449, 2), slot(3371, 1) }
			local fired = 0
			ns.Events.On(ns.Events.PRICES_UPDATED, function() fired = fired + 1 end)
			wow.fire("TRADE_SKILL_SHOW")
			wow.runTimers()
			assert.is_nil(ProfiteerDB.recipes[ELIXIR].reagents)     -- as the data has it
			assert.are.equal(0, fired)
			-- A hotfix: 3 Earthroot now, and an optional reagent that doesn't count.
			profession.slots[ELIXIR] = { slot(2447, 1), slot(2449, 3), slot(3371, 1), slot(999, 1, { required = false }) }
			wow.fire("TRADE_SKILL_LIST_UPDATE")
			wow.runTimers()
			assert.are.same({ 2447, 1, 2449, 3, 3371, 1 }, ProfiteerDB.recipes[ELIXIR].reagents)
			assert.are.equal(3, ns.Recipes.Get(ELIXIR).reagents[2].count)
			assert.are.equal(1, fired)
			wow.fire("TRADE_SKILL_LIST_UPDATE")                     -- the same again: nothing new
			wow.runTimers()
			assert.are.equal(1, fired)
			profession.slots[ELIXIR] = { slot(2447, 1), slot(2449, 2), slot(3371, 1) }   -- back as the data
			wow.fire("TRADE_SKILL_LIST_UPDATE")
			wow.runTimers()
			assert.is_nil(ProfiteerDB.recipes[ELIXIR].reagents)
			assert.are.equal(2, ns.Recipes.Get(ELIXIR).reagents[2].count)
		end)

		it("doesn't take being listed in a profession window as proof", function()
			profession.recipes = { WIZARD_OIL }
			wow.fire("TRADE_SKILL_SHOW")
			wow.runTimers()
			assert.is_false(ns.Seen.IsSeen(WIZARD_OIL))
		end)

		it("doesn't count another player's linked profession as known", function()
			profession.recipes, profession.linked = { ELIXIR }, true
			profession.learned[ELIXIR] = true
			wow.fire("TRADE_SKILL_SHOW")
			wow.runTimers()
			assert.is_true(ns.Seen.IsSeen(ELIXIR))
			assert.is_false(ns.Seen.KnownByAnyone(ELIXIR))
		end)

		it("rereads the window with /pf scan", function()
			profession.recipes = { ELIXIR, WIZARD_OIL }
			profession.learned[ELIXIR] = true
			SlashCmdList.PROFITEER("scan")
			assert.matches("lists 2 recipes; 1 of them are learned", wow.printed[#wow.printed])
			profession.recipes = {}
			SlashCmdList.PROFITEER("scan")
			assert.matches("Open a profession window first", wow.printed[#wow.printed])
		end)

		it("forgets recipes 0.1 saw only listed in a profession window", function()
			_G.ProfiteerDB = {
				version = 1,
				recipes = { [ELIXIR] = { seen = { profession = 1 } }, [WIZARD_OIL] = { seen = { profession = 1, auction = 2 } },
					[3171] = { seen = { profession = 1 } } },
				characters = { ["Crafter-"] = { known = { [3171] = true } } },
			}
			ns.Store.Init()
			assert.are.equal(2, ProfiteerDB.version)
			assert.are.same({}, ProfiteerDB.recipes[ELIXIR].seen)
			assert.are.same({ auction = 2 }, ProfiteerDB.recipes[WIZARD_OIL].seen)
			assert.are.same({ profession = 1 }, ProfiteerDB.recipes[3171].seen)
		end)

		it("reads trainers: offered recipes, skill to learn and cost", function()
			trainer = { { item = 3382, skill = 15, cost = 100, type = "used" } }
			wow.fire("TRAINER_SHOW")
			local recipe = ProfiteerDB.recipes[ELIXIR]
			assert.are.equal(TODAY, recipe.seen.trainer)
			assert.are.same({ 15, 100 }, { recipe.learn, recipe.cost })
			assert.is_true(ns.Seen.KnownByAnyone(ELIXIR))
		end)

		it("hasn't seen recipes the game hasn't shown", function()
			assert.is_false(ns.Seen.IsSeen(ELIXIR))
			assert.are.equal(1, ns.Seen.Yield(ns.Recipes.Get(ELIXIR)))
		end)
	end)

	describe("Sync", function()
		it("does nothing without Auctionator", function()
			assert.is_false(ns.Sync.Run())
		end)

		it("copies Auctionator's history and notes recipe items on the AH", function()
			_G.Auctionator = fakeAuctionator({ [OIL_FORMULA] = 5000 }, {
				["2447"] = { { rawDay = tostring(TODAY), minSeen = 8, maxSeen = 12, available = 40 } },
			})
			while wow.runTimers() > 0 do end   -- the sync after login
			assert.are.same({ { day = TODAY, low = 8, high = 12, available = 40 } },
				ns.History.Get(ns.Store.History(), 2447))
			assert.are.equal(TODAY, ProfiteerDB.recipes[WIZARD_OIL].seen.auction)
		end)

		it("syncs again after the auction house closes", function()
			wow.runTimers()
			_G.Auctionator = fakeAuctionator({}, { ["2447"] = { { rawDay = "5", minSeen = 1, maxSeen = 1 } } })
			ProfiteerDB.settings.historyDays = 100000
			wow.fire("AUCTION_HOUSE_CLOSED")
			while wow.runTimers() > 0 do end
			assert.are.equal(1, #ns.History.Get(ns.Store.History(), 2447))
		end)
	end)

	describe("/pf", function()
		local function slash(msg) SlashCmdList.PROFITEER(msg) end

		before_each(function()
			_G.Auctionator = fakeAuctionator({ [2447] = 10, [2449] = 20, [3382] = 200 }, {})
		end)

		it("ranks seen recipes by profit", function()
			profession.recipes = { ELIXIR }
			profession.learned[ELIXIR] = true
			wow.fire("TRADE_SKILL_SHOW")
			wow.runTimers()
			slash("top 5")
			-- 10 + 2*20 + 4 (vial from the vendor) = 54; 200 * 0.95 = 190
			assert.matches("1%. Minor Troll's Blood Elixir %(Alchemy%): 1s 36c", table.concat(wow.printed, "\n"))
		end)

		it("says how to see recipes when none are seen yet", function()
			slash("top")
			assert.matches("No recipes seen in the game yet", wow.printed[#wow.printed])
		end)

		it("can rank every recipe in a profession", function()
			slash("top 3 all alch")
			assert.matches("Top 3 by profit per craft %(all recipes, Alchemy%)", table.concat(wow.printed, "\n"))
		end)

		it("reports an unknown profession", function()
			slash("top fishing")
			assert.matches('No profession matches "fishing"', wow.printed[#wow.printed])
		end)

		it("shows status and help", function()
			slash("status")
			assert.matches("1968 recipes in the data", wow.printed[1])
			slash("help")
			assert.matches("/pf top", table.concat(wow.printed, "\n"))
		end)
	end)
end)
