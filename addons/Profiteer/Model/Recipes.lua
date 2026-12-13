-- Reads the generated recipe and item data (Data/*.lua) as friendly tables.
-- No game API here, so it can be tested on its own.
local _, ns = ...

local Recipes = {}
ns.Recipes = Recipes

local cache, byItem = {}, nil

local function data()
	return ns.Data and ns.Data.Recipes or {}
end

local function unpackRecipe(spell, row)
	local recipe = {
		spell = spell,
		profession = row[1],
		item = row[2],
		count = row[3],
		yellow = row[4],
		grey = row[5],
		reagents = {},
	}
	for i = 6, #row, 2 do
		recipe.reagents[#recipe.reagents + 1] = { item = row[i], count = row[i + 1] }
	end
	return recipe
end

-- Reagents the game itself has shown for a recipe, where they differ from
-- the data (a server hotfix the data doesn't have yet): set by Game/Seen.lua
-- to function(spell) returning { item, count, item, count... } or nil.
Recipes.Overrides = nil

-- The recipe a spell casts, or nil.
function Recipes.Get(spell)
	local recipe = cache[spell]
	if recipe == nil then
		local row = data()[spell]
		recipe = row and unpackRecipe(spell, row) or false
		local override = recipe and Recipes.Overrides and Recipes.Overrides(spell)
		if override then
			recipe.reagents = {}
			for i = 1, #override, 2 do
				recipe.reagents[#recipe.reagents + 1] = { item = override[i], count = override[i + 1] }
			end
		end
		cache[spell] = recipe
	end
	return recipe or nil
end

-- Every recipe, in no particular order.
function Recipes.All()
	local list = {}
	for spell in pairs(data()) do
		list[#list + 1] = Recipes.Get(spell)
	end
	return list
end

-- The recipes that make an item (usually none or one).
function Recipes.ByItem(item)
	if not byItem then
		byItem = {}
		for spell, row in pairs(data()) do
			local list = byItem[row[2]] or {}
			list[#list + 1] = Recipes.Get(spell)
			byItem[row[2]] = list
		end
	end
	return byItem[item] or {}
end

-- The recipes that use an item as a reagent.
local usedIn
function Recipes.UsedIn(item)
	if not usedIn then
		usedIn = {}
		for spell in pairs(data()) do
			local recipe = Recipes.Get(spell)
			for _, reagent in ipairs(recipe.reagents) do
				local list = usedIn[reagent.item] or {}
				list[#list + 1] = recipe
				usedIn[reagent.item] = list
			end
		end
	end
	return usedIn[item] or {}
end

-- The recipe a recipe item (pattern, plans...) teaches, or nil.
function Recipes.ByRecipeItem(item)
	local spell = ns.Data and ns.Data.RecipeItems and ns.Data.RecipeItems[item]
	return spell and Recipes.Get(spell)
end

-- Every recipe item, as a list of item IDs.
function Recipes.RecipeItems()
	local list = {}
	for item in pairs(ns.Data and ns.Data.RecipeItems or {}) do list[#list + 1] = item end
	return list
end

-- The recipe item that teaches a recipe, or nil (trainer recipes).
function Recipes.TaughtBy(spell)
	if not Recipes._taughtBy then
		Recipes._taughtBy = {}
		for item, s in pairs(ns.Data and ns.Data.RecipeItems or {}) do Recipes._taughtBy[s] = item end
	end
	return Recipes._taughtBy[spell]
end

-- A recipe's cooldown in seconds (0 for none), and the group of recipes that
-- share it (like "Transmute - Alchemy"), or nil.
function Recipes.Cooldown(spell)
	local cd = ns.Data and ns.Data.Cooldowns and ns.Data.Cooldowns[spell]
	if not cd then return 0, nil end
	return cd[1], cd[2] or nil
end

-- The station a recipe must be crafted at ("Anvil", "Moonwell"...), or nil.
function Recipes.Station(spell)
	return ns.Data and ns.Data.Stations and ns.Data.Stations[spell]
end

-- Stations you place yourself, used up after a while: the item that places
-- one, and about how long it lasts in seconds (Forever's Alchemy Laboratory:
-- about 10 minutes, by the player's watch).
Recipes.PLACED_STATIONS = {
	["Alchemy Lab"] = { item = 279990, lasts = 600 },
}

-- The placed station a recipe needs ({ item, lasts }), or nil.
function Recipes.PlacedStation(spell)
	local station = Recipes.Station(spell)
	return station and Recipes.PLACED_STATIONS[station]
end

function Recipes.ProfessionName(id)
	return ns.Data and ns.Data.Professions and ns.Data.Professions[id]
end

-- What a vendor pays for an item according to the game itself, or nil while
-- the game hasn't loaded the item. The server can change a price after the
-- data was generated (Undeath Engine: 2g 50s in the data, 50s in the game).
local function gameSellPrice(id)
	if not (C_Item and C_Item.GetItemInfo) then return nil end
	return select(11, C_Item.GetItemInfo(id))
end

-- Static facts about an item: name, quality, bind type and vendor prices.
function Recipes.Item(id)
	local row = ns.Data and ns.Data.Items and ns.Data.Items[id]
	if not row then return nil end
	local sell = gameSellPrice(id) or row[4]
	return {
		id = id,
		name = row[1],
		quality = row[2],
		bindOnPickup = row[3] == 1,
		vendorSell = sell > 0 and sell or nil,
		vendorBuy = row[5] or nil,
	}
end

-- Forgets cached lookups; for tests that swap the data.
function Recipes.Reset()
	cache, byItem, usedIn, Recipes._taughtBy = {}, nil, nil, nil
end
