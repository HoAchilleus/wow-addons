-- The badges on items to sell here: at a vendor or the AH (UI/BagMarks.lua).
local wow = require("wow")
local loadAddon = require("addon")

local EARTHROOT, VIAL = 2449, 3371   -- the AH pays more for Earthroot, a vendor for vials

describe("Profiteer bag marks", function()
	local ns, bags, frames, listener, prices

	-- A Baganator item button showing a bag slot.
	local function newButton(bag, slot)
		local parent = wow.newFrame()
		parent.GetID = function() return bag end
		local button = wow.newFrame(nil, parent)
		button.GetID = function() return slot end
		button.GetWidth = function() return 40 end
		button.GetHeight = function() return 40 end
		function button.SetItemDetails(self, details) self.BGR = { itemID = details.itemID } end
		return button
	end

	local function put(button, bag, slot, item, noValue, bound)
		bags[bag .. ":" .. slot] = item and { itemID = item, hasNoValue = noValue, isBound = bound } or nil
		button:SetItemDetails({ itemID = item })
	end

	local function settle() while wow.runTimers() > 0 do end end

	local function marked(button)
		local badge = button:GetChildren()
		if not badge then return false end
		local edge = badge:GetRegions()
		assert.are.same({ 0, 0, 0, 1 }, edge._color)
		return badge:IsShown()
	end

	before_each(function()
		bags, frames, listener, prices = {}, {}, nil, { [EARTHROOT] = 5000 }
		wow.reset({
			time = function(t) return t and os.time(t) or 1890000000 end,
			GetRealmName = function() return "" end,
			UnitName = function() return "Crafter" end,
			UnitGUID = function() return "Player-5106-0A1B2C3D" end,
			UnitFactionGroup = function() return "Horde" end,
			GetMerchantNumItems = function() return 0 end,
			C_Container = { GetContainerItemInfo = function(b, s) return bags[b .. ":" .. s] end },
			Baganator = { API = { Skins = {
				GetAllFrames = function() return frames end,
				RegisterListener = function(fn) listener = fn end,
			} } },
		})
		wow.track("ProfiteerDB", "SLASH_PROFITEER1", "SLASH_PROFITEER2", "Auctionator",
			"Profiteer_OnAddonCompartmentClick", "Profiteer_ToggleBrowser", "BINDING_HEADER_PROFITEER",
			"BINDING_NAME_PROFITEER_TOGGLE")
		_G.Auctionator = {
			API = { v1 = { GetAuctionPriceByItemID = function(_, item) return prices[item] end } },
			Database = { GetPriceHistory = function() return {} end },
			State = { CurrentRealm = "PvE Horde" },
		}
		ns = loadAddon("Profiteer")
		wow.fire("ADDON_LOADED", "Profiteer")
	end)

	-- One button Baganator already has, holding vials.
	local function ready()
		local button = newButton(0, 1)
		frames[1] = { regionType = "ItemButton", region = button }
		assert.is_true(ns.BagMarks.Hook())
		put(button, 0, 1, VIAL)
		return button
	end

	it("marks what to sell to a vendor, only while one is open", function()
		local vials = ready()
		local herbs = newButton(1, 4)
		listener({ regionType = "ItemButton", region = herbs })   -- made later
		put(herbs, 1, 4, EARTHROOT)
		settle()
		assert.is_false(marked(vials))
		wow.fire("MERCHANT_SHOW")
		settle()
		assert.is_true(marked(vials))
		assert.is_false(marked(herbs))
		wow.fire("MERCHANT_CLOSED")
		assert.is_false(marked(vials))
	end)

	it("marks what to sell on the AH, while you're there", function()
		local vials = ready()
		local herbs, bound = newButton(1, 4), newButton(1, 5)
		for _, button in ipairs({ herbs, bound }) do listener({ regionType = "ItemButton", region = button }) end
		put(herbs, 1, 4, EARTHROOT)
		put(bound, 1, 5, EARTHROOT, nil, true)            -- soulbound: can't be listed
		wow.fire("AUCTION_HOUSE_SHOW")
		settle()
		assert.is_false(marked(vials))
		assert.is_true(marked(herbs))
		assert.is_false(marked(bound))
		local badge = herbs:GetChildren()
		assert.are.equal("Interface\\Icons\\INV_Misc_Coin_02", badge.icon:GetTexture())
		assert.are.same({ 0, 0.9, 1, 1 }, badge.fill._color)
		wow.fire("MERCHANT_CLOSED")                       -- not the place that's open
		assert.is_true(marked(herbs))
		SlashCmdList.PROFITEER("ahmark")
		assert.is_false(marked(herbs))
		wow.fire("AUCTION_HOUSE_CLOSED")
		wow.fire("MERCHANT_SHOW")
		settle()
		assert.is_true(marked(vials))                     -- each has its own setting
		assert.are.same({ 1, 0, 0.8, 1 }, (vials:GetChildren()).fill._color)
	end)

	it("marks a soulbound copy of an AH item to sell to a vendor", function()
		ready()
		local herbs, bound = newButton(1, 4), newButton(1, 5)
		for _, button in ipairs({ herbs, bound }) do listener({ regionType = "ItemButton", region = button }) end
		put(herbs, 1, 4, EARTHROOT)
		put(bound, 1, 5, EARTHROOT, nil, true)
		wow.fire("MERCHANT_SHOW")
		settle()
		assert.is_false(marked(herbs))                    -- this one's for the AH
		assert.is_true(marked(bound))                     -- this one can only go to a vendor
	end)

	it("leaves off items you keep, kept with Alt+right-click", function()
		local vials = ready()
		local alt = false
		_G.IsAltKeyDown = function() return alt end
		wow.fire("MERCHANT_SHOW")
		settle()
		assert.is_true(marked(vials))
		vials:_Click("RightButton"); settle()    -- a plain right-click sells: not ours
		assert.is_true(marked(vials))
		alt = true
		vials:_Click("LeftButton"); settle()
		assert.is_true(marked(vials))
		vials:_Click("RightButton"); settle()
		assert.is_false(marked(vials))
		assert.is_true(ns.Store.IsKept(VIAL))
		wow.fire("MERCHANT_CLOSED")
		wow.fire("MERCHANT_SHOW")
		settle()
		assert.is_false(marked(vials))                    -- still kept
		vials:_Click("RightButton"); settle()    -- again: undone
		assert.is_true(marked(vials))
		SlashCmdList.PROFITEER("keep " .. VIAL); settle()
		assert.is_false(marked(vials))
		SlashCmdList.PROFITEER("keep clear"); settle()
		assert.is_true(marked(vials))
		_G.IsAltKeyDown = nil
	end)

	it("keeps up as the button's item changes", function()
		local button = ready()
		wow.fire("MERCHANT_SHOW")
		settle()
		put(button, 0, 1, nil)
		assert.is_false(marked(button))
		put(button, 0, 1, EARTHROOT)
		settle()
		assert.is_false(marked(button))
		put(button, 0, 1, VIAL)
		settle()
		assert.is_true(marked(button))
	end)

	it("keeps up with prices", function()
		local button = ready()
		wow.fire("MERCHANT_SHOW")
		settle()
		prices[VIAL] = 9000
		ns.Events.Fire(ns.Events.PRICES_UPDATED)
		settle()
		assert.is_false(marked(button))
	end)

	it("keeps up with prices found by searching at the AH, as the tooltip does", function()
		_G.Auctionator.Database.SetPrice = function(_, key, price) prices[tonumber(key)] = price end
		local button = ready()
		put(button, 0, 1, EARTHROOT)
		wow.fire("AUCTION_HOUSE_SHOW")
		settle()
		assert.is_true(marked(button))
		_G.Auctionator.Database:SetPrice(tostring(EARTHROOT), 1)   -- now worth less than a vendor pays
		assert.are.equal("vendor", ns.Advice.For(EARTHROOT).best.how)
		settle()
		assert.is_false(marked(button))
		wow.fire("AUCTION_HOUSE_CLOSED")
		wow.fire("AUCTION_HOUSE_SHOW")                    -- watched once, not again each time
		settle()
		_G.Auctionator.Database:SetPrice(tostring(EARTHROOT), 5000)
		settle()
		assert.is_true(marked(button))
	end)

	it("leaves the bank, other characters' bags and what vendors don't buy", function()
		local bank, other, worthless = newButton(-1, 1), newButton(0, 0), newButton(0, 2)
		for i, button in ipairs({ bank, other, worthless }) do frames[i] = { regionType = "ItemButton", region = button } end
		frames[4] = { regionType = "Button", region = wow.newFrame() }
		ns.BagMarks.Hook()
		put(bank, -1, 1, VIAL)
		put(other, 0, 0, VIAL)
		put(worthless, 0, 2, VIAL, true)
		wow.fire("MERCHANT_SHOW")
		settle()
		for _, button in ipairs({ bank, other, worthless }) do assert.is_false(marked(button)) end
	end)

	it("turns off and on with /pf vendor", function()
		local button = ready()
		wow.fire("MERCHANT_SHOW")
		settle()
		SlashCmdList.PROFITEER("vendor")
		assert.is_false(marked(button))
		SlashCmdList.PROFITEER("vendor")
		settle()
		assert.is_true(marked(button))
	end)

	it("does nothing without Baganator", function()
		_G.Baganator = nil
		assert.is_false(ns.BagMarks.Hook())
		wow.fire("MERCHANT_SHOW")
		settle()
	end)
end)
