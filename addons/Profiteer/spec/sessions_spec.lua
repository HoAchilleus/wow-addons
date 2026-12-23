-- Dungeon runs and sessions in the world (Game/Sessions.lua), consumables used
-- (Game/Consumables.lua), and the Ledger's views of them (Views/SessionView.lua).
local wow = require("wow")
local loadAddon = require("addon")

local NOW = 1890000000
local LINEN, POTION, BOAR = 2589, 118, 769
local AH = { [LINEN] = 100, [POTION] = 50, [BOAR] = 30 }
local KILL = 300   -- the game's message for a quest kill

local function link(item) return "|cffffffff|Hitem:" .. item .. "::::::::60:::::|h[x]|h|r" end

describe("Profiteer sessions", function()
	local ns, now, place, dead, bags, cursor

	local function at(minutes) now = NOW + minutes * 60 end
	-- Arrives somewhere: an instance (with its type), a city or a zone.
	local function enter(where, kind)
		place = { where = where, kind = kind }
		wow.fire("PLAYER_ENTERING_WORLD", false, false)
	end
	local function loot(item, n)
		wow.fire("CHAT_MSG_LOOT", "You receive loot: " .. link(item) .. (n and ("x" .. n) or "") .. ".")
	end
	local function gold(source, delta) ns.Events.Fire(ns.Events.MONEY_UPDATED, source, delta) end
	local function current() return ns.Sessions.Current() end
	local function all() return ns.Sessions.All() end
	local function figures(s) return ns.SessionView.Figures(s) end
	local function bagsChange()
		wow.fire("BAG_UPDATE_DELAYED")
		wow.runTimers()
	end
	local function events() return ns.Ledger.DB().events end

	before_each(function()
		now, place, dead, bags, cursor = NOW, { where = "Durotar" }, false, {}, false
		wow.reset({
			time = function(t) return t and os.time(t) or now end,
			date = os.date,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
			IsInInstance = function()
				if place.kind then return true, place.kind end
				return false, "none"
			end,
			GetInstanceInfo = function() return place.where, place.kind, 1, "Normal", 5, 0, false, 43 end,
			GetRealZoneText = function() return place.where end,
			UnitIsDeadOrGhost = function() return dead end,
			CursorHasItem = function() return cursor end,
			GetMerchantNumItems = function() return 0 end,
			C_Container = {
				GetContainerNumSlots = function(bag) return bag == 0 and 4 or 0 end,
				GetContainerItemInfo = function(bag, slot) return bag == 0 and bags[slot] or nil end,
				UseContainerItem = function() end,
			},
			C_Item = { GetItemInfoInstant = function(item) return item, nil, nil, nil, nil, item == POTION and 0 or 7 end },
			LOOT_ITEM_SELF = "You receive loot: %s.",
			LOOT_ITEM_SELF_MULTIPLE = "You receive loot: %sx%d.",
			LOOT_ITEM_PUSHED_SELF = "You receive item: %s.",
			LOOT_ITEM_PUSHED_SELF_MULTIPLE = "You receive item: %sx%d.",
			LE_GAME_ERR_QUEST_ADD_KILL_SII = KILL,
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Auctionator", "ProfiteerBrowser",
			"Profiteer_OnAddonCompartmentClick", "Profiteer_ToggleBrowser", "BINDING_HEADER_PROFITEER",
			"BINDING_NAME_PROFITEER_TOGGLE")
		_G.Auctionator = {
			API = { v1 = { GetAuctionPriceByItemID = function(_, item) return AH[item] end } },
			Database = { GetPriceHistory = function() return {} end },
			State = { CurrentRealm = "PvE Horde" },
		}
		ns = loadAddon("Profiteer")
		wow.fire("ADDON_LOADED", "Profiteer")
		wow.fire("PLAYER_ENTERING_WORLD", true, false)
	end)

	describe("dungeons", function()
		it("records a run: its loot, gold and time, until you leave", function()
			enter("Wailing Caverns", "party")
			local run = current()
			assert.are.same({ "dungeon", "Wailing Caverns" }, { run.kind, run.place })
			at(1)
			loot(LINEN, 2)
			gold("loot", 500)
			at(4)
			wow.fire("PLAYER_REGEN_DISABLED")
			at(15)                                          -- 11 quiet minutes: still in the run
			loot(LINEN)
			at(20)
			enter("The Barrens")
			assert.is_nil(current())
			local f = figures(run)
			assert.are.same({ 300, 500, 800 }, { f.worth, f.gold, f.net })
			assert.are.equal(1200, run.active)              -- from entering to leaving
			assert.are.equal(800 * 3600 / 1200, f.perHour)
			local rows = ns.SessionView.Rows({ period = "7" })
			assert.are.same({ "Dungeon", "Wailing Caverns", 1200, 800 }, { rows[1].what, rows[1].name,
				rows[1].duration, rows[1].net })
		end)

		it("keeps one run going through a corpse run, but starts another on a new entry", function()
			enter("Wailing Caverns", "party")
			at(2)
			loot(LINEN)
			dead = true
			at(3)
			enter("The Barrens")                            -- released: outside, a ghost
			at(6)
			enter("Wailing Caverns", "party")
			assert.are.equal(1, current().id)
			assert.are.equal(360, current().active)         -- the run back counts
			dead = false
			at(10)
			enter("The Barrens")
			at(12)
			enter("Wailing Caverns", "party")
			assert.are.equal(2, current().id)
		end)

		it("carries on with a run after a reload, however quiet it was", function()
			enter("Wailing Caverns", "party")
			at(10)
			wow.fire("PLAYER_LOGOUT")
			wow.fire("PLAYER_ENTERING_WORLD", false, true)
			assert.are.same({ 1, 600 }, { current().id, current().active })
		end)

		it("counts older runs from entering to the last thing done", function()
			ProfiteerDB.sessions = {
				{ id = 1, kind = "dungeon", place = "Ragefire Chasm", start = NOW, last = NOW + 2100, active = 300 },
				{ id = 2, kind = "farming", place = "Durotar", start = NOW, last = NOW + 2100, active = 300 },
			}
			wow.fire("ADDON_LOADED", "Profiteer")
			assert.are.same({ 2100, 300 }, { all()[1].active, all()[2].active })
		end)

		it("calls a raid a raid", function()
			enter("Molten Core", "raid")
			assert.are.equal("raid", current().kind)
		end)
	end)

	describe("in the world", function()
		it("splits questing from farming after 15 minutes, and ends at a city", function()
			loot(BOAR)
			assert.are.equal("farming", current().kind)
			at(5)
			wow.fire("QUEST_WATCH_UPDATE", 1)               -- soon after: it was questing all along
			assert.are.same({ 1, "questing" }, { current().id, current().kind })
			at(10)
			loot(BOAR)
			at(26)
			loot(BOAR)                                      -- 21 minutes since quest progress
			assert.are.same({ 2, "farming" }, { current().id, current().kind })
			at(45)
			wow.fire("UI_INFO_MESSAGE", KILL)               -- after 19 minutes farming
			assert.are.same({ 3, "questing" }, { current().id, current().kind })
			at(46)
			enter("Orgrimmar")
			assert.is_nil(current())
			-- Handing quests in and repairing in town count for the last session.
			wow.fire("QUEST_TURNED_IN", 1, 0, 2000)
			gold("quest", 2000)
			gold("repair", -300)
			wow.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 1)
			assert.are.equal(3, #all())
			local s = all()[3]
			assert.are.same({ 2000, -300, 1 }, { s.money.quest, s.money.repair, s.quests })
			assert.are.same({ "questing", "farming", "questing" }, { all()[1].kind, all()[2].kind, all()[3].kind })
		end)

		it("splits farming on the first thing earned in another zone", function()
			local function cross(where)
				place = { where = where }
				wow.fire("ZONE_CHANGED_NEW_AREA")
			end
			loot(BOAR)
			at(2)
			cross("The Barrens")
			wow.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 1)
			assert.are.equal(1, current().id)               -- only passing through, so far
			at(4)
			wow.fire("PLAYER_REGEN_DISABLED")
			assert.are.same({ 2, "farming", "The Barrens", 0 },
				{ current().id, current().kind, current().place, current().active })
			assert.are.same({ 240, "Durotar" }, { all()[1].active, all()[1].place })
			assert.is_nil(all()[1].open)
			at(5)
			loot(BOAR)
			assert.are.same({ 2, 60, 2 }, { current().id, current().active, events()[2].session })
			cross("")                                       -- the game hasn't said where yet
			loot(BOAR)
			assert.are.equal(2, current().id)
		end)

		it("keeps questing whole across zones, by progress or by your choice", function()
			loot(BOAR)
			current().label = "questing"
			place = { where = "The Barrens" }
			loot(BOAR)
			assert.are.equal(1, #all())
			current().label = nil
			wow.fire("QUEST_WATCH_UPDATE", 1)
			place = { where = "Ashenvale" }
			loot(BOAR)
			assert.are.same({ 1, "questing" }, { #all(), current().kind })
		end)

		it("starts nothing for a spell or a flight, only for what earns or costs", function()
			wow.fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 1)
			gold("travel", -50)
			assert.are.equal(0, #all())
			wow.fire("PLAYER_REGEN_DISABLED")
			gold("travel", -50)
			assert.are.equal(-50, current().money.travel)
		end)

		it("counts quest reward items, only just after a hand-in", function()
			wow.fire("CHAT_MSG_LOOT", "You receive item: " .. link(LINEN) .. ".")   -- bought, mailed...
			assert.are.equal(0, #events())
			wow.fire("QUEST_TURNED_IN", 1, 0, 0)
			wow.fire("CHAT_MSG_LOOT", "You receive item: " .. link(LINEN) .. ".")
			assert.are.same({ "farm", LINEN, 1 }, { events()[1].kind, events()[1].item, events()[1].session })
			assert.are.equal("questing", all()[1].kind)
		end)

		it("picks a session back up after a reload, unless you were away", function()
			loot(BOAR)
			at(2)
			wow.fire("PLAYER_ENTERING_WORLD", false, true)
			assert.are.equal(1, current().id)
			at(20)
			wow.fire("PLAYER_ENTERING_WORLD", true, false)
			assert.is_nil(current())
		end)
	end)

	it("counts consumables used against the session, but not those sold, crafted or being moved", function()
		bags[1] = { itemID = POTION, stackCount = 3 }
		bags[2] = { itemID = LINEN, stackCount = 5 }
		ns.Ledger.Buy({ t = now, who = "Crafter-5106" }, "buy_vendor", POTION, 3, 120)
		enter("Wailing Caverns", "party")
		local run = current()
		bagsChange()                                        -- the first look
		bags[1].stackCount, bags[2] = 2, nil
		bagsChange()
		assert.are.same({ "use", POTION, 1, 40, 40, run.id }, { events()[2].kind, events()[2].item, events()[2].n,
			events()[2].cash, events()[2].value, events()[2].session })
		assert.are.equal(2, ns.Ledger.Held(POTION))
		assert.are.same({ 40, 40, -40 }, { figures(run).used, figures(run).usedCash, figures(run).net })

		wow.fire("MERCHANT_SHOW")
		bags[1].stackCount = 1
		bagsChange()
		wow.fire("MERCHANT_CLOSED")
		wow.clock = wow.clock + 5
		cursor, bags[1] = true, nil                         -- picked up
		bagsChange()
		cursor, bags[3] = false, { itemID = POTION, stackCount = 1 }
		bagsChange()
		assert.are.equal(2, #events())
		assert.are.equal(-40, ns.Graph.Series("net", "7").values[7])   -- a running cost: what it cost you
	end)

	it("counts loot at what it sold for once it sells, and the rest as it dropped", function()
		enter("Wailing Caverns", "party")
		local run = current()
		loot(LINEN, 4)
		enter("The Barrens")
		ns.Ledger.Sell({ t = now, who = "Crafter-5106" }, "sell_ah", LINEN, 2, 900)
		local f = figures(run)
		assert.are.same({ 900, 2, 4 }, { f.sold, f.soldN, f.items })
		assert.are.same({ 1100, 1100 }, { f.worth, f.net })   -- 2 sold for 900, 2 worth 100 each
		local function details()
			return table.concat(ns.SessionView.Details(ns.SessionView.Rows({ period = "7" })[1]):Text(), "\n")
		end
		assert.matches("\nLoot sold: 9s %(2 of 4%)\nLoot not sold: 2s %(2 of 4%)", details())
		assert.matches("%(4x, 2 sold%)", details())

		ns.Ledger.Sell({ t = now, who = "Crafter-5106" }, "sell_vendor", LINEN, 2, 20)
		assert.are.same({ 920, 920 }, { figures(run).worth, figures(run).net })
		assert.not_matches("Loot not sold", details())
		assert.matches("%(4x, sold%)", details())
	end)

	it("splits a sale between the runs its items dropped in", function()
		enter("Wailing Caverns", "party")
		local first = current()
		loot(LINEN, 1)
		enter("Orgrimmar")
		enter("Wailing Caverns", "party")
		local second = current()
		loot(LINEN, 3)
		enter("Orgrimmar")
		ns.Ledger.Sell({ t = now, who = "Crafter-5106" }, "sell_ah", LINEN, 2, 40)
		assert.are.same({ 20, 220 }, { figures(first).net, figures(second).net })
	end)

	it("groups runs by dungeon, per hour", function()
		enter("Wailing Caverns", "party")
		at(1)
		loot(LINEN)
		at(2)
		enter("The Barrens")
		at(3)
		enter("Wailing Caverns", "party")
		at(5)
		loot(LINEN, 3)
		enter("Orgrimmar")
		local rows = ns.SessionView.Activities({ period = "7" })
		assert.are.equal(1, #rows)
		assert.are.same({ "Wailing Caverns", "Dungeon", 2, 120, 200, 400, 6000 }, { rows[1].name, rows[1].what,
			rows[1].runs, rows[1].duration, rows[1].net, rows[1].total, rows[1].perHour })
	end)

	it("splits farming by zone, and keeps questing as one", function()
		local function session(where, quest)
			enter("Orgrimmar")                              -- ends the last one
			enter(where)
			loot(BOAR)
			if quest then wow.fire("QUEST_WATCH_UPDATE", 1) end
		end
		session("Durotar")
		session("Badlands")
		session("Badlands")
		session("Durotar", true)
		session("The Barrens", true)
		local function listed(search)
			local out = {}
			for _, row in ipairs(ns.SessionView.Activities({ period = "7", search = search })) do
				out[#out + 1] = row.name .. ", " .. row.what .. ": " .. row.runs
			end
			table.sort(out)
			return out
		end
		assert.are.same({ "Badlands, Farming: 2", "Durotar, Farming: 1", "Questing, Questing: 2" }, listed())
		assert.are.same({ "Badlands, Farming: 2", "Durotar, Farming: 1" }, listed("farming"))
		assert.are.same({ "Badlands, Farming: 2" }, listed("badl"))
	end)

	it("lets you count a session in the world as the other kind, in the browser", function()
		loot(BOAR)
		SlashCmdList.PROFITEER("")
		local parts = ns.Browser._Parts()
		parts.tabs[3]:_Click()
		parts.buttons.view:_MenuItems()[5].choose()
		assert.is_false(parts.buttons.relabel:IsShown())
		parts.rows[1]:_Click()
		assert.is_true(parts.buttons.relabel:IsShown())
		assert.are.equal("Count as questing", parts.buttons.relabel:GetText())
		parts.buttons.relabel:_Click()
		assert.are.equal("questing", all()[1].label)
		assert.are.equal("Questing", ns.Format.Plain(parts.rows[1].cells[2]:GetText()))
		assert.matches("Counted as questing by you", parts.details:Text())
		parts.buttons.relabel:_Click()
		assert.is_nil(all()[1].label)
		parts.buttons.view:_MenuItems()[6].choose()
		assert.matches("Durotar", parts.rows[1].cells[1]:GetText())
		assert.matches("Farming", parts.rows[1].cells[2]:GetText())
	end)
end)
