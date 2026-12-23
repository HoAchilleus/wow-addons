-- The two-column panel: frame pools, layout and refreshing.
local _, ns = ...
local C, Layout, Stats = ns.Config, ns.Layout, ns.Stats

local Panel = {}
ns.Panel = Panel

local frame            -- our panel
local columns = {}     -- the two column frames
local rowPool, headerPool = {}, {}
local usedRows, usedHeaders = 0, 0
local gearPool, gearCount = {}, 0   -- rows showing what other addons say about your gear
local laidOut          -- { blocks, avail }: what the current layout was made from

function Panel.Frame()
	return frame
end

---------------------------------------------------------------------------
-- Frame pools
---------------------------------------------------------------------------

local function acquireRow()
	usedRows = usedRows + 1
	local row = rowPool[usedRows]
	if not row then
		row = CreateFrame("Frame", nil, frame, "CharacterStatFrameTemplate")
		row:SetSize(C.COLUMN_WIDTH - 10, C.ROW_HEIGHT)
		rowPool[usedRows] = row
	end
	-- Clear anything a previous stat left behind.
	row.tooltip, row.tooltip2, row.tooltip3 = nil, nil, nil
	row.onEnterFunc, row.UpdateTooltip, row.numericValue = nil, nil, nil
	row.statDef, row.resDef = nil, nil
	row.Label:SetText("")
	row.Value:SetText("")
	row:ClearAllPoints()
	row:Show()
	return row
end

local function acquireHeader(text)
	usedHeaders = usedHeaders + 1
	local header = headerPool[usedHeaders]
	if not header then
		header = CreateFrame("Frame", nil, frame, "CharacterStatFrameCategoryTemplate")
		header:SetSize(C.COLUMN_WIDTH, C.HEADER_HEIGHT)
		headerPool[usedHeaders] = header
	end
	header.Title:SetText(text or "")
	header:ClearAllPoints()
	header:Show()
	return header
end

local function releaseAll()
	for _, f in ipairs(rowPool) do f:Hide() end
	for _, f in ipairs(headerPool) do f:Hide() end
	usedRows, usedHeaders = 0, 0
end

local function usedRowList()
	local rows = {}
	for i = 1, usedRows do rows[i] = rowPool[i] end
	return rows
end

---------------------------------------------------------------------------
-- Layout
---------------------------------------------------------------------------

local function pixelsPerUnit(region)
	local _, physicalHeight = GetPhysicalScreenSize()
	return Layout.PixelsPerUnit(region:GetEffectiveScale(), physicalHeight)
end

local function layoutColumn(column, blocks, first, last, rowHeight)
	local ppu = pixelsPerUnit(column)
	local rowH = Layout.Snap(rowHeight, ppu)
	local headerH = Layout.Snap(C.HEADER_HEIGHT, ppu)
	local gap = Layout.Snap(C.BLOCK_GAP, ppu)
	local y = 0
	for i = first, last do
		local block = blocks[i]
		local header = acquireHeader(block.title)
		header:SetHeight(headerH)
		header:SetPoint("TOP", column, "TOP", 0, -y)
		y = y + headerH
		for n, row in ipairs(block.rows) do
			row:SetHeight(rowH)
			row:ClearAllPoints()
			row:SetPoint("TOP", column, "TOP", 0, -y)
			row.Background:SetHeight(rowH)   -- the stripe grows with the row
			row.Background:SetShown(n % 2 == 0)
			y = y + rowH
		end
		y = y + gap
	end
end

local function inCombat()
	return InCombatLockdown() or UnitAffectingCombat("player")
end

local function availableHeight()
	return (frame:GetHeight() or 0) - C.PADDING - C.BOTTOM_MARGIN
end

