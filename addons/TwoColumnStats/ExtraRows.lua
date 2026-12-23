-- Rows other addons put above the stats, such as TacoTip's item level and
-- GearScore or GearQuestForever's score. Rows that read as a label and a value
-- are hidden and handed to the panel, which shows them as a category of its
-- own. Any others stay where they are, but each addon only makes room for its
-- own row, so they're stacked to stop them overlapping.
local _, ns = ...
local C, Stats = ns.Config, ns.Stats

local ExtraRows = {}
ns.ExtraRows = ExtraRows

local moved = {}   -- row -> { points = where its addon put it, top = where we put it }
local adopted = {}   -- row -> true while the panel is showing it instead
local watched = {}   -- rows and font strings we've already hooked

local function readPoints(row)
	local points = {}
	for i = 1, row:GetNumPoints() do points[i] = { row:GetPoint(i) } end
	return points
end

-- Moves a row down from where its addon put it.
local function place(row, points, offset)
	row:ClearAllPoints()
	for _, p in ipairs(points) do
		row:SetPoint(p[1], p[2], p[3], p[4] or 0, (p[5] or 0) - offset)
	end
end

-- How far below host's top these points hang a row, or nil if they don't
-- hang it from the top at all.
local function topOf(points, host)
	local top
	for _, p in ipairs(points) do
		if p[2] ~= host or not tostring(p[1]):find("^TOP") or not tostring(p[3]):find("^TOP") then return nil end
		top = math.min(top or math.huge, -(p[5] or 0))
	end
	return top
end

-- The shown rows at the top of host, from the top down.
local function find(host, panel)
	local rows = {}
	for i, child in ipairs({ host:GetChildren() }) do
		if child ~= panel and child ~= host.ScrollBox and child ~= host.ScrollBar and child:IsShown() then
			local points = readPoints(child)
			local current = topOf(points, host)
			local was = moved[child]
			if was and current and math.abs(current - was.top) < 0.5 then
				points = was.points   -- still where we put it
			else
				moved[child] = nil
			end
			local top, height = topOf(points, host), child:GetHeight() or 0
			if top and top >= 0 and top <= C.EXTRA_ROW_MAX and height > 0 and height <= C.EXTRA_ROW_MAX then
				rows[#rows + 1] = { frame = child, points = points, top = top, current = current,
					height = height, order = i }
			end
		end
	end
	table.sort(rows, function(a, b)
		if a.top ~= b.top then return a.top < b.top end
		return a.order < b.order
	end)
	return rows
end

---------------------------------------------------------------------------
-- Reading a row's text
---------------------------------------------------------------------------

local function offsetY(region)
	return region:GetNumPoints() > 0 and select(5, region:GetPoint(1)) or 0
end

-- What to run for a line's tooltip: the hover area level with it, or the row.
local function tooltipOwner(row, y)
	local best, bestDistance
	for _, child in ipairs({ row:GetChildren() }) do
		if child:IsShown() and child:GetScript("OnEnter") then
			local distance = math.abs(offsetY(child) - y)
			if not best or distance < bestDistance then best, bestDistance = child, distance end
		end
	end
	return best or (row:GetScript("OnEnter") and row) or nil
end

local function shownStrings(row)
	local strings = {}
	for _, region in ipairs({ row:GetRegions() }) do
		if region.GetText and region:IsShown() then strings[#strings + 1] = region end
	end
	return strings
end

-- "Score: 64/100 (Restoration)" in one piece. The part in brackets is kept
-- apart, as there may not be room for it.
local function readSingle(row, text)
	local label, value = text:match("^([^|]-):%s*(.+)$")
	if not label or label == "" then return nil end
	local short, note = value:match("^(.-)%s*(%b())$")
	if not short or short == "" then short, note = value, nil end
	return { { label = label, value = short, note = note, color = { 1, 1, 1 }, owner = tooltipOwner(row, 0) } }
end

-- Lines with a label on the left and its value on the right.
local function readPairs(row, strings)
	local lines, values = {}, {}
	for _, fs in ipairs(strings) do
		local point = fs:GetPoint(1)
		if point == "TOPRIGHT" then
			values[#values + 1] = fs
		elseif point == "TOPLEFT" then
			lines[#lines + 1] = { label = fs:GetText(), y = offsetY(fs) }
		else
			return nil
		end
	end
	if #lines == 0 or #lines ~= #values then return nil end
	table.sort(lines, function(a, b) return a.y > b.y end)
	table.sort(values, function(a, b) return offsetY(a) > offsetY(b) end)
	for i, line in ipairs(lines) do
		local value = values[i]
		if not line.label or math.abs(offsetY(value) - line.y) > C.EXTRA_LINE_SLACK then return nil end
		line.value = value:GetText() or ""
		line.color = { value:GetTextColor() }
		line.owner = tooltipOwner(row, line.y)
	end
	return lines
end

-- A row's lines as { label, value, note, color, owner }, or nil if it can't be
-- read as labels and values.
local function read(row)
	local strings = shownStrings(row)
	for _, fs in ipairs(strings) do
		if Stats.IsSecret(fs:GetText()) then return nil end
	end
	if #strings == 1 then return readSingle(row, strings[1]:GetText() or "") end
	return readPairs(row, strings)
end

-- Calls onChange whenever the row's addon shows, hides or updates it.
local function watch(row, onChange)
	if not watched[row] then
		watched[row] = true
		row:HookScript("OnShow", onChange)
		row:HookScript("OnHide", onChange)
	end
	for _, region in ipairs({ row:GetRegions() }) do
		if region.GetText and not watched[region] then
			watched[region] = true
			hooksecurefunc(region, "SetText", onChange)
			hooksecurefunc(region, "SetTextColor", onChange)
		end
	end
end

---------------------------------------------------------------------------
-- Arranging them
---------------------------------------------------------------------------

-- Hides a row the panel is going to show itself, back in its own place.
local function adopt(row)
	if moved[row.frame] then
		place(row.frame, row.points, 0)
		moved[row.frame] = nil
	end
	adopted[row.frame] = true
	row.frame:SetAlpha(0)
end

local function release(frame)
	if not adopted[frame] then return end
	adopted[frame] = nil
	frame:SetAlpha(1)
end

-- Returns the lines the panel should show, and how far below host's top the
-- last row left on screen ends (nil if there are none). Rows left on screen
-- move down if they overlap the one above.
function ExtraRows.Arrange(host, panel, onChange)
	local lines, bottom = {}, nil
	for _, row in ipairs(find(host, panel)) do
		watch(row.frame, onChange)
		local ok, found = pcall(read, row.frame)
		if ok and found then
			adopt(row)
			for _, line in ipairs(found) do lines[#lines + 1] = line end
		else
			release(row.frame)
			local top = bottom and math.max(row.top, bottom + C.EXTRA_ROW_GAP) or row.top
			if math.abs(top - row.current) >= 0.5 then
				place(row.frame, row.points, top - row.top)
			end
			moved[row.frame] = top > row.top and { points = row.points, top = top } or nil
			bottom = math.max(bottom or 0, top + row.height)
		end
	end
	return lines, bottom
end

-- Shows every row again, where its addon had it.
function ExtraRows.Restore()
	for row, was in pairs(moved) do place(row, was.points, 0) end
	moved = {}
	for row in pairs(adopted) do row:SetAlpha(1) end
	adopted = {}
end
