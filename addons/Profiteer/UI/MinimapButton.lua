-- A round button on the minimap's edge, with a pound sign: click to open
-- the profit browser, drag to move it around the minimap.
local _, ns = ...

local MinimapButton = {}
ns.MinimapButton = MinimapButton

MinimapButton.ICON = "Interface\\AddOns\\Profiteer\\media\\pound"

local SIZE = 31
local GAP = 10   -- how far outside the minimap's edge the button's centre sits

local button

local function settings() return ProfiteerDB.settings end

-- Places the button at `angle` degrees round the minimap (0 is east, 90 north).
local function place(angle)
	local radius = Minimap:GetWidth() / 2 + GAP
	local rad = math.rad(angle)
	button:ClearAllPoints()
	button:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * radius, math.sin(rad) * radius)
end

-- The angle from the minimap's centre to the mouse, in degrees.
local function cursorAngle()
	local x, y = GetCursorPosition()
	local scale = Minimap:GetEffectiveScale()
	local cx, cy = Minimap:GetCenter()
	return math.deg(math.atan2(y / scale - cy, x / scale - cx)) % 360
end

local function onDragUpdate()
	settings().minimapAngle = cursorAngle()
	place(settings().minimapAngle)
end

local function build()
	button = CreateFrame("Button", "ProfiteerMinimapButton", Minimap)
	button:SetSize(SIZE, SIZE)
	button:SetFrameStrata("MEDIUM")
	button:SetFrameLevel(8)
	button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
	button:RegisterForDrag("LeftButton")

	-- The usual minimap-button look: a dark disc inside the gold ring.
	local background = button:CreateTexture(nil, "BACKGROUND")
	background:SetSize(20, 20)
	background:SetPoint("TOPLEFT", 7, -5)
	background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
	local border = button:CreateTexture(nil, "OVERLAY")
	border:SetSize(53, 53)
	border:SetPoint("TOPLEFT")
	border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
	local highlight = button:CreateTexture(nil, "HIGHLIGHT")
	highlight:SetAllPoints()
	highlight:SetTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

	-- The icon: a pound sign (media/pound.tga, drawn by tools/make_icon.py).
	button.icon = button:CreateTexture(nil, "ARTWORK")
	button.icon:SetSize(18, 18)
	button.icon:SetPoint("CENTER", button, "TOPLEFT", 17, -15)
	button.icon:SetTexture(MinimapButton.ICON)

	button:SetScript("OnClick", function() ns.Browser.Toggle() end)
	button:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", onDragUpdate) end)
	button:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
	button:SetScript("OnEnter", function(self)
		if not GameTooltip then return end
		GameTooltip:SetOwner(self, "ANCHOR_LEFT")
		GameTooltip:AddLine("Profiteer")
		GameTooltip:AddLine("Click to open the profit browser.", 1, 1, 1)
		GameTooltip:AddLine("Drag to move this button.", 1, 1, 1)
		GameTooltip:Show()
	end)
	button:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

-- Shows or hides the button as the settings say.
function MinimapButton.Update()
	if not Minimap then return end
	if not button then
		if not settings().minimap then return end
		build()
	end
	place(settings().minimapAngle)
	button:SetShown(settings().minimap)
end

-- /pf minimap: hide the button, or bring it back.
function MinimapButton.Toggle()
	settings().minimap = not settings().minimap
	MinimapButton.Update()
	return settings().minimap
end

function MinimapButton.Button() return button end

ns.Events.On("PLAYER_LOGIN", MinimapButton.Update)
