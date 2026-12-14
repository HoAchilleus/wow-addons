-- The profit browser window: tabs for crafts, cooldown crafts and the
-- ledger, a filter bar, a sortable table and a details panel. What it shows
-- comes from Views/; how cells read from Columns; this file lays it out and
-- remembers what you were looking at, and where you left the window.
local _, ns = ...
local RecipeList, LedgerView, Prices, Columns, Widgets, DetailsPanel, AuctionatorSource, Store, Events, Sheet =
	ns.RecipeList, ns.LedgerView, ns.Prices, ns.Columns, ns.Widgets, ns.DetailsPanel, ns.AuctionatorSource,
	ns.Store, ns.Events, ns.Sheet
local Graph, Chart, FlipList, Flipping = ns.Graph, ns.Chart, ns.FlipList, ns.Flipping
local Glossary = ns.Glossary

local Browser = {}
ns.Browser = Browser

local WIDTH, HEIGHT = 1010, 530
local LIST_WIDTH = 720
local ROW_HEIGHT, ROWS = 18, 20
local PAD = 12
local TABS_Y, HEADER_Y = -66, -92
local SCROLL_STEP = 3

local TABS = {
	{ key = "crafts", title = "Crafts" },
	{ key = "cooldowns", title = "Cooldowns" },
	{ key = "ledger", title = "Ledger" },
	{ key = "graph", title = "Graph" },
	{ key = "flips", title = "Flips" },
}
local SCOPE_TEXT = { seen = "Seen in game", known = "Known by any character", all = "All recipes" }

-- What the window shows. The keys in SAVED are kept between sessions; the
-- rest (scroll position, the picked row, the search) start afresh.
local state = {
	tab = "crafts", scope = "seen", character = nil, profession = nil, profitableOnly = false,
	period = "7", view = "events", items = "all", soldOnly = false, sort = "profit", ascending = nil,
	series = "profit", graphPeriod = "30", flipMinProfit = "any", flipBudget = "any",
	search = "", offset = 0, selected = nil, cooldowns = false,
}
Browser.state = state
local SAVED = { "tab", "scope", "character", "profession", "profitableOnly", "period", "view", "items",
	"soldOnly", "sort", "ascending", "series", "graphPeriod", "flipMinProfit", "flipBudget" }

local frame, closeButton, patchNote, rows, headers, details, footer, buttons, tabs, tableArea, chart
local calc, list = nil, {}

local function load()
	local saved = Store.BrowserSettings()
	for _, key in ipairs(SAVED) do
		if saved[key] ~= nil then state[key] = saved[key] end
	end
end

local function save()
	local saved = Store.BrowserSettings()
	for _, key in ipairs(SAVED) do saved[key] = state[key] end
end

local function savePosition()
	local point, _, relativePoint, x, y = frame:GetPoint(1)
	Store.BrowserSettings().position = { point, relativePoint, x, y }
end

-- Which column set is showing: the tab's, or on the Ledger tab, the view's.
local function currentView()
	return state.tab == "ledger" and state.view or state.tab
end

local function sortedAscending(key)
	if state.ascending ~= nil then return state.ascending end
	return Columns.TEXT[key] or false
end

local function shortName(characterKey)
	return (characterKey:gsub("%-[^%-]*$", ""))
end

---------------------------------------------------------------------------
-- Filter entries
---------------------------------------------------------------------------

local function changed()
	state.offset, state.selected = 0, nil
	Browser.Refresh()
end

