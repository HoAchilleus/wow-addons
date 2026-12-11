-- A sheet of facts for the details panel: a title, a short subtitle, and
-- sections of label / value rows, so the numbers stand out instead of
-- sitting in sentences. UI/DetailsPanel.lua draws one; Text() gives plain
-- lines for chat and tests.
--
--   local sheet = Sheet.New("Arcanite Bar", 2)
--   sheet:Subtitle("Alchemy · makes 1")
--   sheet:Header("Profit")
--   sheet:Row("Profit", Format.Money(p), { tone = Sheet.Tone(p), big = true })
--   sheet:Row("2× Earthroot", "40c", { note = "AH · cheap -20%", noteTone = "good" })
--   sheet:Note("Not seen in the game yet", "bad")
local _, ns = ...

local Sheet = {}
Sheet.__index = Sheet
ns.Sheet = Sheet

-- Tones: "good" (green), "bad" (red), "gold" (a headline number), "muted" (grey).
function Sheet.Tone(copper)
	if not copper or copper == 0 then return nil end
	return copper > 0 and "good" or "bad"
end

function Sheet.New(title, quality)
	return setmetatable({ title = title, quality = quality, lines = {} }, Sheet)
end

function Sheet:Subtitle(text)
	self.subtitle = text
	return self
end

function Sheet:Header(text)
	self.lines[#self.lines + 1] = { kind = "header", text = text }
	return self
end

-- `opts`: tone (of the value), big (a headline row), note (small text beside
-- the value), noteTone, and item: the item the row is about (Shift-click
-- searches for it at the AH, or links it in chat).
function Sheet:Row(label, value, opts)
	opts = opts or {}
	self.lines[#self.lines + 1] = {
		kind = "row", label = label, value = value,
		tone = opts.tone, big = opts.big, note = opts.note, noteTone = opts.noteTone, item = opts.item,
	}
	return self
end

function Sheet:Note(text, tone)
	self.lines[#self.lines + 1] = { kind = "note", text = text, tone = tone }
	return self
end

-- Plain lines: "Title", "Subtitle", "[Header]", "Label: value (note)", "note".
function Sheet:Text()
	local out = { self.title }
	if self.subtitle then out[#out + 1] = self.subtitle end
	for _, line in ipairs(self.lines) do
		if line.kind == "header" then
			out[#out + 1] = "[" .. line.text .. "]"
		elseif line.kind == "row" then
			out[#out + 1] = line.label .. ": " .. line.value .. (line.note and (" (" .. line.note .. ")") or "")
		else
			out[#out + 1] = line.text
		end
	end
	return out
end
