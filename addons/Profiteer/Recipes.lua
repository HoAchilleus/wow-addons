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

-- The recipe a spell casts, or nil.
function Recipes.Get(spell)
	local recipe = cache[spell]
	if recipe == nil then
		local row = data()[spell]
		recipe = row and unpackRecipe(spell, row) or false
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

function Recipes.ProfessionName(id)
	return ns.Data and ns.Data.Professions and ns.Data.Professions[id]
end

-- Static facts about an item: name, quality, bind type and vendor prices.
function Recipes.Item(id)
	local row = ns.Data and ns.Data.Items and ns.Data.Items[id]
	if not row then return nil end
	return {
		id = id,
		name = row[1],
		quality = row[2],
		bindOnPickup = row[3] == 1,
		vendorSell = row[4] > 0 and row[4] or nil,
		vendorBuy = row[5] or nil,
	}
end

-- Forgets cached lookups; for tests that swap the data.
function Recipes.Reset()
	cache, byItem = {}, nil
end