-- Positions the rows already in blocks. Only moves our own frames, so it's
-- safe in combat too.
local function layout(statBlocks)
	local blocks = {}
	if gearCount > 0 then
		blocks[1] = { title = C.GEAR_TITLE, rows = {} }
		for i = 1, gearCount do blocks[1].rows[i] = gearPool[i] end
	end
	for _, block in ipairs(statBlocks) do blocks[#blocks + 1] = block end

	for _, header in ipairs(headerPool) do header:Hide() end
	usedHeaders = 0
	local rowCounts = {}
	for i, block in ipairs(blocks) do rowCounts[i] = #block.rows end
	local split = Layout.ChooseSplit(rowCounts)
	local avail = availableHeight()
	local rowHeight = Layout.ChooseRowHeight(rowCounts, split, avail)
	layoutColumn(columns[1], blocks, 1, split, rowHeight)
	layoutColumn(columns[2], blocks, split + 1, #blocks, rowHeight)
	laidOut = { blocks = statBlocks, avail = avail }
end

-- Rebuilds every row from the game's current stats.
local function rebuild()
	releaseAll()
	laidOut = nil
	local ok, blocks = pcall(Stats.Collect, acquireRow)
	if not ok then return end   -- leave it empty rather than throw errors at the player
	layout(blocks)
end

-- Out of combat, the rows are rebuilt even while the character window is
-- closed, so they're ready if it's first opened in combat, when the game
-- hides most stats from addons. In combat, rows are only updated in place,
-- keeping their last value wherever the game won't give a new one.
function Panel.Refresh()
	if not frame or not frame:IsShown() then return end   -- turned off with /tcs
	if not inCombat() then
		rebuild()
	elseif usedRows == 0 then
		if frame:IsVisible() then rebuild() end   -- nothing to keep: show what we can
	elseif frame:IsVisible() then
		Stats.UpdateInPlace(usedRowList())
		-- Rows built while the window was closed may have been sized for a
		-- pane that wasn't laid out yet.
		if laidOut and availableHeight() ~= laidOut.avail then layout(laidOut.blocks) end
	end
end

-- Takes a last reading as combat starts, keeping the old value of anything
-- the game already hides.
function Panel.Snapshot()
	if not frame or not frame:IsShown() then return end
	if usedRows > 0 then
		Stats.UpdateInPlace(usedRowList())
	else
		Panel.Refresh()
	end
end

-- Several events can arrive at once (gear swap, buffs): refresh once.
local pending = false
function Panel.RefreshSoon()
	if pending then return end
	pending = true
	C_Timer.After(0.1, function()
		pending = false
		Panel.Refresh()
	end)
end

---------------------------------------------------------------------------
-- Rows from other addons
---------------------------------------------------------------------------

-- The tooltip is the other addon's own, plus anything we had to leave out.
local function onGearEnter(row)
	local owner = row.line.owner
	if not owner then return end
	owner:GetScript("OnEnter")(owner)
	local tooltip = _G.GameTooltip
	if row.hiddenNote and tooltip then
		tooltip:AddLine(row.hiddenNote, 1, 1, 1)
		tooltip:Show()   -- resizes it to fit the new line
	end
end

local function onGearLeave(row)
	local owner = row.line.owner
	local onLeave = owner and owner:GetScript("OnLeave")
	if onLeave then onLeave(owner) end
end

local function fillGearRow(row, line)
	row.line = line
	row.Label:SetText(line.label:find(":$") and line.label or line.label .. ":")
	row.Value:SetText(line.note and line.value .. " " .. line.note or line.value)
	row.Value:SetTextColor(line.color[1], line.color[2], line.color[3])
	row.hiddenNote = nil
	local room = C.COLUMN_WIDTH - 10 - C.LABEL_GAP
	if line.note and row.Label:GetStringWidth() + row.Value:GetStringWidth() > room then
		row.Value:SetText(line.value)
		row.hiddenNote = line.note:sub(2, -2)
	end
end

-- Shows these lines as the first category. They're kept apart from the game's
-- stats, so they can change in combat too.
function Panel.SetGear(lines)
	if not frame then return end
	for i, line in ipairs(lines) do
		local row = gearPool[i]
		if not row then
			row = CreateFrame("Frame", nil, frame, "CharacterStatFrameTemplate")
			row:SetSize(C.COLUMN_WIDTH - 10, C.ROW_HEIGHT)
			row:SetScript("OnEnter", onGearEnter)
			row:SetScript("OnLeave", onGearLeave)
			gearPool[i] = row
		end
		fillGearRow(row, line)
		row:Show()
	end
	for i = #lines + 1, #gearPool do gearPool[i]:Hide() end
	if #lines ~= gearCount then
		gearCount = #lines
		if laidOut then layout(laidOut.blocks) end
	end
end

---------------------------------------------------------------------------
-- Setup
---------------------------------------------------------------------------

-- Leaves inset units free at the top of the pane, for a row another addon has
-- put there. The whole panel moves, so that row's tooltip works too.
local topInset = 0
local function anchor()
	local host = frame:GetParent()
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", host, "TOPLEFT", 0, -topInset)
	frame:SetPoint("BOTTOMRIGHT", host, "BOTTOMRIGHT", 0, 0)
end

function Panel.SetTopInset(inset)
	if not frame or inset == topInset then return end
	topInset = inset
	anchor()
	if laidOut then layout(laidOut.blocks) end   -- less height, so rows may shrink
end

-- Creates the panel over host (the game's stats pane). Parented to it, so it
-- shows and hides with it, and sized to fill it.
function Panel.Create(host)
	if frame then return frame end
	frame = CreateFrame("Frame", "TwoColumnStatsPanel", host)
	anchor()
	frame:SetFrameLevel(host:GetFrameLevel() + 50)
	frame:EnableMouse(true)   -- keeps the hidden list underneath from showing tooltips

	local top = Layout.Snap(C.PADDING, pixelsPerUnit(frame))
	for i = 1, 2 do
		local col = CreateFrame("Frame", nil, frame)
		col:SetSize(C.COLUMN_WIDTH, 1)
		if i == 1 then
			col:SetPoint("TOPLEFT", frame, "TOPLEFT", C.LEFT_INSET, -top)
		else
			col:SetPoint("TOPLEFT", columns[1], "TOPRIGHT", C.COLUMN_GAP, 0)
		end
		columns[i] = col
	end

	frame:SetScript("OnShow", Panel.Refresh)
	return frame
end