local function professionEntries()
	local ids = {}
	for id in pairs(ns.Data.Professions) do ids[#ids + 1] = id end
	table.sort(ids, function(a, b) return ns.Data.Professions[a] < ns.Data.Professions[b] end)
	local function pick(id)
		return function()
			state.profession = id
			changed()
		end
	end
	local entries = {
		{ text = "All professions", selected = function() return state.profession == nil end, choose = pick(nil) },
	}
	for _, id in ipairs(ids) do
		entries[#entries + 1] = {
			text = ns.Data.Professions[id], selected = function() return state.profession == id end, choose = pick(id),
		}
	end
	return entries
end

-- Which recipes to show: seen, known, all, or one character's.
local function showEntries()
	local function pick(scope, character)
		return function()
			state.scope, state.character = scope, character
			changed()
		end
	end
	local entries = {}
	for _, scope in ipairs({ "seen", "known", "all" }) do
		entries[#entries + 1] = {
			text = SCOPE_TEXT[scope],
			selected = function() return state.character == nil and state.scope == scope end,
			choose = pick(scope, nil),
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
			choose = pick(state.scope, key),
		}
	end
	return entries
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------

local function updateControls()
	local ledger, graph, flips = state.tab == "ledger", state.tab == "graph", state.tab == "flips"
	local recipes = not ledger and not graph and not flips
	for _, name in ipairs({ "profession", "show", "profitable" }) do buttons[name]:SetShown(recipes) end
	for _, name in ipairs({ "period", "view" }) do buttons[name]:SetShown(ledger) end
	for _, name in ipairs({ "series", "graphPeriod" }) do buttons[name]:SetShown(graph) end
	for _, name in ipairs({ "flipMinProfit", "flipBudget", "sendFlips" }) do buttons[name]:SetShown(flips) end
	buttons.search:SetShown(not graph)
	-- The item filters apply to items; Sold only to items and recipes.
	buttons.items:SetShown(ledger and (state.view == "events" or state.view == "items"))
	buttons.soldOnly:SetShown(ledger and (state.view == "events" or state.view == "items" or state.view == "recipes"))
	-- A session in the world picked: count it as the other.
	local session = ledger and state.view == "sessions" and state.selected and state.selected.session
	local world = session and ns.Sessions.IsWorld(session)
	buttons.relabel:SetShown(world and true or false)
	if world then
		buttons.relabel:SetText(ns.Sessions.Kind(session) == "questing" and "Count as farming" or "Count as questing")
	end
	for _, name in ipairs({ "profession", "show", "profitable", "period", "view", "items", "soldOnly", "series",
		"graphPeriod", "flipMinProfit", "flipBudget" }) do
		buttons[name]:Update()
	end
	for _, tab in ipairs(tabs) do
		local active = tab.key == state.tab
		tab.label:SetText(ns.Format.Tone(active and "gold" or "muted", tab.title))
		tab.underline:SetShown(active)
	end
end

local function drawDetails()
	details.view = currentView()
	local row = state.selected
	if state.tab == "ledger" then
		details:Show(row and LedgerView.Details(row, state) or LedgerView.Summary(state))
	elseif state.tab == "flips" then
		details:Show(row and FlipList.Details(row) or Sheet.New("Pick a deal"):Subtitle(
			"Items listed well under their normal price: buy now, sell later."))
	elseif row then
		details:Show(RecipeList.Details(row))
	else
		details:Show(Sheet.New("Pick a recipe"):Subtitle("Its costs, sale and where it's made show here."))
	end
end

-- Puts the headers and every row's cells where this view's columns go.
local function layoutColumns(cols)
	local x = 0
	for i = 1, Columns.MAX do
		local col, header = cols[i], headers[i]
		header:SetShown(col ~= nil)
		if col then
			header:ClearAllPoints()
			header:SetPoint("TOPLEFT", PAD + x, HEADER_Y)
			header:SetSize(col.width, ROW_HEIGHT)
			header.label:ClearAllPoints()
			header.label:SetPoint("LEFT", col.indent or 0, 0)
			header.label:SetPoint("RIGHT")
			header.label:SetJustifyH(col.justify)
			local arrow = state.sort == col.key and (sortedAscending(col.key) and " ^" or " v") or ""
			header.label:SetText(col.title .. arrow)
			header.key = col.key
			header.tipTitle, header.tip = col.title, Glossary.Explain(col.title, currentView())
		end
		for _, button in ipairs(rows) do
			local cell = button.cells[i]
			cell:SetShown(col ~= nil)
			if col then
				cell:ClearAllPoints()
				cell:SetPoint("LEFT", x + (col.indent or 0), 0)
				cell:SetWidth(col.width - (col.indent or 0))
				cell:SetJustifyH(col.justify)
			end
		end
		if col then x = x + col.width + 2 end
	end
end

local function footerText()
	if state.tab == "flips" then
		local done, total = Flipping.Progress()
		if done then return string.format("Looking for deals: %d of %d items...", done, total) end
		if not AuctionatorSource.Available() then return "Auctionator isn't loaded: no auction prices." end
	end
	local noun = state.tab == "flips" and "deals" or state.tab ~= "ledger" and "recipes"
		or ({ events = "transactions", items = "items", recipes = "recipes", gold = "sources", hours = "hours",
		sessions = "runs and sessions", activities = "activities" })[state.view]
	if state.tab ~= "ledger" and state.tab ~= "flips" then
		if not AuctionatorSource.Available() then return "Auctionator isn't loaded: no auction prices." end
		if #list == 0 and state.scope == "seen" and not state.character then
			return "No recipes seen in the game yet. Open your professions or a trainer, or show all recipes."
		end
	end
	if state.tab == "ledger" and state.view == "hours" and #list == 0 then
		return "No sale times yet: each AH sale's time is read from its mail as you collect it."
	end
	local text = string.format("%d %s", #list, noun)
	if #list > ROWS then
		text = text .. string.format(", showing %d-%d (scroll for more)", state.offset + 1,
			math.min(#list, state.offset + ROWS))
	end
	return text
end

local function drawRows()
	state.offset = math.max(0, math.min(state.offset, #list - ROWS))
	local cols = Columns.VIEWS[currentView()]
	layoutColumns(cols)
	for i, button in ipairs(rows) do
		local row = list[state.offset + i]
		button.row = row
		if row then
			for c, col in ipairs(cols) do button.cells[c]:SetText(ns.Format.Coins(Columns.Cell(row, col.key))) end
			button.selected:SetShown(row == state.selected)
			button:Show()
		else
			button:Hide()
		end
	end
	footer:SetText(footerText())
end

local function resort()
	RecipeList.Sort(list, state.sort, sortedAscending(state.sort))
	drawRows()
end

-- Two rows for the same thing (a recipe, a transaction, a source of gold, or an item).
local function same(a, b)
	if a.event or b.event then return a.event == b.event end
	if a.hour or b.hour then return a.hour == b.hour end
	if a.source or b.source then return a.source == b.source end
	if a.session or b.session then return a.session == b.session end
	if a.activity or b.activity then return a.activity == b.activity end
	if a.recipe or b.recipe then return a.recipe ~= nil and b.recipe ~= nil and a.recipe.spell == b.recipe.spell end
	return a.item == b.item
end

-- The item a row is about, or nil.
local function itemOf(row)
	local item = row.recipe and row.recipe.item or row.event and row.event.item or row.item
	if item == ns.Ledger.UNKNOWN then return nil end
	return item
end

local VIEWS = { events = LedgerView.Events, items = LedgerView.Items, recipes = LedgerView.Recipes,
	gold = LedgerView.GoldSources, hours = LedgerView.Hours, sessions = ns.SessionView.Rows,
	activities = ns.SessionView.Activities }

-- The Graph tab: the chart in place of the table, and its summary.
local function drawGraph()
	local series = Graph.Series(state.series, state.graphPeriod)
	chart:Draw(series)
	details.view = "graph"
	details:Show(Graph.Summary(series, state.graphPeriod))
	footer:SetText(string.format("%s, %d days. Hover a bar for its day.", series.text, #series.days))
end

-- Shows the table or, on the Graph tab, the chart.
local function showTableOrChart()
	local graph = state.tab == "graph"
	tableArea:SetShown(not graph)
	for _, header in ipairs(headers) do
		if graph then header:Hide() end
	end
	chart.frame:SetShown(graph)
	return graph
end

-- Rebuilds the rows from the filters; `reprice` also rereads every price.
function Browser.Refresh(reprice)
	if not frame then return end
	patchNote:SetText(ns.MarketTiming.PatchNote() or "")
	if showTableOrChart() then
		save()
		updateControls()
		drawGraph()
		return
	end
	if reprice or not calc then calc = Prices.NewCalculator({ reagentRecipes = "seen" }) end
	if not Columns.Has(currentView(), state.sort) then
		state.sort, state.ascending = Columns.DEFAULT_SORT[currentView()], nil
	end
	if state.tab == "ledger" then
		list = VIEWS[state.view](state)
	elseif state.tab == "flips" then
		list = FlipList.Rows({ minProfit = state.flipMinProfit, budget = state.flipBudget, search = state.search }) or {}
	else
		state.cooldowns = state.tab == "cooldowns"
		list = RecipeList.Rows(calc, state)
	end
	-- Keep the picked row picked, if it's still there.
	local picked = state.selected
	state.selected = nil
	if picked then
		for _, row in ipairs(list) do
			if same(picked, row) then state.selected = row end
		end
	end
	save()
	updateControls()
	resort()
	drawDetails()
end

---------------------------------------------------------------------------
-- Building the window
---------------------------------------------------------------------------

local function buildFrame()
	frame = CreateFrame("Frame", "ProfiteerBrowser", UIParent, "BackdropTemplate")
	frame:SetSize(WIDTH, HEIGHT)
	local position = Store.BrowserSettings().position
	if position then
		frame:SetPoint(position[1], UIParent, position[2], position[3], position[4])
	else
		frame:SetPoint("CENTER")
	end
	frame:SetFrameStrata("HIGH")
	frame:SetToplevel(true)
	frame:SetMovable(true)
	frame:SetClampedToScreen(true)
	frame:EnableMouse(true)
	frame:RegisterForDrag("LeftButton")
	frame:SetScript("OnDragStart", frame.StartMoving)
	frame:SetScript("OnDragStop", function(self)
		self:StopMovingOrSizing()
		savePosition()
	end)
	frame:SetBackdrop({
		bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
		edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
		tile = true, tileSize = 16, edgeSize = 16,
		insets = { left = 4, right = 4, top = 4, bottom = 4 },
	})
	frame:SetBackdropColor(0.05, 0.05, 0.08, 0.95)
	frame:Hide()
	tinsert(UISpecialFrames, "ProfiteerBrowser")   -- Escape closes it

	local title = Widgets.Text(frame, "GameFontNormalLarge")
	title:SetPoint("TOPLEFT", PAD, -PAD)
	title:SetText("Profiteer")
	-- A patch coming up, or prices settling after one.
	patchNote = Widgets.Text(frame, "GameFontNormal")
	patchNote:SetPoint("LEFT", title, "RIGHT", 16, 0)
	-- The standard close button closes through HideUIPanel, which the game
	-- blocks for addons in combat; hiding the window directly always works.
	closeButton = CreateFrame("Button", nil, frame, "UIPanelCloseButton")
	closeButton:SetPoint("TOPRIGHT", -2, -2)
	closeButton:SetScript("OnClick", function() frame:Hide() end)
end

local function buildFilters()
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
	local hint = Widgets.Text(frame, "GameFontDisableSmall")
	hint:SetPoint("BOTTOMLEFT", search, "TOPLEFT", -4, 2)
	hint:SetText("Search")

	-- Crafts and Cooldowns
	buttons.profession = Widgets.Dropdown(frame, 170, professionEntries)
	buttons.profession:SetPoint("LEFT", search, "RIGHT", 12, 0)
	buttons.show = Widgets.Dropdown(frame, 200, showEntries)
	buttons.show:SetPoint("LEFT", buttons.profession, "RIGHT", 8, 0)
	buttons.profitable = Widgets.Toggle(frame, 130, "Profitable only",
		function() return state.profitableOnly end,
		function(on)
			state.profitableOnly = on
			changed()
		end)
	buttons.profitable:SetPoint("LEFT", buttons.show, "RIGHT", 8, 0)

	-- Ledger, in the same place
	buttons.period = Widgets.Dropdown(frame, 140, Widgets.Choices(LedgerView.PERIODS, state, "period", changed))
	buttons.period:SetPoint("LEFT", search, "RIGHT", 12, 0)
	buttons.view = Widgets.Dropdown(frame, 130, Widgets.Choices(LedgerView.VIEWS, state, "view", function(key)
		state.sort, state.ascending = Columns.DEFAULT_SORT[key], nil
		changed()
	end))
	buttons.view:SetPoint("LEFT", buttons.period, "RIGHT", 8, 0)
	buttons.items = Widgets.Dropdown(frame, 170, Widgets.Choices(LedgerView.ITEMS, state, "items", changed))
	buttons.items:SetPoint("LEFT", buttons.view, "RIGHT", 8, 0)
	buttons.soldOnly = Widgets.Toggle(frame, 105, "Sold only",
		function() return state.soldOnly end,
		function(on)
			state.soldOnly = on
			changed()
		end)
	buttons.soldOnly:SetPoint("LEFT", buttons.items, "RIGHT", 8, 0)
	buttons.relabel = Widgets.Button(frame, 150, nil, function()
		local session = state.selected and state.selected.session
		if not (session and ns.Sessions.IsWorld(session)) then return end
		local other = ns.Sessions.Kind(session) == "questing" and "farming" or "questing"
		session.label = other ~= session.kind and other or nil
		Browser.Refresh()
	end)
	buttons.relabel:SetPoint("LEFT", buttons.view, "RIGHT", 8, 0)

	-- Flips, in the same place
	buttons.flipMinProfit = Widgets.Dropdown(frame, 130, Widgets.Choices(FlipList.MIN_PROFITS, state, "flipMinProfit",
		changed))
	buttons.flipMinProfit:SetPoint("LEFT", search, "RIGHT", 12, 0)
	buttons.flipBudget = Widgets.Dropdown(frame, 120, Widgets.Choices(FlipList.BUDGETS, state, "flipBudget", changed))
	buttons.flipBudget:SetPoint("LEFT", buttons.flipMinProfit, "RIGHT", 8, 0)
	buttons.sendFlips = Widgets.Button(frame, 160, "Send to Auctionator", function()
		local sent = Flipping.SendToAuctionator(list)
		print("|cff33cc99Profiteer|r: " .. (sent and string.format(
			"%d deals sent to Auctionator's shopping list \"%s\", each with its buy-up-to price.", sent,
			Flipping.SHOPPING_LIST) or "Auctionator isn't loaded."))
	end)
	buttons.sendFlips:SetPoint("LEFT", buttons.flipBudget, "RIGHT", 8, 0)

	-- Graph, in the same place
	buttons.series = Widgets.Dropdown(frame, 200, Widgets.Choices(Graph.SERIES, state, "series", changed))
	buttons.series:SetPoint("LEFT", search, "RIGHT", 12, 0)
	buttons.graphPeriod = Widgets.Dropdown(frame, 140, Widgets.Choices(Graph.PERIODS, state, "graphPeriod", changed))
	buttons.graphPeriod:SetPoint("LEFT", buttons.series, "RIGHT", 8, 0)

	buttons.refresh = Widgets.Button(frame, 80, "Refresh", function() Browser.Refresh(true) end)
	buttons.refresh:SetPoint("TOPRIGHT", -PAD - 6, -37)
end

local function buildTabs()
	tabs = {}
	for i, def in ipairs(TABS) do
		local tab = CreateFrame("Button", nil, frame)
		tab:SetSize(90, 20)
		tab:SetPoint("TOPLEFT", PAD + (i - 1) * 96, TABS_Y)
		tab.key, tab.title = def.key, def.title
		tab.label = Widgets.Text(tab, "GameFontNormal", "CENTER")
		tab.label:SetAllPoints()
		tab.underline = tab:CreateTexture(nil, "ARTWORK")
		tab.underline:SetHeight(2)
		tab.underline:SetPoint("BOTTOMLEFT")
		tab.underline:SetPoint("BOTTOMRIGHT")
		tab.underline:SetColorTexture(1, 0.82, 0, 0.8)
		tab:SetScript("OnClick", function()
			if state.tab == def.key then return end
			state.tab = def.key
			state.sort, state.ascending = Columns.DEFAULT_SORT[currentView()], nil
			changed()
		end)
		tabs[i] = tab
	end
end

local function buildTable()
	headers = {}
	for i = 1, Columns.MAX do
		local header = CreateFrame("Button", nil, frame)
		header.label = Widgets.Text(header, "GameFontNormalSmall")
		header:SetScript("OnClick", function(self)
			if state.sort == self.key then
				state.ascending = not sortedAscending(self.key)
			else
				state.sort, state.ascending = self.key, nil
			end
			save()
			resort()
		end)
		Widgets.Explain(header)
		headers[i] = header
	end

	local area = CreateFrame("Frame", nil, frame)
	tableArea = area
	area:SetPoint("TOPLEFT", PAD, HEADER_Y - ROW_HEIGHT)
	area:SetSize(LIST_WIDTH, ROW_HEIGHT * ROWS)
	local function scroll(_, delta)
		state.offset = state.offset - delta * SCROLL_STEP
		drawRows()
	end
	area:EnableMouseWheel(true)
	area:SetScript("OnMouseWheel", scroll)

	rows = {}
	for i = 1, ROWS do
		local button = CreateFrame("Button", nil, area)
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
		for c = 1, Columns.MAX do button.cells[c] = Widgets.Text(button) end
		button:SetScript("OnClick", function(self)
			if ns.ItemLink.Wanted() then
				local item = itemOf(self.row)
				if item then ns.ItemLink.Insert(item, self.row.name) end
				return
			end
			state.selected = self.row
			updateControls()
			drawRows()
			drawDetails()
		end)
		button:SetScript("OnEnter", function(self)
			local row = self.row
			if not (row and GameTooltip and GameTooltip.SetItemByID) then return end
			local item = itemOf(row)
			if not item then return end
			GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
			GameTooltip:SetItemByID(item)
			GameTooltip:Show()
		end)
		button:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
		rows[i] = button
	end

	chart = Chart.Create(frame, PAD, HEADER_Y, LIST_WIDTH, ROW_HEIGHT * (ROWS + 1))
	chart.frame:Hide()
	details = DetailsPanel.Create(frame, PAD + LIST_WIDTH + PAD + 4, HEADER_Y, -PAD, PAD + 20)
	footer = Widgets.Text(frame, "GameFontDisableSmall")
	footer:SetPoint("BOTTOMLEFT", PAD, PAD)
end

local function build()
	load()
	buildFrame()
	buildFilters()
	buildTabs()
	buildTable()
	frame:SetScript("OnShow", function() Browser.Refresh(true) end)
end

---------------------------------------------------------------------------
-- Opening and closing
---------------------------------------------------------------------------

function Browser.Show()
	if not frame then build() end
	frame:Show()
end

function Browser.Hide()
	if frame then frame:Hide() end
end

function Browser.Toggle()
	if Browser.IsShown() then Browser.Hide() else Browser.Show() end
end

function Browser.IsShown() return frame ~= nil and frame:IsShown() end

-- New prices: reprice everything. A new trade: redraw the ledger if it's showing.
Events.On(Events.PRICES_UPDATED, function()
	if Browser.IsShown() then Browser.Refresh(true) end
end)
Events.On(Events.LEDGER_UPDATED, function()
	if Browser.IsShown() and (state.tab == "ledger" or state.tab == "graph") then Browser.Refresh() end
end)
-- Gold changed: redraw the graph and gold by source.
Events.On(Events.MONEY_UPDATED, function()
	if Browser.IsShown() and (state.tab == "graph" or (state.tab == "ledger" and state.view == "gold")) then
		Browser.Refresh()
	end
end)
-- The deals worked out afresh: redraw the Flips tab.
Events.On(Events.DEALS_UPDATED, function()
	if Browser.IsShown() and state.tab == "flips" then Browser.Refresh() end
end)

-- For tests: the window's parts.
function Browser._Parts()
	return {
		frame = frame, close = closeButton, patchNote = patchNote, rows = rows, headers = headers,
		details = details, footer = footer,
		chart = chart,
		buttons = buttons, tabs = tabs,
	}
end

-- The addon compartment (the menu by the minimap) calls this, as named in the .toc.
function Profiteer_OnAddonCompartmentClick()
	Browser.Toggle()
end
