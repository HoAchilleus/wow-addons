-- Building blocks for Profiteer's windows: text, buttons, on/off buttons and
-- dropdowns, built from the game's standard templates.
local _, ns = ...

local Widgets = {}
ns.Widgets = Widgets

function Widgets.Text(parent, font, justify)
	local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
	fs:SetJustifyH(justify or "LEFT")
	fs:SetWordWrap(false)
	return fs
end

function Widgets.Button(parent, width, label, onClick)
	local button = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
	button:SetSize(width, 22)
	if label then button:SetText(label) end
	button:SetScript("OnClick", onClick)
	return button
end

-- A button that turns something on and off, showing "[x] label" when on.
-- `get()` reads the setting and `set(on)` changes it.
function Widgets.Toggle(parent, width, label, get, set)
	local button = Widgets.Button(parent, width, nil, function() set(not get()) end)
	function button.Update()
		button:SetText((get() and "[x] " or "[ ] ") .. label)
	end
	button.Update()
	return button
end

-- A dropdown whose entries come from `entries()`: a list of
-- { text, selected = function, choose = function }, or "divider".
-- `dropdown:Update()` shows the selected entry. If the game's dropdown
-- template isn't there, a button that steps through the entries instead
-- (right-click goes back).
function Widgets.Dropdown(parent, width, entries)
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

-- Entries for a dropdown choosing `state[field]` from `choices`
-- ({ { key, text }, ... }); `changed(key)` runs after a choice.
function Widgets.Choices(choices, state, field, changed)
	return function()
		local entries = {}
		for _, choice in ipairs(choices) do
			entries[#entries + 1] = {
				text = choice.text,
				selected = function() return state[field] == choice.key end,
				choose = function()
					state[field] = choice.key
					changed(choice.key)
				end,
			}
		end
		return entries
	end
end
