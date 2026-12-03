-- Profiteer's page in the game's settings (Options > AddOns > Profiteer):
-- the same settings the /pf commands change, kept in ProfiteerDB.settings.
--
--   Advice on item tooltips             /pf tooltip
--   Lowest AH price worth listing at    /pf minah
--   Profit in the profession window     /pf tags
--   Mark what to vendor            /pf vendor
--   Mark what to sell on the AH         /pf ahmark
--   Minimap button                      /pf minimap
local _, ns = ...
local Store, Format, Events = ns.Store, ns.Format, ns.Events

local Options = {}
ns.Options = Options

Options.NAME = "Profiteer"
Options.MAX_MIN_AUCTION = 10000   -- copper: the slider goes up to 1g...
Options.MIN_AUCTION_STEP = 100    -- ...a silver at a time

local category

local function varType(kind)
	local types = Settings.VarType
	if types then return kind == "boolean" and types.Boolean or types.Number end
	return kind
end

-- One setting, kept in ProfiteerDB.settings[key]; `changed(value)` applies it.
local function register(key, name, changed)
	local default = Store.DEFAULTS[key]
	local setting = Settings.RegisterAddOnSetting(category, "Profiteer_" .. key, key, Store.DB().settings,
		varType(type(default)), name, default)
	if changed and setting.SetValueChangedCallback then
		setting:SetValueChangedCallback(function(_, value) changed(value) end)
	end
	return setting
end

local function checkbox(key, name, tooltip, changed)
	Settings.CreateCheckbox(category, register(key, name, changed), tooltip)
end

-- "Off" at 0, the amount in coins otherwise.
function Options.MinAuctionLabel(copper)
	if not copper or copper <= 0 then return "Off" end
	return Format.Coins(Format.Money(copper))
end

local function minAuctionSlider()
	local setting = register("minAuction", "Lowest AH price")
	local options = Settings.CreateSliderOptions(0, Options.MAX_MIN_AUCTION, Options.MIN_AUCTION_STEP)
	if options.SetLabelFormatter and MinimalSliderWithSteppersMixin then
		options:SetLabelFormatter(MinimalSliderWithSteppersMixin.Label.Right, Options.MinAuctionLabel)
	end
	Settings.CreateSlider(category, setting, options,
		"Items selling for less than this each aren't worth listing: tooltips advise a vendor or a craft instead.")
end

-- Builds the page, once the saved variables are loaded.
function Options.Init()
	if category or not (Settings and Settings.RegisterVerticalLayoutCategory and Settings.RegisterAddOnSetting) then
		return
	end
	category = Settings.RegisterVerticalLayoutCategory(Options.NAME)
	checkbox("tooltip", "Advice on item tooltips",
		"The best thing to do with an item (AH, vendor or a craft), on its tooltip.")
	minAuctionSlider()
	checkbox("professionTags", "Profit in the profession window",
		"Each recipe's profit per craft, at the right of its row.", function() ns.ProfessionTags.Refresh() end)
	checkbox("vendorMark", "Mark what to vendor",
		"With a vendor open, an icon on the items in your bags best sold to one (in Baganator).",
		function() ns.BagMarks.Refresh() end)
	checkbox("auctionMark", "Mark what to sell on the AH",
		"At the auction house, an icon on the items in your bags best sold there (in Baganator).",
		function() ns.BagMarks.Refresh() end)
	checkbox("minimap", "Minimap button", "The £ button by the minimap, to open the profit browser.",
		function() ns.MinimapButton.Update() end)
	Settings.RegisterAddOnCategory(category)
end

-- Opens the page (/pf settings). False if the game has no settings window.
function Options.Open()
	if not (category and Settings and Settings.OpenToCategory) then return false end
	Settings.OpenToCategory(category:GetID())
	return true
end

Events.OnLoad(Options.Init)
