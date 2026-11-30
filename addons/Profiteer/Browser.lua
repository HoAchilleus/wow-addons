-- The profit browser: a window listing every recipe by profit, with filters
-- and a details panel. What it shows comes from List; this file only draws.
local _, ns = ...
local List, Prices, Format, AuctionatorSource = ns.List, ns.Prices, ns.Format, ns.AuctionatorSource

local Browser = {}
ns.Browser = Browser

local WIDTH, HEIGHT = 1010, 530
local LIST_WIDTH = 720
local ROW_HEIGHT, ROWS = 18, 20
local PAD = 12
local TABS_Y, HEADER_Y = -66, -92

-- The columns of each tab. On the cooldown tab, the profession (they're all
-- alchemy and Mooncloth) gives way to which cooldown a recipe shares, and
-- "Listed" to the cooldown.
local function columns(cooldowns)
	return {
		{ key = "name", title = "Item", width = 190, justify = "LEFT" },
		cooldowns and { key = "shared", title = "Shared with", width = 85, justify = "LEFT" }
			or { key = "profession", title = "Profession", width = 85, justify = "LEFT" },
		{ key = "profit", title = "Profit", width = 78, justify = "RIGHT" },
		{ key = "margin", title = "Margin", width = 52, justify = "RIGHT" },
		{ key = "cost", title = "Cost", width = 72, justify = "RIGHT" },
		{ key = "learn", title = "Recipe", width = 72, justify = "RIGHT" },
		{ key = "station", title = "Station", width = 90, justify = "LEFT", indent = 8 },
		cooldowns and { key = "cooldown", title = "Cooldown", width = 62, justify = "RIGHT" }
			or { key = "days", title = "Listed", width = 62, justify = "RIGHT" },
	}
end
local NUM_COLUMNS = 8
local TEXT_COLUMNS = { name = true, profession = true, shared = true, station = true }

local QUALITY_COLORS = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000" }
local SCOPE_TEXT = { seen = "Seen in game", known = "Known by any character", all = "All recipes" }

-- What the window is showing; kept between openings.
local state = {
	scope = "seen", character = nil, profession = nil, search = "", profitableOnly = false,
	cooldowns = false, sort = "profit", ascending = nil, offset = 0, selected = nil,
}
Browser.state = state

local frame, rows, headers, details, footer, buttons, tabs
local calc, list = nil, {}

local function colored(hex, text) return "|cff" .. hex .. text .. "|r" end
local function grey(text) return colored("808080", text) end

local function money(copper, signed)
	if copper == nil then return grey("-") end
	local text = Format.Money(copper)
	if not signed then return text end
	return colored(copper > 0 and "33dd33" or copper < 0 and "ee4444" or "ffffff", text)
end

local function cellText(row, key)
	if key == "name" then return colored(QUALITY_COLORS[row.quality] or "ffffff", row.name) end
	if key == "profession" then return row.profession end
	if key == "profit" then return money(row.profit, true) end
	if key == "margin" then return row.margin and Format.Percent(row.margin) or grey("-") end
	if key == "cost" then return money(row.cost) end
	if key == "learn" then return row.known and grey("known") or money(row.learn) end
	if key == "days" then return row.days > 0 and (row.days .. "/" .. List.SALES_SPAN) or grey("-") end
	if key == "cooldown" then return row.cooldown and Format.Duration(row.cooldown) or grey("-") end
	if key == "shared" then return row.shared and colored("ffd100", row.shared) or grey("-") end
	if key == "station" then return row.station or grey("-") end
end

local function shortName(characterKey)
	return (characterKey:gsub("%-[^%-]*$", ""))
end

---------------------------------------------------------------------------
-- Dropdowns
---------------------------------------------------------------------------

