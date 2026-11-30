-- The event bus and the details sheet, the pieces everything else builds on.
local wow = require("wow")
local loadAddon = require("addon")

describe("Profiteer events", function()
	local Events

	before_each(function()
		wow.reset()
		Events = loadAddon("Profiteer", { "Core/Events.lua" }).Events
	end)

	it("runs load listeners in order once the addon's saved variables load", function()
		local order = {}
		Events.OnLoad(function() order[#order + 1] = "first" end)
		Events.OnLoad(function() order[#order + 1] = "second" end)
		wow.fire("ADDON_LOADED", "SomeOtherAddon")
		assert.are.same({}, order)
		wow.fire("ADDON_LOADED", "Profiteer")
		assert.are.same({ "first", "second" }, order)
	end)

	it("passes game events to every listener", function()
		local got = {}
		Events.On("MERCHANT_SHOW", function(a) got[#got + 1] = "one " .. a end)
		Events.On("MERCHANT_SHOW", function(a) got[#got + 1] = "two " .. a end)
		wow.fire("MERCHANT_SHOW", "x")
		assert.are.same({ "one x", "two x" }, got)
	end)

	it("fires its own events without registering them with the game", function()
		local got
		Events.On(Events.LEDGER_UPDATED, function(event) got = event end)
		Events.Fire(Events.LEDGER_UPDATED, "trade")
		assert.are.equal("trade", got)
	end)

	it("keeps going when one listener fails, reporting the error", function()
		local reported, ran = {}, false
		_G.geterrorhandler = function() return function(err) reported[#reported + 1] = err end end
		wow.track("geterrorhandler")
		Events.On("MERCHANT_SHOW", function() error("broken") end)
		Events.On("MERCHANT_SHOW", function() ran = true end)
		wow.fire("MERCHANT_SHOW")
		assert.is_true(ran)
		assert.are.equal(1, #reported)
		assert.matches("broken", reported[1])
	end)
end)

describe("Profiteer sheet", function()
	local Sheet

	before_each(function()
		Sheet = loadAddon("Profiteer", { "Model/Sheet.lua" }).Sheet
	end)

	it("reads as plain lines", function()
		local sheet = Sheet.New("Arcanite Bar", 2):Subtitle("Alchemy · makes 1")
		sheet:Header("Profit")
		sheet:Row("Profit", "12g", { tone = "good", big = true, note = "40%" })
		sheet:Row("Cost", "30g")
		sheet:Note("Not seen in the game yet", "bad")
		assert.are.same({ "Arcanite Bar", "Alchemy · makes 1", "[Profit]", "Profit: 12g (40%)", "Cost: 30g",
			"Not seen in the game yet" }, sheet:Text())
	end)

	it("tones money by its sign", function()
		assert.are.same({ "good", "bad" }, { Sheet.Tone(5), Sheet.Tone(-5) })
		assert.is_nil(Sheet.Tone(0))
		assert.is_nil(Sheet.Tone(nil))
	end)
end)
