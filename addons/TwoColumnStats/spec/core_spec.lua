local wow = require("wow")
local loadAddon = require("addon")

-- A minimal character window: the right pane, the game's stats pane and its
-- scrolling list.
local function characterFrame()
	local frame = wow.newFrame("CharacterFrame")
	frame.RightPaneHost = wow.newFrame(nil, frame)
	frame.RightPaneHost:SetWidth(233)
	local stats = wow.newFrame("CharacterStatsPaneScrollBox", frame.RightPaneHost)
	stats.ScrollBox = wow.newFrame(nil, stats)
	stats.ScrollBar = wow.newFrame(nil, stats)
	frame.IsRightPaneCollapsed = function() return false end
	frame.UpdateSize = function() end
	return frame
end

describe("TwoColumnStats", function()
	local ns, frame

	local function login()
		wow.fire("ADDON_LOADED", "TwoColumnStats")
		wow.fire("PLAYER_LOGIN")
		wow.runTimers()
	end

	before_each(function()
		wow.reset({ CHARACTER_FRAME_WIDTH = 540, CHARACTER_FRAME_COLLAPSED_WIDTH = 300 })
		wow.track("TwoColumnStatsDB", "SLASH_TWOCOLUMNSTATS1", "CharacterFrame", "CharacterStatsPaneScrollBox")
		frame = characterFrame()
		ns = loadAddon("TwoColumnStats")
	end)

	it("registers /tcs", function()
		assert.are.equal("/tcs", SLASH_TWOCOLUMNSTATS1)
		assert.is_function(SlashCmdList.TWOCOLUMNSTATS)
	end)

	it("defaults to enabled", function()
		wow.fire("ADDON_LOADED", "TwoColumnStats")
		assert.is_true(TwoColumnStatsDB.enabled)
	end)

	it("keeps a saved setting", function()
		_G.TwoColumnStatsDB = { enabled = false }
		wow.fire("ADDON_LOADED", "TwoColumnStats")
		assert.is_false(TwoColumnStatsDB.enabled)
	end)

	it("ignores other addons loading", function()
		wow.fire("ADDON_LOADED", "SomethingElse")
		assert.is_nil(TwoColumnStatsDB)
	end)

	describe("after login", function()
		before_each(login)

		it("creates the panel over the stats pane", function()
			local panel = ns.Panel.Frame()
			assert.are.equal(CharacterStatsPaneScrollBox, panel:GetParent())
			assert.is_true(panel:IsShown())
		end)

		it("widens the window and pane", function()
			assert.are.equal(540 + ns.Config.EXTRA_WIDTH, frame._width)
			assert.are.equal(233 + ns.Config.EXTRA_WIDTH, frame.RightPaneHost._width)
		end)

		it("hides the game's own list", function()
			assert.are.equal(0, CharacterStatsPaneScrollBox.ScrollBox:GetAlpha())
		end)

		it("/tcs turns it off and puts everything back", function()
			SlashCmdList.TWOCOLUMNSTATS("")
			assert.is_false(TwoColumnStatsDB.enabled)
			assert.is_false(ns.Panel.Frame():IsShown())
			assert.are.equal(540, frame._width)
			assert.are.equal(233, frame.RightPaneHost._width)
			assert.are.equal(1, CharacterStatsPaneScrollBox.ScrollBox:GetAlpha())
			assert.matches("off", wow.printed[#wow.printed])
		end)

		it("/tcs again turns it back on", function()
			SlashCmdList.TWOCOLUMNSTATS("")
			SlashCmdList.TWOCOLUMNSTATS("")
			assert.is_true(TwoColumnStatsDB.enabled)
			assert.are.equal(540 + ns.Config.EXTRA_WIDTH, frame._width)
			assert.matches("on", wow.printed[#wow.printed])
		end)

		it("goes back to normal width when the stats pane closes", function()
			CharacterStatsPaneScrollBox:Hide()
			assert.are.equal(540, frame._width)
		end)

		describe("when another addon adds a row above the stats", function()
			local list

			-- Like GearQuestForever: push the game's list down to make room.
			local function pushList(drop)
				list:ClearAllPoints()
				list:SetPoint("TOPLEFT", CharacterStatsPaneScrollBox, "TOPLEFT", 10, -8 - drop)
				list:SetPoint("BOTTOMRIGHT", CharacterStatsPaneScrollBox, "BOTTOMRIGHT", -30, 30)
			end

			local function panelTop()
				local panel = ns.Panel.Frame()
				assert.are.equal(2, panel:GetNumPoints())
				local point, _, _, _, y = panel:GetPoint(1)
				assert.are.equal("TOPLEFT", point)
				return y
			end

			before_each(function() list = CharacterStatsPaneScrollBox.ScrollBox end)

			it("moves the panel down to leave room for it", function()
				pushList(25)
				assert.are.equal(-25, panelTop())
			end)

			it("moves back up when the row goes away", function()
				pushList(25)
				pushList(0)
				assert.are.equal(0, panelTop())
			end)

			describe("and so does a second one we can't read", function()
				local taco, quest

				local function addRow(y, height)
					local row = wow.newFrame(nil, CharacterStatsPaneScrollBox)
					row:SetHeight(height)
					row:SetPoint("TOPLEFT", CharacterStatsPaneScrollBox, "TOPLEFT", 10, y)
					row:SetPoint("TOPRIGHT", CharacterStatsPaneScrollBox, "TOPRIGHT", -14, y)
					return row
				end

				local function rowTop(row)
					assert.are.equal(2, row:GetNumPoints())
					local _, _, _, _, left = row:GetPoint(1)
					local _, _, _, _, right = row:GetPoint(2)
					assert.are.equal(left, right)
					return left
				end

				-- The sizes TacoTip and GearQuestForever use.
				before_each(function()
					taco = addRow(-6, 44)
					pushList(46)
					quest = addRow(-8, 23)
					pushList(25)
				end)

				it("stacks the rows, with the panel below both", function()
					assert.are.equal(-6, rowTop(taco))
					assert.are.equal(-52, rowTop(quest))
					assert.are.equal(-69, panelTop())
				end)

				it("gives the same result whichever addon goes last", function()
					pushList(46)
					pushList(25)
					pushList(46)
					wow.runTimers()
					assert.are.equal(-52, rowTop(quest))
					assert.are.equal(-69, panelTop())
				end)

				it("closes the gap when one goes away", function()
					taco:Hide()
					pushList(0)
					assert.are.equal(-8, rowTop(quest))
					assert.are.equal(-25, panelTop())
				end)

				it("notices a row shown just after the list was pushed", function()
					taco:Hide()
					pushList(0)
					wow.runTimers()
					pushList(46)
					taco:Show()
					wow.runTimers()
					assert.are.equal(-52, rowTop(quest))
					assert.are.equal(-69, panelTop())
				end)

				it("/tcs puts the rows back, and stacks them again", function()
					SlashCmdList.TWOCOLUMNSTATS("")
					assert.are.equal(-8, rowTop(quest))
					pushList(46)
					assert.are.equal(-8, rowTop(quest))
					SlashCmdList.TWOCOLUMNSTATS("")
					assert.are.equal(-52, rowTop(quest))
				end)

				it("leaves frames that aren't rows alone", function()
					local cover = addRow(0, 400)
					pushList(25)
					assert.are.equal(0, rowTop(cover))
					assert.are.equal(-69, panelTop())
				end)
			end)
		end)

		describe("with TacoTip and GearQuestForever", function()
			local host, taco, quest, hovered

			local function text(row, value, color, ...)
				local fs = row:CreateFontString()
				fs:SetText(value)
				fs:SetPoint(...)
				fs.GetTextColor = function(self) return unpack(self._textColor) end
				fs:SetTextColor(unpack(color))
				return fs
			end

			local function hover(owner, name)
				owner:SetScript("OnEnter", function(self) hovered = { name = name, owner = self } end)
				owner:SetScript("OnLeave", function() hovered = nil end)
			end

			local function newRow(y, height)
				local row = wow.newFrame(nil, host)
				row:SetHeight(height)
				row:SetPoint("TOPLEFT", host, "TOPLEFT", 10, y)
				row:SetPoint("TOPRIGHT", host, "TOPRIGHT", -14, y)
				return row
			end

			local function push(y)
				host.ScrollBox:ClearAllPoints()
				host.ScrollBox:SetPoint("TOPLEFT", host, "TOPLEFT", 10, y)
			end

			-- The Gear rows as "label value" strings, and the frames.
			local function gear()
				local texts, rows = {}, {}
				for _, child in ipairs({ ns.Panel.Frame():GetChildren() }) do
					if child.line and child:IsShown() then
						texts[#texts + 1] = child.Label:GetText() .. " " .. child.Value:GetText()
						rows[#rows + 1] = child
					end
				end
				return texts, rows
			end

			local function headers()
				local titles = {}
				for _, child in ipairs({ ns.Panel.Frame():GetChildren() }) do
					if child.Title and child:IsShown() then titles[#titles + 1] = child.Title:GetText() end
				end
				return titles
			end

			local GOLD, BLUE = { 1, 0.82, 0 }, { 0, 0.4, 0.9 }

			before_each(function()
				host = CharacterStatsPaneScrollBox
				hovered = nil
				taco = newRow(-6, 44)
				text(taco, "Item Level", GOLD, "TOPLEFT", taco, "TOPLEFT", 4, -2)
				text(taco, "61", BLUE, "TOPRIGHT", taco, "TOPRIGHT", -4, -1)
				text(taco, "GearScore", GOLD, "TOPLEFT", taco, "TOPLEFT", 4, -22)
				taco.score = text(taco, "771", BLUE, "TOPRIGHT", taco, "TOPRIGHT", -4, -21)
				for name, y in pairs({ ilvl = 0, gs = -22 }) do
					local hit = wow.newFrame(nil, taco)
					hit:SetPoint("TOPLEFT", taco, "TOPLEFT", 0, y)
					hover(hit, name)
				end
				push(-54)

				quest = newRow(-8, 23)
				quest.text = text(quest, "GearQuest Score: |cffa335ee64/100|r (Restoration)", GOLD,
					"LEFT", quest, "LEFT", 6, 0)
				hover(quest, "quest")
				push(-33)
				wow.runTimers()
			end)

			it("shows them as a Gear category, first", function()
				assert.are.same({ "Item Level: 61", "GearScore: 771", "GearQuest Score: |cffa335ee64/100|r" }, (gear()))
				assert.are.equal("Gear", headers()[1])
			end)

			it("hides their own rows and keeps the columns at the top", function()
				assert.are.equal(0, taco:GetAlpha())
				assert.are.equal(0, quest:GetAlpha())
				assert.are.equal(0, (select(5, ns.Panel.Frame():GetPoint(1))))
			end)

			it("uses the addon's value colour", function()
				local _, rows = gear()
				assert.are.same(BLUE, { unpack(rows[2].Value._textColor, 1, 3) })
			end)

			it("follows new values, in combat too", function()
				wow.inCombat = true
				taco.score:SetText("800")
				quest.text:SetText("GearQuest Score: ...")
				wow.runTimers()
				assert.are.same({ "Item Level: 61", "GearScore: 800", "GearQuest Score: ..." }, (gear()))
			end)

			it("keeps the part in brackets when it fits", function()
				quest.text:SetText("Score: 5 (Holy)")
				wow.runTimers()
				assert.are.equal("Score: 5 (Holy)", gear()[3])
			end)

			it("shows the addons' own tooltips", function()
				local added
				_G.GameTooltip = { AddLine = function(_, line) added = line end, Show = function() end }
				wow.track("GameTooltip")
				local _, rows = gear()
				for i, name in ipairs({ "ilvl", "gs", "quest" }) do
					rows[i]:_RunScript("OnEnter")
					assert.are.equal(name, hovered.name)
					rows[i]:_RunScript("OnLeave")
					assert.is_nil(hovered)
				end
				assert.are.equal("Restoration", added)   -- didn't fit in the row
				_G.GameTooltip = nil
			end)

			it("drops a row its addon hides, and the category with the last one", function()
				taco:Hide()
				wow.runTimers()
				assert.are.equal(1, #gear())
				quest:Hide()
				wow.runTimers()
				assert.are.equal(0, #gear())
				for _, title in ipairs(headers()) do assert.are_not.equal("Gear", title) end
			end)

			it("/tcs gives them back, and takes them again", function()
				SlashCmdList.TWOCOLUMNSTATS("")
				assert.are.equal(1, taco:GetAlpha())
				taco.score:SetText("800")
				wow.runTimers()
				assert.are.equal(1, taco:GetAlpha())
				SlashCmdList.TWOCOLUMNSTATS("")
				assert.are.equal(0, taco:GetAlpha())
				assert.are.equal("GearScore: 800", gear()[2])
			end)

			it("leaves a row it can't read above the columns", function()
				local other = newRow(-8, 23)
				text(other, "Hello", GOLD, "LEFT", other, "LEFT", 6, 0)
				push(-33)
				assert.are.equal(1, other:GetAlpha())
				assert.are.equal(3, #gear())
				assert.are.equal(-25, (select(5, ns.Panel.Frame():GetPoint(1))))
			end)
		end)

		it("leaves room for a row that was added before login", function()
			local list = CharacterStatsPaneScrollBox.ScrollBox
			list:SetPoint("TOPLEFT", CharacterStatsPaneScrollBox, "TOPLEFT", 10, -33)
			ns = loadAddon("TwoColumnStats")
			ns.Core.Setup()
			local _, _, _, _, y = ns.Panel.Frame():GetPoint(1)
			assert.are.equal(-25, y)
		end)

		describe("when another addon resizes the window", function()
			-- Like ReputationGuide: after the game updates the window's size,
			-- set it back to the game's own width.
			local function addRepGuideStyleHook()
				hooksecurefunc(CharacterFrame, "UpdateSize", function()
					if math.abs(CharacterFrame:GetWidth() - 540) > 0.5 then CharacterFrame:SetWidth(540) end
				end)
			end

			it("keeps the extra room while the two columns show", function()
				addRepGuideStyleHook()
				CharacterFrame:UpdateSize()
				assert.are.equal(540 + ns.Config.EXTRA_WIDTH, frame._width)
			end)

			it("lets it resize the window on other tabs", function()
				CharacterStatsPaneScrollBox:Hide()
				CharacterFrame:SetWidth(300)
				assert.are.equal(300, frame._width)
			end)

			it("lets it resize the window when turned off", function()
				SlashCmdList.TWOCOLUMNSTATS("")
				addRepGuideStyleHook()
				CharacterFrame:UpdateSize()
				assert.are.equal(540, frame._width)
			end)
		end)

		it("/tcs debug asks for the window when it has no position", function()
			SlashCmdList.TWOCOLUMNSTATS("debug")
			assert.matches("open the character window first", wow.printed[#wow.printed])
		end)

		it("lays the stats out in two columns", function()
			PAPERDOLL_STATINFO.HEALTH = { updateFunc = function(row) row.Value:SetText("1,769") end }
			_G.PAPERDOLL_STATCATEGORIES = {
				{ categoryName = "General", stats = { { stat = "HEALTH" } } },
			}
			ns.Panel.Refresh()
			local shown = 0
			for _, child in ipairs({ ns.Panel.Frame():GetChildren() }) do
				if child.Value and child:IsShown() then shown = shown + 1 end
			end
			assert.are.equal(1 + 5, shown)   -- health plus five resistances
		end)

		it("refreshes once for a burst of events", function()
			local refreshes = 0
			local refresh = ns.Panel.Refresh
			ns.Panel.Refresh = function() refreshes = refreshes + 1 end
			wow.fire("UNIT_AURA", "player")
			wow.fire("PLAYER_EQUIPMENT_CHANGED")
			wow.runTimers()
			ns.Panel.Refresh = refresh
			assert.are.equal(1, refreshes)
		end)
	end)

	describe("with the window closed at login", function()
		local health

		-- The row showing health, if there is one.
		local function healthRow()
			for _, child in ipairs({ ns.Panel.Frame():GetChildren() }) do
				if child.statDef and child.statDef.stat == "HEALTH" and child:IsShown() then return child end
			end
		end

		-- Opening the window shows the panel inside it, which runs its OnShow.
		local function openWindow()
			frame:Show()
			ns.Panel.Frame():_RunScript("OnShow")
		end

		before_each(function()
			health = "1,769"
			-- Like the game in combat, refuse to give the value to addons.
			PAPERDOLL_STATINFO.HEALTH = { updateFunc = function(row)
				if wow.inCombat then error("secret value") end
				row.Value:SetText(health)
			end }
			_G.PAPERDOLL_STATCATEGORIES = {
				{ categoryName = "General", stats = { { stat = "HEALTH" } } },
			}
			frame:Hide()
			login()
		end)

		it("reads the stats at login, before the window is opened", function()
			assert.is_false(ns.Panel.Frame():IsVisible())
			assert.are.equal("1,769", healthRow().Value:GetText())
		end)

		it("shows them when the window is first opened in combat", function()
			wow.inCombat = true
			openWindow()
			assert.are.equal("1,769", healthRow().Value:GetText())
		end)

		it("keeps them up to date while closed", function()
			health = "2,000"
			wow.fire("PLAYER_EQUIPMENT_CHANGED")
			wow.runTimers()
			assert.are.equal("2,000", healthRow().Value:GetText())
		end)

		it("takes a last reading as combat starts", function()
			health = "2,100"
			wow.fire("PLAYER_REGEN_DISABLED")
			wow.inCombat = true
			openWindow()
			assert.are.equal("2,100", healthRow().Value:GetText())
		end)

		it("keeps the last reading through events in combat", function()
			wow.inCombat = true
			wow.fire("UNIT_AURA", "player")
			wow.fire("PLAYER_REGEN_DISABLED")
			wow.runTimers()
			openWindow()
			assert.are.equal("1,769", healthRow().Value:GetText())
		end)

		it("resizes the rows if the pane had no size yet when they were built", function()
			local before = healthRow():GetHeight()
			ns.Panel.Frame():SetHeight(600)
			wow.inCombat = true
			openWindow()
			assert.is_true(healthRow():GetHeight() > before)
			assert.are.equal("1,769", healthRow().Value:GetText())
		end)

		it("doesn't read stats while turned off", function()
			SlashCmdList.TWOCOLUMNSTATS("")
			health = "2,000"
			wow.fire("PLAYER_EQUIPMENT_CHANGED")
			wow.runTimers()
			assert.are.equal("1,769", healthRow().Value:GetText())
		end)
	end)
end)