-- A dropdown whose entries come from `entries()`: a list of
-- { text, selected = function, choose = function }, or "divider".
-- If the game's dropdown template isn't there, a button that steps through
-- the entries instead (right-click goes back).
local function newDropdown(parent, width, entries)
	local ok, dropdown = pcall(CreateFrame, "DropdownButton", nil, parent, "WowStyle1DropdownTemplate")
	if ok and dropdown and type(dropdown.SetupMenu) == "function" then
		dropdown:SetSize(width, 22)
		dropdown:SetupMenu(function(_, root)
			for _, entry in ipairs(entries()) do
				if entry == "divider" then
					if root.CreateDivider then root:CreateDivider() end
				else
					root:CreateRadio(entry.text, entry.selected, entry.choose)
				end
			end
		end)
		dropdown.Update = dropdown.GenerateMenu
		return dropdown
	end

	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width, 22)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	local function choices()
		local found = {}
		for _, entry in ipairs(entries()) do
			if entry ~= "divider" then found[#found + 1] = entry end
		end
		return found
	end
	button:SetScript("OnClick", function(_, mouse)
		local options, current = choices(), 1
		for i, entry in ipairs(options) do
			if entry.selected() then current = i end
		end
		local step = mouse == "RightButton" and -1 or 1
		options[(current - 1 + step) % #options + 1].choose()
	end)
	function button.Update()
		for _, entry in ipairs(choices()) do
			if entry.selected() then button:SetText(entry.text) end
		end
	end
	return button
end

local function professionEntries()
	local ids = {}
	for id in pairs(ns.Data.Professions) do ids[#ids + 1] = id end
	table.sort(ids, function(a, b) return ns.Data.Professions[a] < ns.Data.Professions[b] end)
	local function set(id)
		return function()
			state.profession, state.offset = id, 0
			Browser.Refresh()
		end
	end
	local entries = {
		{ text = "All professions", selected = function() return state.profession == nil end, choose = set(nil) },
	}
	for _, id in ipairs(ids) do
		entries[#entries + 1] = {
			text = ns.Data.Professions[id], selected = function() return state.profession == id end, choose = set(id),
		}
	end
	return entries
end

-- Which recipes to show: seen, known, all, or one character's.
local function showEntries()
	local function set(scope, character)
		return function()
			state.scope, state.character, state.offset = scope, character, 0
			Browser.Refresh()
		end
	end
	local entries = {}
	for _, scope in ipairs({ "seen", "known", "all" }) do
		entries[#entries + 1] = {
			text = SCOPE_TEXT[scope],
			selected = function() return state.character == nil and state.scope == scope end,
			choose = set(scope, nil),
		}
	end
	local keys = {}
	for key, char in pairs(ProfiteerDB.characters) do
		if char.known and next(char.known) then keys[#keys + 1] = key end
	end
	table.sort(keys)
	if #keys > 0 then entries[#entries + 1] = "divider" end
	for _, key in ipairs(keys) do
		entries[#entries + 1] = {
			text = "Known by " .. shortName(key),
			selected = function() return state.character == key end,
			choose = set(state.scope, key),
		}
	end
	return entries
end

local function updateButtons()
	buttons.profession:Update()
	buttons.show:Update()
	buttons.profitable:SetText((state.profitableOnly and "[x]" or "[ ]") .. " Profitable only")
	for _, tab in ipairs(tabs) do
		local active = tab.cooldowns == state.cooldowns
		tab.label:SetText(active and colored("ffd100", tab.title) or grey(tab.title))
		tab.underline:SetShown(active)
	end
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function drawDetails()
	local row = state.selected
	details:SetText(row and table.concat(List.Details(row), "\n") or "Pick a recipe to see its costs.")
end

local function sortedAscending(key)
	if state.ascending ~= nil then return state.ascending end
	return TEXT_COLUMNS[key] or false
end

local function drawRows()
	local maxOffset = math.max(0, #list - ROWS)
	state.offset = math.max(0, math.min(state.offset, maxOffset))
	local cols = columns(state.cooldowns)
	for i, column in ipairs(cols) do
		local arrow = state.sort == column.key and (sortedAscending(column.key) and " ^" or " v") or ""
		headers[i].label:SetText(column.title .. arrow)
		headers[i].key = column.key
	end
	for i, button in ipairs(rows) do
		local row = list[state.offset + i]
		button.row = row
		if row then
			for c, column in ipairs(cols) do button.cells[c]:SetText(cellText(row, column.key)) end
			button.selected:SetShown(row == state.selected)
			button:Show()
		else
			button:Hide()
		end
	end
	local status
	if not AuctionatorSource.Available() then
		status = "Auctionator isn't loaded: no auction prices."
	elseif #list == 0 and state.scope == "seen" and not state.character then
		status = "No recipes seen in the game yet. Open your professions or a trainer, or show all recipes."
	else
		status = string.format("%d recipes", #list)
		if #list > ROWS then
			status = status .. string.format(", showing %d-%d (scroll for more)", state.offset + 1,
				math.min(#list, state.offset + ROWS))
		end
	end
	footer:SetText(status)
end

local function resort()
	List.Sort(list, state.sort, state.ascending)
	drawRows()
end

-- Rebuilds the rows from the filters; `reprice` also rereads every price.
function Browser.Refresh(reprice)
	if not frame then return end
	if reprice or not calc then
		calc = Prices.NewCalculator({ reagentRecipes = "seen" })
	end
	-- A sort on a column the tab doesn't have falls back to profit.
	local hasSort = false
	for _, column in ipairs(columns(state.cooldowns)) do
		if column.key == state.sort then hasSort = true end
	end
	if not hasSort then state.sort, state.ascending = "profit", nil end

	list = List.Rows(calc, state)
	if state.selected then
		local spell = state.selected.recipe.spell
		state.selected = nil
		for _, row in ipairs(list) do
			if row.recipe.spell == spell then state.selected = row end
		end
	end
	updateButtons()
	resort()
	drawDetails()
end

---------------------------------------------------------------------------
-- Building the window
---------------------------------------------------------------------------

local function newButton(parent, width, onClick)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width, 22)
	button:SetScript("OnClick", onClick)
	return button
end

local function text(parent, font, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
	fs:SetJustifyH(justify or "LEFT")
	fs:SetWordWrap(false)
	return fs
end

local function build()
	frame = CreateFrame("Frame", "ProfiteerBrowser", UIParent, "BackdropTemplate")
	frame:SetSize(WIDTH, HEIGHT)
	frame:SetPoint("CENTER")
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", frame.StopMovingOrSizing)
	frame:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	frame:SetBackdropColor(0.05, 0.05, 0.08, 0.95)
	frame:Hide()
	tinsert(UISpecialFrames, "ProfiteerBrowser")   -- Escape closes it

	local title = text(frame, "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", PAD, -PAD)
	title:SetText("Profiteer")
	local close = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	close:SetPoint("TOPRIGHT", -2, -2)

	-- Filters, left to right; Refresh is pinned to the right edge.
	buttons = {}
	local search = CreateFrame("EditBox", nil, frame, "InputBoxTemplate")
	search:SetSize(170, 20)
	search:SetPoint("TOPLEFT", PAD + 6, -38)
	search:SetAutoFocus(false)
	search:SetScript("OnTextChanged", function(box)
		state.search = box:GetText() or ""
		state.offset = 0
		Browser.Refresh()
	end)
	search:SetScript("OnEscapePressed", function(box) box:ClearFocus() end)
	buttons.search = search
	local searchHint = text(frame, "GameFontDisableSmall")
	searchHint:SetPoint("BOTTOMLEFT", search, "TOPLEFT", -4, 2)
	searchHint:SetText("Search")

	buttons.profession = newDropdown(frame, 170, professionEntries)
	buttons.profession:SetPoint("LEFT", search, "RIGHT", 12, 0)
	buttons.show = newDropdown(frame, 200, showEntries)
	buttons.show:SetPoint("LEFT", buttons.profession, "RIGHT", 8, 0)
	buttons.profitable = newButton(frame, 130, function()
		state.profitableOnly = not state.profitableOnly
		state.offset = 0
		Browser.Refresh()
	end)
	buttons.profitable:SetPoint("LEFT", buttons.show, "RIGHT", 8, 0)
	buttons.refresh = newButton(frame, 80, function() Browser.Refresh(true) end)
	buttons.refresh:SetPoint("TOPRIGHT", -PAD - 6, -37)
	buttons.refresh:SetText("Refresh")

	-- Tabs: crafts you can repeat, and crafts with a cooldown.
	tabs = {}
	local tabX = PAD
	for _, def in ipairs({ { title = "Crafts", cooldowns = false }, { title = "Cooldowns", cooldowns = true } }) do
		local tab = CreateFrame("Button", nil, frame)
		tab:SetSize(90, 20)
		tab:SetPoint("TOPLEFT", tabX, TABS_Y)
		tab.title, tab.cooldowns = def.title, def.cooldowns
		tab.label = text(tab, "GameFontNormal", "CENTER")
		tab.label:SetAllPoints()
		tab.underline = tab:CreateTexture(nil, "ARTWORK")
		tab.underline:SetHeight(2)
		tab.underline:SetPoint("BOTTOMLEFT")
		tab.underline:SetPoint("BOTTOMRIGHT")
		tab.underline:SetColorTexture(1, 0.82, 0, 0.8)
		tab:SetScript("OnClick", function()
			state.cooldowns, state.offset, state.selected = def.cooldowns, 0, nil
			Browser.Refresh()
		end)
		tabs[#tabs + 1] = tab
		tabX = tabX + 96
	end

	-- Column headers: click to sort, again to reverse.
	headers = {}
	local x = PAD
	for i, column in ipairs(columns(false)) do
		local header = CreateFrame("Button", nil, frame)
		header:SetSize(column.width, ROW_HEIGHT)
		header:SetPoint("TOPLEFT", x, HEADER_Y)
		header.label = text(header, "GameFontNormalSmall", column.justify)
		header.label:SetPoint("LEFT", column.indent or 0, 0)
		header.label:SetPoint("RIGHT")
		header:SetScript("OnClick", function(self)
			if state.sort == self.key then
				state.ascending = not sortedAscending(self.key)
			else
				state.sort, state.ascending = self.key, nil
			end
			resort()
		end)
		headers[i] = header
		x = x + column.width + 2
	end

	-- Rows
	local listArea = CreateFrame("Frame", nil, frame)
	listArea:SetPoint("TOPLEFT", PAD, HEADER_Y - ROW_HEIGHT)
	listArea:SetSize(LIST_WIDTH, ROW_HEIGHT * ROWS)
	local function scroll(_, delta)
		state.offset = state.offset - delta * 3
		drawRows()
	end
	listArea:EnableMouseWheel(true)
	listArea:SetScript("OnMouseWheel", scroll)
	rows = {}
	for i = 1, ROWS do
		local button = CreateFrame("Button", nil, listArea)
		button:SetSize(LIST_WIDTH, ROW_HEIGHT)
		button:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
		button:EnableMouseWheel(true)
		button:SetScript("OnMouseWheel", scroll)
		local highlight = button:CreateTexture(nil, "HIGHLIGHT")
		highlight:SetAllPoints()
		highlight:SetColorTexture(1, 1, 1, 0.08)
		button.selected = button:CreateTexture(nil, "BACKGROUND")
		button.selected:SetAllPoints()
		button.selected:SetColorTexture(0.2, 0.6, 1, 0.25)
		button.cells = {}
		local cx = 0
		for c, column in ipairs(columns(false)) do
			local cell = text(button, "GameFontHighlightSmall", column.justify)
			cell:SetPoint("LEFT", cx + (column.indent or 0), 0)
			cell:SetWidth(column.width - (column.indent or 0))
			button.cells[c] = cell
			cx = cx + column.width + 2
		end
		assert(#button.cells == NUM_COLUMNS)
		button:SetScript("OnClick", function(self)
			state.selected = self.row
			drawRows()
			drawDetails()
		end)
		button:SetScript("OnEnter", function(self)
			if self.row and GameTooltip and GameTooltip.SetItemByID then
				GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
				GameTooltip:SetItemByID(self.row.recipe.item)
				GameTooltip:Show()
			end
		end)
		button:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		rows[i] = button
	end

	-- Details
	details = frame:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
	details:SetPoint("TOPLEFT", PAD + LIST_WIDTH + PAD, HEADER_Y)
	details:SetPoint("BOTTOMRIGHT", -PAD, PAD + 20)
	details:SetJustifyH("LEFT")
	details:SetJustifyV("TOP")
	details:SetWordWrap(true)

	footer = text(frame, "GameFontDisableSmall")
	footer:SetPoint("BOTTOMLEFT", PAD, PAD)

	frame:SetScript("OnShow", function() Browser.Refresh(true) end)
end

function Browser.Show()
	if not frame then build() end
	frame:Show()
end

function Browser.Toggle()
	if frame and frame:IsShown() then
		frame:Hide()
	else
		Browser.Show()
	end
end

function Browser.IsShown() return frame ~= nil and frame:IsShown() end

-- New prices or recipes: redraw if the window is open.
function Browser.DataChanged()
	if Browser.IsShown() then Browser.Refresh(true) end
end

-- For tests: the window's parts.
function Browser._Parts()
	return {
		frame = frame, rows = rows, headers = headers, details = details, footer = footer,
		buttons = buttons, tabs = tabs,
	}
end

-- The addon compartment (the menu by the minimap) calls this, as named in the .toc.
function Profiteer_OnAddonCompartmentClick()
	Browser.Toggle()
end
