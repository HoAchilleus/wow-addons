-- A bar chart of a value per day (a series from Views/Graph.lua): a bar for
-- each day from the zero line, green up and red down for gains and losses,
-- gold for amounts held. The value scale is down the left, dates along the
-- bottom, and hovering a day shows its figure.
local _, ns = ...
local Format, Widgets, Graph = ns.Format, ns.Widgets, ns.Graph

local Chart = {}
Chart.__index = Chart
ns.Chart = Chart

local AXIS_WIDTH = 70   -- room for the value labels
local DATE_HEIGHT = 18  -- room for the dates
local COLORS = {
	up = { 0.2, 0.8, 0.2, 0.9 },
	down = { 0.9, 0.25, 0.25, 0.9 },
	level = { 1, 0.82, 0, 0.85 },
	hover = { 1, 1, 1, 0.12 },
	line = { 1, 1, 1, 0.25 },
}

local function color(texture, rgba) texture:SetColorTexture(rgba[1], rgba[2], rgba[3], rgba[4]) end

-- A chart in `parent`, its top-left at (left, top), `width` x `height`.
function Chart.Create(parent, left, top, width, height)
	local chart = setmetatable({ bars = {}, hovers = {}, width = width - AXIS_WIDTH,
		height = height - DATE_HEIGHT }, Chart)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", left, top)
	frame:SetSize(width, height)
	chart.frame = frame

	local plot = CreateFrame("Frame", nil, frame)
	plot:SetPoint("TOPLEFT", AXIS_WIDTH, 0)
	plot:SetSize(chart.width, chart.height)
	chart.plot = plot

	chart.zero = plot:CreateTexture(nil, "ARTWORK")
	chart.zero:SetHeight(1)
	color(chart.zero, COLORS.line)

	chart.labels = {}
	for _, name in ipairs({ "top", "zero", "bottom" }) do
		local label = Widgets.Text(frame, "GameFontHighlightSmall", "RIGHT")
		label:SetWidth(AXIS_WIDTH - 6)
		chart.labels[name] = label
	end
	chart.dates = {}
	for i = 1, 3 do
		chart.dates[i] = Widgets.Text(frame, "GameFontDisableSmall", i == 1 and "LEFT" or i == 2 and "CENTER" or "RIGHT")
	end
	chart.empty = Widgets.Text(plot, "GameFontDisable", "CENTER")
	chart.empty:SetPoint("CENTER")
	return chart
end

function Chart:Show() self.frame:Show() end
function Chart:Hide() self.frame:Hide() end

local function hoverFrame(chart, i)
	local hover = chart.hovers[i]
	if hover then return hover end
	hover = CreateFrame("Frame", nil, chart.plot)
	hover:EnableMouse(true)
	hover.highlight = hover:CreateTexture(nil, "BACKGROUND")
	hover.highlight:SetAllPoints()
	color(hover.highlight, COLORS.hover)
	hover.highlight:Hide()
	hover:SetScript("OnEnter", function(self)
		self.highlight:Show()
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_TOP")
		GameTooltip:AddLine(Graph.DayText(self.day))
		GameTooltip:AddLine(Format.Coins(Format.Money(self.value)), 1, 1, 1)
		GameTooltip:Show()
	end)
	hover:SetScript("OnLeave", function(self)
		self.highlight:Hide()
		if GameTooltip then GameTooltip:Hide() end
	end)
	chart.hovers[i] = hover
	return hover
end

local function bar(chart, i)
	local texture = chart.bars[i]
	if not texture then
		texture = chart.plot:CreateTexture(nil, "ARTWORK")
		chart.bars[i] = texture
	end
	return texture
end

-- Draws a series.
function Chart:Draw(series)
	local values, n = series.values, #series.values
	local high, low, any = 0, 0, false
	for _, v in ipairs(values) do
		high, low = math.max(high, v), math.min(low, v)
		if v ~= 0 then any = true end
	end
	if high == low then high = 1 end
	local function y(v) return (v - low) / (high - low) * self.height end
	local zeroY = y(0)

	local slot = self.width / math.max(n, 1)
	local gap = slot >= 4 and slot * 0.2 or 0
	for i, v in ipairs(values) do
		local texture = bar(self, i)
		local top, bottom = math.max(y(v), zeroY), math.min(y(v), zeroY)
		local barHeight = math.max(top - bottom, v ~= 0 and 1 or 0)
		texture:ClearAllPoints()
		texture:SetPoint("BOTTOMLEFT", self.plot, "BOTTOMLEFT", (i - 1) * slot + gap / 2, bottom)
		texture:SetSize(math.max(1, slot - gap), barHeight)
		color(texture, series.kind == "level" and COLORS.level or v >= 0 and COLORS.up or COLORS.down)
		texture:SetShown(barHeight > 0)

		local hover = hoverFrame(self, i)
		hover:ClearAllPoints()
		hover:SetPoint("BOTTOMLEFT", self.plot, "BOTTOMLEFT", (i - 1) * slot, 0)
		hover:SetSize(slot, self.height)
		hover.day, hover.value = series.days[i], v
		hover:Show()
	end
	for i = n + 1, #self.bars do self.bars[i]:Hide() end
	for i = n + 1, #self.hovers do self.hovers[i]:Hide() end
	self.shown = n

	self.zero:ClearAllPoints()
	self.zero:SetPoint("BOTTOMLEFT", self.plot, "BOTTOMLEFT", 0, zeroY)
	self.zero:SetPoint("BOTTOMRIGHT", self.plot, "BOTTOMRIGHT", 0, zeroY)

	-- The scale: the top, zero, and the bottom when it goes below zero.
	local function place(label, v, at)
		label:ClearAllPoints()
		label:SetPoint("RIGHT", self.plot, "BOTTOMLEFT", -6, at)
		label:SetText(Format.Coins(Format.Money(v)))
		label:Show()
	end
	place(self.labels.top, high, self.height)
	place(self.labels.zero, 0, zeroY)
	if low < 0 then place(self.labels.bottom, low, 0) else self.labels.bottom:Hide() end

	-- Dates: the first, middle and last day.
	local picks = { 1, math.ceil(n / 2), n }
	local anchors = { "TOPLEFT", "TOP", "TOPRIGHT" }
	for i, label in ipairs(self.dates) do
		label:ClearAllPoints()
		label:SetPoint(anchors[i], self.plot, i == 1 and "BOTTOMLEFT" or i == 2 and "BOTTOM" or "BOTTOMRIGHT", 0, -3)
		label:SetText(n > 0 and Graph.DayText(series.days[picks[i]]) or "")
		label:SetShown(n > 2 or i ~= 2)
	end

	self.empty:SetText(any and "" or "Nothing recorded yet for this period.")
end
