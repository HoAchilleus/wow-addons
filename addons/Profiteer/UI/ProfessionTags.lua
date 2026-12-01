-- Profit against each recipe in the game's profession window: a small tag
-- at the right of every recipe row, green for profit, red for a loss.
--
-- The window (ProfessionsFrame, from the Blizzard_Professions addon, loaded
-- the first time you open a profession) lists recipes in a scroll box that
-- reuses row frames; each row is tagged as the scroll box fills it in, and
-- the rows showing are redrawn when prices change. /pf tags turns it off.
local _, ns = ...
local Prices, Recipes, Format, Store, Events = ns.Prices, ns.Recipes, ns.Format, ns.Store, ns.Events

local ProfessionTags = {}
ns.ProfessionTags = ProfessionTags

local hooked = false

-- A calculator on current prices, rebuilt when prices change.
local calc
local function calculator()
	calc = calc or Prices.NewCalculator({ reagentRecipes = "known" })
	return calc
end

-- The tag for a recipe: its profit per craft, coloured, or "?" when a price
-- is missing; nil for recipes not in the data (or with tags off).
function ProfessionTags.Text(spell)
	if not (spell and Store.Setting("professionTags")) then return nil end
	local recipe = Recipes.Get(spell)
	if not recipe then return nil end
	local result = calculator():Evaluate(recipe)
	if not result.profit then return Format.Tone("muted", "?") end
	return Format.Tone(result.profit > 0 and "good" or result.profit < 0 and "bad" or nil,
		Format.Coins(Format.Money(result.profit)))
end

local function recipeOf(elementData)
	local data = elementData and elementData.GetData and elementData:GetData()
	local info = data and data.recipeInfo
	return info and info.recipeID
end

local TAG_INSET = 6   -- from the row's right edge
local GAP = 6         -- between the recipe's name (and its craftable count) and the tag

-- How far the row's name starts from the row's left edge.
local function labelOffset(row, label)
	local rowLeft, labelLeft = row:GetLeft(), label:GetLeft()
	if rowLeft and labelLeft then return labelLeft - rowLeft end
	local _, _, _, x = label:GetPoint(1)
	return type(x) == "number" and x or nil
end

-- The game sizes a recipe's name to the row, so a long one runs under the
-- tag: narrows it to end before the tag, and its craftable count ("[5]",
-- drawn after the name) too. The game cuts names that don't fit with "...".
local function makeRoom(row)
	local label, tagString = row.Label, row.ProfiteerTag
	if not (label and label.GetStringWidth and tagString and tagString:IsShown()) then return end
	local offset, rowWidth = labelOffset(row, label), row:GetWidth()
	if not (offset and rowWidth and rowWidth > 0) then return end
	local count = row.Count
	local countWidth = count and count:IsShown() and count.GetStringWidth and count:GetStringWidth() or 0
	local room = rowWidth - offset - countWidth - tagString:GetStringWidth() - TAG_INSET - GAP
	if label:GetStringWidth() > room then
		label:SetWordWrap(false)
		label:SetWidth(math.max(room, 1))
	end
end

-- Puts (or clears) the tag on one row of the recipe list.
local function tag(row, elementData)
	local text = ProfessionTags.Text(recipeOf(elementData))
	if not row.ProfiteerTag then
		if not text then return end
		row.ProfiteerTag = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
		row.ProfiteerTag:SetPoint("RIGHT", -TAG_INSET, 0)
		row.ProfiteerTag:SetJustifyH("RIGHT")
	end
	row.ProfiteerTag:SetText(text or "")
	row.ProfiteerTag:SetShown(text ~= nil)
	makeRoom(row)
end

local function scrollBox()
	local page = ProfessionsFrame and ProfessionsFrame.CraftingPage
	return page and page.RecipeList and page.RecipeList.ScrollBox
end

-- Redraws the tags on the rows showing.
function ProfessionTags.Refresh()
	calc = nil
	local box = scrollBox()
	if box and box.ForEachFrame then box:ForEachFrame(tag) end
end

-- Hooks the profession window, once it's loaded.
function ProfessionTags.Hook()
	local box = scrollBox()
	if hooked or not box then return false end
	local event = ScrollBoxListMixin and ScrollBoxListMixin.Event and ScrollBoxListMixin.Event.OnInitializedFrame
	if not (event and box.RegisterCallback) then return false end
	box:RegisterCallback(event, function(_, row, elementData) tag(row, elementData) end, ProfessionTags)
	hooked = true
	return true
end

-- /pf tags
function ProfessionTags.Toggle()
	local settings = Store.DB().settings
	settings.professionTags = not settings.professionTags
	ProfessionTags.Refresh()
	return settings.professionTags
end

Events.On("ADDON_LOADED", function(name)
	if name == "Blizzard_Professions" then ProfessionTags.Hook() end
end)
Events.On("PLAYER_LOGIN", function() ProfessionTags.Hook() end)   -- in case it loaded first
Events.On(Events.PRICES_UPDATED, ProfessionTags.Refresh)
-- Learning a recipe can make others cheaper to craft (reagents you can now make).
Events.On("NEW_RECIPE_LEARNED", ProfessionTags.Refresh)
