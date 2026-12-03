-- Profiteer's page in the game's settings (UI/Options.lua).
local wow = require("wow")
local loadAddon = require("addon")

describe("Profiteer settings page", function()
	local ns, fake

	-- The game's Settings API, recording what's built.
	local function fakeSettings()
		local f = { settings = {}, controls = {}, registered = {}, opened = nil }
		f.api = {
			VarType = { Boolean = "boolean", Number = "number" },
			RegisterVerticalLayoutCategory = function(name)
				f.category = { name = name, GetID = function() return 42 end }
				return f.category
			end,
			RegisterAddOnSetting = function(_, variable, key, tbl, kind, name, default)
				local setting = { variable = variable, key = key, tbl = tbl, kind = kind, name = name, default = default }
				function setting.SetValueChangedCallback(_, fn) setting.changed = fn end
				-- What the game does when the control changes.
				function setting.SetValue(_, value)
					tbl[key] = value
					if setting.changed then setting.changed(setting, value) end
				end
				f.settings[key] = setting
				return setting
			end,
			CreateCheckbox = function(_, setting, tooltip)
				f.controls[#f.controls + 1] = { kind = "checkbox", key = setting.key, tooltip = tooltip }
			end,
			CreateSliderOptions = function(min, max, step)
				local options = { min = min, max = max, step = step }
				function options.SetLabelFormatter(_, _, fn) options.format = fn end
				return options
			end,
			CreateSlider = function(_, setting, options, tooltip)
				f.controls[#f.controls + 1] = { kind = "slider", key = setting.key, options = options, tooltip = tooltip }
			end,
			RegisterAddOnCategory = function(category) f.registered[#f.registered + 1] = category end,
			OpenToCategory = function(id) f.opened = id end,
		}
		return f
	end

	before_each(function()
		fake = fakeSettings()
		wow.reset({
			time = function(t) return t and os.time(t) or 1890000000 end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
			Settings = fake.api,
			MinimalSliderWithSteppersMixin = { Label = { Right = "right" } },
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Profiteer_OnAddonCompartmentClick",
			"Profiteer_ToggleBrowser", "BINDING_HEADER_PROFITEER", "BINDING_NAME_PROFITEER_TOGGLE")
		ns = loadAddon("Profiteer")
		wow.fire("ADDON_LOADED", "Profiteer")
	end)

	it("adds a Profiteer page to the game's AddOns settings", function()
		assert.are.equal("Profiteer", fake.category.name)
		assert.are.same({ fake.category }, fake.registered)
		local order = {}
		for i, control in ipairs(fake.controls) do order[i] = control.kind .. " " .. control.key end
		assert.are.same({ "checkbox tooltip", "slider minAuction", "checkbox professionTags",
			"checkbox vendorMark", "checkbox auctionMark", "checkbox minimap" }, order)
	end)

	it("keeps each setting in Profiteer's saved settings, with its default", function()
		local minAuction = fake.settings.minAuction
		assert.are.equal(ProfiteerDB.settings, minAuction.tbl)
		assert.are.same({ "number", 1000 }, { minAuction.kind, minAuction.default })
		assert.are.same({ "boolean", true }, { fake.settings.tooltip.kind, fake.settings.tooltip.default })
		minAuction:SetValue(2500)
		assert.are.equal(2500, ns.Advice.MinAuction())
	end)

	it("sets the lowest AH price from off to 1g, a silver at a time", function()
		local slider = fake.controls[2]
		assert.are.same({ 0, 10000, 100 }, { slider.options.min, slider.options.max, slider.options.step })
		assert.are.equal("Off", slider.options.format(0))
		assert.are.equal("10s", ns.Format.Plain(slider.options.format(1000)))
		assert.matches("advise a vendor", slider.tooltip)
	end)

	it("applies a change straight away", function()
		local refreshed = 0
		ns.ProfessionTags.Refresh = function() refreshed = refreshed + 1 end
		fake.settings.professionTags:SetValue(false)
		assert.are.equal(1, refreshed)
		assert.is_false(ProfiteerDB.settings.professionTags)
	end)

	it("opens with /pf settings", function()
		SlashCmdList.PROFITEER("settings")
		assert.are.equal(42, fake.opened)
	end)
end)
