-- Draws a Sheet (Model/Sheet.lua): the item's name, a short subtitle, then
-- sections of rows with the label on the left and the value on the right,
-- so the numbers line up and stand out.
local _, ns = ...
local Format, Widgets, Glossary = ns.Format, ns.Widgets, ns.Glossary

local DetailsPanel = {}
DetailsPanel.__index = DetailsPanel
ns.DetailsPanel = DetailsPanel

local ROW, BIG_ROW, HEADER, NOTE = 16, 22, 24, 15   -- line heights
local NOTE_GAP = 6                                  -- between a row's note and its value

-- A panel filling `parent` between the given offsets.
function DetailsPanel.Create(parent, left, top, right, bottom)
	local panel = setmetatable({ lines = {} }, DetailsPanel)
	local frame = CreateFrame("Frame", nil, parent)
	frame:SetPoint("TOPLEFT", left, top)
	frame:SetPoint("BOTTOMRIGHT", right, bottom)
	panel.frame = frame

	panel.title = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
	panel.title:SetPoint("TOPLEFT")
	panel.title:SetPoint("TOPRIGHT")
	panel.title:SetJustifyH("LEFT")
	panel.title:SetWordWrap(true)
	panel.subtitle = Widgets.Text(frame, "GameFontDisableSmall")
	panel.subtitle:SetPoint("TOPLEFT", panel.title, "BOTTOMLEFT", 0, -3)
	panel.subtitle:SetPoint("RIGHT")
	return panel
end

-- One reusable line: a label, a value, a note, and a rule for headers.
function DetailsPanel:Line(i)
	local line = self.lines[i]
	if line then return line end
	line = CreateFrame("Frame", nil, self.frame)
	line:SetPoint("LEFT")
	line:SetPoint("RIGHT")
	line.label = Widgets.Text(line, "GameFontHighlightSmall")
	line.label:SetPoint("LEFT")
	line.value = Widgets.Text(line, "GameFontHighlight", "RIGHT")
	line.value:SetPoint("RIGHT")
	line.note = Widgets.Text(line, "GameFontHighlightSmall", "RIGHT")
	line.note:SetPoint("RIGHT", line.value, "LEFT", -NOTE_GAP, 0)
	-- Long labels stop short of the note rather than running under it.
	line.label:SetPoint("RIGHT", line.note, "LEFT", -NOTE_GAP, 0)
	line.rule = line:CreateTexture(nil, "ARTWORK")
	line.rule:SetHeight(1)
	line.rule:SetPoint("BOTTOMLEFT", 0, 2)
	line.rule:SetPoint("BOTTOMRIGHT", 0, 2)
	line.rule:SetColorTexture(1, 0.82, 0, 0.25)
	Widgets.Explain(line)   -- what a row's figure means, for those the glossary knows
	-- Shift-click a row about an item (a reagent) to search for it at the AH.
	line:SetScript("OnMouseUp", function(l)
		if l.item and ns.ItemLink.Wanted() then ns.ItemLink.Insert(l.item, l.itemName) end
	end)
	self.lines[i] = line
	return line
end

local function setFont(fs, font)
	if fs.SetFontObject and _G[font] then fs:SetFontObject(_G[font]) end
end

-- Shows a sheet, or a hint when there's nothing to show.
function DetailsPanel:Show(sheet)
	self.sheet = sheet
	self.title:SetText(Format.Color(Format.QUALITY_COLORS[sheet.quality] or "ffd100", sheet.title or ""))
	self.subtitle:SetText(sheet.subtitle or "")
	local y = -(sheet.subtitle and 40 or 26)
	for i, entry in ipairs(sheet.lines) do
		local line = self:Line(i)
		line:ClearAllPoints()
		line:SetPoint("TOPLEFT", 0, y)
		line:SetPoint("TOPRIGHT", 0, y)
		line.tipTitle = entry.kind == "row" and entry.label or nil
		line.item = entry.kind == "row" and entry.item or nil
		line.itemName = line.item and entry.label:gsub("^%d+x ", "") or nil
		if line.SetMouseClickEnabled then line:SetMouseClickEnabled(line.item ~= nil) end
		line.tip = entry.kind == "row" and Glossary.Explain(entry.label, self.view) or nil
		line.rule:SetShown(entry.kind == "header")
		line.value:SetShown(entry.kind == "row")
		line.note:SetShown(entry.kind == "row" and entry.note ~= nil)
		local height
		if entry.kind == "header" then
			setFont(line.label, "GameFontNormal")
			line.label:SetText(Format.Tone("gold", entry.text))
			height = HEADER
		elseif entry.kind == "row" then
			setFont(line.label, "GameFontHighlightSmall")
			setFont(line.value, entry.big and "GameFontHighlightLarge" or "GameFontHighlight")
			line.label:SetText(Format.Tone("muted", entry.label))
			line.value:SetText(Format.Tone(entry.tone, Format.Coins(entry.value)))
			line.note:SetText(entry.note and Format.Tone(entry.noteTone or "muted", Format.Coins(entry.note)) or "")
			height = entry.big and BIG_ROW or ROW
		else
			setFont(line.label, "GameFontHighlightSmall")
			line.label:SetText(Format.Tone(entry.tone or "muted", Format.Coins(entry.text)))
			height = NOTE
		end
		line:SetHeight(height)
		line:Show()
		y = y - height
	end
	for i = #sheet.lines + 1, #self.lines do self.lines[i]:Hide() end
end

-- The sheet shown, as plain text (for tests and debugging).
function DetailsPanel:Text()
	return self.sheet and table.concat(self.sheet:Text(), "\n") or ""
end
