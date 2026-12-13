-- Which recipes are really in WoW: Forever. The recipe data comes from the
-- game's tables, which also hold recipes that aren't obtainable, so a recipe
-- counts as real once the game shows it somewhere:
--   profession  learned, as a profession window shows (the window also lists
--               unobtainable recipes, so being listed isn't enough)
--   trainer     offered by a trainer (which also gives the skill to learn it)
--   auction     its recipe item (pattern, plans...) has an auction price
--   vendor      its recipe item is sold by a merchant
-- Profession windows also tell us which recipes this character knows, how
-- many items a craft really makes, and its reagents as the server has them
-- now (hotfixes change some after the data was generated).
local _, ns = ...

local Seen = {}
ns.Seen = Seen

local Recipes, Store = ns.Recipes, ns.Store

-- Reagents read from a profession window win over the data's.
function Recipes.Overrides(spell)
	local db = ProfiteerDB and ProfiteerDB.recipes
	local stored = db and db[spell]
	return stored and stored.reagents
end

-- A recipe's reagents as a profession window's schematic shows them, as
-- { item, count, ... }, or nil when it doesn't show them. Only the basic
-- reagents every craft needs: not optional or finishing ones.
local function schematicReagents(schematic)
	local slots = schematic and schematic.reagentSlotSchematics
	if not slots then return nil end
	local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
	local flat = {}
	for _, slot in ipairs(slots) do
		local first = slot.reagents and slot.reagents[1]
		local isBasic = basic == nil or slot.reagentType == nil or slot.reagentType == basic
		if first and first.itemID and isBasic and slot.required ~= false and (slot.quantityRequired or 0) > 0 then
			flat[#flat + 1] = first.itemID
			flat[#flat + 1] = slot.quantityRequired
		end
	end
	return #flat > 0 and flat or nil
end

-- Whether two flat reagent lists match; `skip` fields of `b` come first (5
-- for a row of the data, whose reagents start at its 6th field).
local function sameReagents(a, b, skip)
	skip = skip or 0
	if #a ~= #b - skip then return false end
	for i, v in ipairs(a) do
		if b[i + skip] ~= v then return false end
	end
	return true
end

function Seen.Mark(spell, how, day)
	if not Recipes.Get(spell) then return false end
	local seen = Store.Recipe(spell).seen
	local isNew = not seen[how]
	seen[how] = day
	return isNew
end

-- True when the game has shown the recipe anywhere.
function Seen.IsSeen(spell)
	local recipe = ProfiteerDB.recipes[spell]
	return recipe ~= nil and recipe.seen ~= nil and next(recipe.seen) ~= nil
end

-- Marks recipes whose recipe item `hasItem(item)` says was seen.
-- Returns how many were new.
function Seen.FromRecipeItems(how, day, hasItem)
	local new = 0
	for _, item in ipairs(Recipes.RecipeItems()) do
		if hasItem(item) then
			local recipe = Recipes.ByRecipeItem(item)
			if recipe and Seen.Mark(recipe.spell, how, day) then new = new + 1 end
		end
	end
	return new
end

-- True when the profession window shows someone else's recipes: a profession
-- linked in chat, a guild member's, or an NPC crafting for you.
local function othersProfession()
	local api = C_TradeSkillUI
	return (api.IsTradeSkillLinked and api.IsTradeSkillLinked())
		or (api.IsTradeSkillGuild and api.IsTradeSkillGuild())
		or (api.IsNPCCrafting and api.IsNPCCrafting())
		or false
end

-- Reads the open profession window. Returns recipes listed and known.
function Seen.ScanProfession(day)
	if not (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs) then return 0, 0 end
	-- Another player's recipes still show what's in the game, but not what you know.
	local known = othersProfession() and {} or Store.Character().known
	local listed, learned, changed = 0, 0, false
	for _, spell in ipairs(C_TradeSkillUI.GetAllRecipeIDs() or {}) do
		if Recipes.Get(spell) then
			listed = listed + 1
			-- The window lists every recipe in the game's tables, obtainable or
			-- not, so only a learned one proves the recipe is real.
			local info = C_TradeSkillUI.GetRecipeInfo(spell)
			if info and info.learned then
				Seen.Mark(spell, "profession", day)
				known[spell] = true
				learned = learned + 1
			end
			local schematic = C_TradeSkillUI.GetRecipeSchematic and C_TradeSkillUI.GetRecipeSchematic(spell, false)
			if schematic and schematic.quantityMin and schematic.quantityMin > 0 then
				Store.Recipe(spell).yield = { schematic.quantityMin, schematic.quantityMax or schematic.quantityMin }
			end
			local reagents = schematicReagents(schematic)
			if reagents then
				local row = ns.Data.Recipes[spell]
				local override = not sameReagents(reagents, row, 5) and reagents or nil
				local stored = Store.Recipe(spell)
				local before = stored.reagents
				if (before == nil) ~= (override == nil) or (override and not sameReagents(override, before)) then
					stored.reagents = override
					changed = true
				end
			end
		end
	end
	if changed then
		Recipes.Reset()
		ns.Events.Fire(ns.Events.PRICES_UPDATED)
	end
	return listed, learned
end

local function itemFromLink(link)
	return link and tonumber(link:match("item:(%d+)"))
end

-- Reads the open trainer. Returns how many recipes it offers.
function Seen.ScanTrainer(day)
	if not GetNumTrainerServices then return 0 end
	local known = Store.Character().known
	local offered = 0
	for i = 1, GetNumTrainerServices() or 0 do
		local item = itemFromLink(GetTrainerServiceItemLink(i))
		for _, recipe in ipairs(item and Recipes.ByItem(item) or {}) do
			offered = offered + 1
			Seen.Mark(recipe.spell, "trainer", day)
			local stored = Store.Recipe(recipe.spell)
			local _, skill = GetTrainerServiceSkillReq(i)
			if skill and skill > 0 then stored.learn = skill end
			local cost = GetTrainerServiceCost(i)
			if cost and cost > 0 then stored.cost = cost end
			local _, serviceType = GetTrainerServiceInfo(i)
			if serviceType == "used" then known[recipe.spell] = true end
		end
	end
	return offered
end

-- How many of a craft's output to count on: what the game showed, else the data.
function Seen.Yield(recipe)
	local stored = ProfiteerDB.recipes[recipe.spell]
	local yield = stored and stored.yield
	if yield then return (yield[1] + yield[2]) / 2 end
	return recipe.count
end

-- True if any of your characters knows the recipe.
function Seen.KnownByAnyone(spell)
	for _, char in pairs(ProfiteerDB.characters) do
		if char.known and char.known[spell] then return true end
	end
	return false
end

-- Notes the recipe a recipe item teaches as seen `how`. Returns true if new.
function Seen.MarkRecipeItem(item, how, day)
	local recipe = Recipes.ByRecipeItem(item)
	return recipe ~= nil and Seen.Mark(recipe.spell, how, day)
end

-- Profession windows fire several updates in a row, and which recipes are
-- learned only arrives with a later one, so read once the updates stop: each
-- update starts a short wait, and only the last wait reads.
local PROFESSION_SETTLE = 0.3   -- seconds
local professionUpdates = 0
local function onProfession()
	professionUpdates = professionUpdates + 1
	local update = professionUpdates
	C_Timer.After(PROFESSION_SETTLE, function()
		if update == professionUpdates then Seen.ScanProfession(Store.Today()) end
	end)
end
for _, event in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
	"NEW_RECIPE_LEARNED" }) do
	ns.Events.On(event, onProfession)
end

local function onTrainer() Seen.ScanTrainer(Store.Today()) end
ns.Events.On("TRAINER_SHOW", onTrainer)
ns.Events.On("TRAINER_UPDATE", onTrainer)
