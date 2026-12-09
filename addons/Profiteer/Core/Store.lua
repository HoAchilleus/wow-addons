-- The saved variables (ProfiteerDB) and where each kind of data lives in it.
--
-- ProfiteerDB = {
--   version = 2,
--   settings = { historyDays = 365, minimap = true, minimapAngle = 200,
--                browser = { what the window showed, and where; see UI/Browser.lua } },
--   vendor = { [item] = { price = unit price, limited = bool, time = when seen } },
--   recipes = { [spell] = { seen = { [how] = day }, learn = skill, cost = trainer cost,
--                           yield = { min, max } } },
--   characters = { ["Name-<server>"] = { known = { [spell] = true }, money = copper } },
--   realms = { [auction house] = { history = { [item] = { [day] = "low:high:available" } } } },
--   ledger = { lots = ..., events = ..., names = ... },   see Model/Ledger.lua
--   gold = { [day] = copper on all your characters },
--   money = { [day] = { [source] = { gained, spent } } },   see Game/Money.lua
--   depositsFrom = day,   the first that AH deposits count as a cost
--   sessions = { dungeon runs, raids, questing and farming },   see Game/Sessions.lua
--   keep = { [item] = true },   items you're keeping: no sell badge on them
-- }
local _, ns = ...

local Store = {}
ns.Store = Store

Store.VERSION = 2
Store.DEFAULTS = {
	historyDays = 365,
	minimap = true,         -- show the minimap button
	minimapAngle = 200,     -- where on the minimap's edge, in degrees (0 is east)
	tooltip = true,         -- advice on item tooltips
	professionTags = true,  -- profit against each recipe in the profession window
	vendorMark = true,      -- an icon on what to sell, while a vendor is open
	auctionMark = true,     -- the same for the AH
	minAuction = 1000,      -- copper: an AH price under this isn't worth listing (/pf minah)
}

-- Days are counted from 1 January 2020 in local time, as Auctionator does, so
-- its days and ours line up.
local EPOCH

-- The day a time falls on.
function Store.DayOf(t)
	EPOCH = EPOCH or time({ year = 2020, month = 1, day = 1, hour = 0 })
	return math.floor((t - EPOCH) / 86400)
end

function Store.Today()
	return Store.DayOf(time())
end

-- The time a day starts.
function Store.DayStart(day)
	EPOCH = EPOCH or time({ year = 2020, month = 1, day = 1, hour = 0 })
	return EPOCH + day * 86400
end

local function sub(tbl, key)
	tbl[key] = tbl[key] or {}
	return tbl[key]
end

local function knownByAnyone(db, spell)
	for _, char in pairs(db.characters) do
		if char.known and char.known[spell] then return true end
	end
	return false
end

-- Changes to saved data between versions.
local upgrades = {
	-- 0.1 counted every recipe listed in a profession window as seen, but the
	-- window lists unobtainable recipes too: keep only learned ones.
	[2] = function(db)
		for spell, recipe in pairs(db.recipes) do
			if recipe.seen and recipe.seen.profession and not knownByAnyone(db, spell) then
				recipe.seen.profession = nil
			end
		end
	end,
}

function Store.Init()
	local db = ProfiteerDB or {}
	ProfiteerDB = db
	local settings = sub(db, "settings")
	for key, value in pairs(Store.DEFAULTS) do
		if settings[key] == nil then settings[key] = value end
	end
	sub(db, "vendor")
	sub(db, "recipes")
	sub(db, "characters")
	sub(db, "realms")
	sub(db, "keep")
	for version = (db.version or Store.VERSION) + 1, Store.VERSION do
		upgrades[version](db)
	end
	db.version = Store.VERSION
	return db
end

function Store.DB() return ProfiteerDB end
function Store.Setting(key) return ProfiteerDB.settings[key] end

-- The profit browser's saved state (what it showed and where it was).
function Store.BrowserSettings()
	return sub(ProfiteerDB.settings, "browser")
end

-- The server ID in the player's GUID ("Player-<server>-<id>"). Forever's
-- GetRealmName() returns "", but this is always there.
local function serverID()
	local guid = UnitGUID("player")
	return guid and guid:match("^Player%-(%d+)%-") or "?"
end

-- Auction prices are kept per auction house. Auctionator already works out
-- which one this is, and the history comes from it, so use its name; without
-- Auctionator, the server and faction.
function Store.RealmKey()
	local realm = Auctionator and Auctionator.State and Auctionator.State.CurrentRealm
	if type(realm) == "string" and realm ~= "" then return realm end
	return "server " .. serverID() .. " " .. (UnitFactionGroup("player") or "?")
end

function Store.CharacterKey()
	return (UnitName("player") or "?") .. "-" .. serverID()
end

local function merge(into, from)
	for key, value in pairs(from) do
		if type(value) == "table" and type(into[key]) == "table" then
			merge(into[key], value)
		elseif into[key] == nil then
			into[key] = value
		end
	end
end

-- Version 0.1 keyed data by realm name, which Forever leaves blank, giving
-- "-Horde" and "Name-". Moves that data under the keys used now; run once
-- the player and Auctionator are loaded.
function Store.MoveBlankRealmKeys()
	local db = ProfiteerDB
	for key, data in pairs(db.realms) do
		if key:match("^%-") and key ~= Store.RealmKey() then
			db.realms[Store.RealmKey()] = db.realms[Store.RealmKey()] or {}
			merge(db.realms[Store.RealmKey()], data)
			db.realms[key] = nil
		end
	end
	local blankChar = (UnitName("player") or "?") .. "-"
	local data = db.characters[blankChar]
	if data and blankChar ~= Store.CharacterKey() then
		db.characters[Store.CharacterKey()] = db.characters[Store.CharacterKey()] or {}
		merge(db.characters[Store.CharacterKey()], data)
		db.characters[blankChar] = nil
	end
end

-- This realm's price history: [item] = { [day] = "low:high:available" }.
function Store.History()
	return sub(sub(ProfiteerDB.realms, Store.RealmKey()), "history")
end

-- Whether `name` ("Name" or "Name-Realm") is one of your characters.
function Store.IsOwnCharacter(name)
	if type(name) ~= "string" or name == "" then return false end
	name = name:match("^[^%-]+"):lower()
	for key in pairs(ProfiteerDB.characters) do
		if key:match("^[^%-]+"):lower() == name then return true end
	end
	return false
end

-- Items you're keeping (gear you wear, consumables you use...): the bags
-- show no sell badge on them, wherever you are.
function Store.IsKept(item)
	local keep = ProfiteerDB and ProfiteerDB.keep
	return keep ~= nil and keep[item] == true
end

-- Keeps an item or stops keeping it; returns whether it's kept now.
function Store.ToggleKept(item)
	sub(ProfiteerDB, "keep")[item] = not Store.IsKept(item) or nil
	return Store.IsKept(item)
end

-- The items kept, as a list of IDs.
function Store.Kept()
	local list = {}
	for item in pairs(ProfiteerDB.keep or {}) do list[#list + 1] = item end
	table.sort(list)
	return list
end

function Store.Character()
	local char = sub(ProfiteerDB.characters, Store.CharacterKey())
	sub(char, "known")
	return char
end

-- What's known about a recipe in the game (created on first use).
function Store.Recipe(spell)
	local recipe = sub(ProfiteerDB.recipes, spell)
	sub(recipe, "seen")
	return recipe
end

ns.Events.OnLoad(Store.Init)
