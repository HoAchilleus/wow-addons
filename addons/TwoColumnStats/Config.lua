-- Shared constants. Loaded first (see the .toc), so every other file can
-- read them from the addon namespace.
local _, ns = ...

ns.Config = {
	-- Stat rows and category headers (sizes from the game's own templates).
	ROW_HEIGHT     = 15,   -- minimum row height
	MAX_ROW_HEIGHT = 20,   -- rows grow to fill the pane, up to this
	HEADER_HEIGHT  = 24,
	BLOCK_GAP      = 4,    -- space after each category
	COLUMN_WIDTH   = 197,
	COLUMN_GAP     = 8,
	PADDING        = 8,    -- space above the first header
	LEFT_INSET     = 10,
	NATIVE_LIST_TOP = 8,   -- how far below the pane's top the game puts its own list
	EXTRA_ROW_GAP  = 2,    -- space between rows other addons add above the stats
	EXTRA_ROW_MAX  = 80,   -- anything taller, or starting lower, is not such a row
	EXTRA_LINE_SLACK = 3,  -- a label and value this close in height are one line
	LABEL_GAP      = 16,   -- least space for a label, its value and the row's edges
	BOTTOM_MARGIN  = 24,   -- keep clear of the line art at the bottom of the pane

	GEAR_TITLE = "Gear",   -- category for rows from other addons, like GearScore

	-- How much wider the character window gets while two columns are showing.
	EXTRA_WIDTH = 200,

	-- The main stats background widens by repeating its image, so it is
	-- redrawn as two mirrored halves instead.
	SPLIT_ATLAS = "UI-Character-Info-Stat-BG",

	-- Smallest texture considered "background art" worth mirroring.
	MIN_ART_WIDTH  = 100,
	MIN_ART_HEIGHT = 30,

	-- Reference height of the UI coordinate system (UIParent is 768 tall).
	UI_REFERENCE_HEIGHT = 768,

	CHAT_PREFIX = "|cffffd100Two Column Stats|r",
}
