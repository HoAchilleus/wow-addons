-- Feeds the ledger from the game:
--   auction house  from the mailbox, as you collect each mail: a purchase
--                  (buyer invoice), a sale's gold (seller invoice, after the
--                  cut), or an auction that came back (expired or cancelled).
--                  This catches every AH trade whatever window you use.
--   vendors        what you buy (BuyMerchantItem) and sell (using a bag item
--                  while a merchant is open).
--   crafting       each successful profession cast.
--   farming        your own loot messages: everything gathered and looted.
--   recipes        learning one at a trainer, or from a recipe item.
--   gold           each character's gold, and the total across them by day.
local _, ns = ...
local Ledger, Recipes, Seen, Store, AuctionatorSource = ns.Ledger, ns.Recipes, ns.Seen, ns.Store, ns.AuctionatorSource

local MailTaken = ns.MailTaken

local Trades = {}
ns.Trades = Trades

local sellPrice

-- What an item is worth: its AH price, or for things with none (grey loot,
-- soulbound gear), what a vendor pays.
function Trades.Worth(item)
	return AuctionatorSource.Price(item) or sellPrice(item)
end

local function context()
	return { t = time(), who = Store.CharacterKey(), market = Trades.Worth }
end

-- Passes on a recorded ledger event, announcing it (the browser refreshes).
local function recorded(event)
	if event then ns.Events.Fire(ns.Events.LEDGER_UPDATED, event) end
	return event
end

-- Some values are hidden from addons in combat; leave those alone.
local function secret(value)
	return issecretvalue ~= nil and issecretvalue(value)
end

local function itemFromLink(link)
	return link and tonumber(link:match("item:(%d+)"))
end

---------------------------------------------------------------------------
-- Item names: sale invoices only name the item.
---------------------------------------------------------------------------

local byName

-- Remembers an item's name, so a later invoice naming it can be matched.
function Trades.LearnName(item, name)
	if not item or not name or name == "" then return end
	local names = Ledger.DB().names or {}
	names[name] = item
	Ledger.DB().names = names
end

function Trades.ItemByName(name)
	if not name or name == "" then return nil end
	if not byName then
		byName = {}
		for id, row in pairs(ns.Data.Items) do byName[row[1]] = byName[row[1]] or id end
	end
	local learned = Ledger.DB().names
	return (learned and learned[name]) or byName[name]
end

---------------------------------------------------------------------------
-- Mail
---------------------------------------------------------------------------

-- Turns one of the game's format strings into a pattern capturing its %s
-- (as .+) and %d (as digits): "You receive loot: %sx%d." ->
-- "^You receive loot: (.+)x(%d+)%.$".
function Trades.Pattern(format)
	if type(format) ~= "string" then return nil end
	local escaped = format:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1")
	escaped = escaped:gsub("%%s", "(.+)"):gsub("%%d", "(%%d+)")
	return "^" .. escaped .. "$"
end
local subjectPattern = Trades.Pattern

-- What a sale was when its invoice has no name (the game may still be loading
-- the item): from the mail's subject, or else its price.
local function soldItem(subject, n, bid)
	local pattern = Trades.Pattern(AUCTION_SOLD_MAIL_SUBJECT)
	local name = pattern and subject and subject:match(pattern)
	local item = name and (Trades.ItemByName(name) or Trades.ItemByName(name:match("^(.-) %(%d+%)$")))
	return item or Ledger.GuessSold(n, (bid or 0) / n, AuctionatorSource.Price)
end

-- Asks for each invoice as the mail arrives, so the game has the items' names
-- by the time the mail is collected.
function Trades.LoadInvoices()
	if not (GetInboxNumItems and GetInboxInvoiceInfo) then return end
	for index = 1, GetInboxNumItems() do GetInboxInvoiceInfo(index) end
end

local MAX_ATTACHMENTS = 16
local LAST_BAG = 5   -- 0 the backpack, 1-4 bags, 5 the reagent bag

-- The item, count and name of a mail's attachments, the one at `slot` or all,
-- and the slots they're in. `newOnly` leaves out any already recorded.
local function attached(index, slot, newOnly)
	local item, count, name, slots = nil, 0, nil, {}
	for a = slot or 1, slot or ATTACHMENTS_MAX_RECEIVE or MAX_ATTACHMENTS do
		local itemName, id, _, n = GetInboxItem(index, a)
		if id and (not newOnly or MailTaken.IsNew(index, a)) then
			item, name, count = item or id, name or itemName, count + (n or 1)
			slots[#slots + 1] = a
		end
	end
	return item, count, name, slots
end

-- AH mail is kept this many days: from how long a sale's mail has left, when
-- it arrived, which is when the item sold.
Trades.AH_MAIL_DAYS = 30

-- When the mail with `daysLeft` (fractional) arrived, or nil. The game gives
-- most AH mail (anything that stacks) the full 30 days however old it is,
-- which says nothing.
function Trades.ArrivedAt(daysLeft, now)
	if type(daysLeft) ~= "number" or daysLeft <= 0 or daysLeft >= Trades.AH_MAIL_DAYS then return nil end
	return math.floor(now - (Trades.AH_MAIL_DAYS - daysLeft) * 86400 + 0.5)
end

-- What's in the mail at `index`, read before it's collected. `taking` is
-- "money", "item" (the attachment at `slot`) or "all". Asking again for what's
-- already recorded, as it's still in the mail, records nothing.
function Trades.OnCollect(index, taking, slot)
	local _, _, sender, subject, money, _, daysLeft, hasItem = GetInboxHeaderInfo(index)
	local invoiceType, itemName, _, bid, _, _, consignment, _, _, _, count = GetInboxInvoiceInfo(index)
	-- Gold from another of your characters: your gold, moved.
	if not invoiceType and taking ~= "item" and (money or 0) > 0 and not secret(sender)
		and Store.IsOwnCharacter(sender) then
		ns.Money.Evidence(ns.Money.ALTS, money)
	end
	local attachment, taken, inMail, attachmentName, slots
	if hasItem then
		attachment, taken, attachmentName, slots = attached(index, taking == "item" and (slot or 1) or nil, true)
		inMail = select(2, attached(index))
		Trades.LearnName(attachment, attachmentName)
	end
	local ctx = context()
	local function markItems()
		for _, a in ipairs(slots) do MailTaken.Mark(index, a) end
	end

	if invoiceType == "seller" and taking ~= "item" and (money or 0) > 0 then
		if not MailTaken.IsNew(index, "money") then return nil end
		local n, proceeds = count or 1, (bid or 0) - (consignment or 0)
		-- The mail's gold is the proceeds and the deposit back.
		local function sold(event)
			if event and money > proceeds then event.deposit = money - proceeds end
			if event then
				event.soldAt = Trades.ArrivedAt(daysLeft, ctx.t)
				MailTaken.Mark(index, "money")
			end
			return recorded(event)
		end
		local item
		if itemName and itemName ~= "" then
			item = Trades.ItemByName(itemName)
		else
			item = soldItem(subject, n, bid)
			if not item then return sold(Ledger.SellUnknown(ctx, "sell_ah", n, proceeds)) end
		end
		if item then return sold(Ledger.Sell(ctx, "sell_ah", item, n, proceeds)) end
	elseif invoiceType == "buyer" and taking ~= "money" and hasItem then
		-- The invoice is for everything bought, which may come as several
		-- stacks: pay for the ones taken now.
		if attachment then
			local bought = math.max(count or 0, inMail)
			local paid = math.floor((bid or 0) * taken / bought + 0.5)
			markItems()
			return recorded(Ledger.Buy(ctx, "buy_ah", attachment, taken, paid))
		end
	elseif not invoiceType and taking ~= "money" and hasItem and attachment and subject then
		for kind, format in pairs({ expired = AUCTION_EXPIRED_MAIL_SUBJECT, cancelled = AUCTION_REMOVED_MAIL_SUBJECT }) do
			local pattern = subjectPattern(format)
			if pattern and subject:match(pattern) then
				markItems()
				return recorded(Ledger.Returned(ctx, kind, attachment, taken))
			end
		end
	end
	return nil
end

-- Gold sent to another of your characters, postage and all: your gold, moved.
-- Without the amount (sent from the Send button, before it's set), any gold
-- going out at the mailbox just then.
function Trades.OnSendMail(recipient)
	if secret(recipient) or not Store.IsOwnCharacter(recipient) then return end
	local money = GetSendMailMoney and GetSendMailMoney() or 0
	if money > 0 then
		ns.Money.Evidence(ns.Money.ALTS, -(money + (GetSendMailPrice and GetSendMailPrice() or 0)))
	else
		ns.Money.Evidence(ns.Money.ALTS)
	end
end

-- Calls `before` with a function's arguments before it runs: for functions
-- that change what they act on (a mail collected, a buyback bought), so it's
-- read first. Only for ones that aren't protected.
local function wrap(container, name, before)
	local original = container and container[name]
	if type(original) ~= "function" then return end
	container[name] = function(...)
		pcall(before, ...)
		return original(...)
	end
end

local function wrapMail()
	wrap(_G, "TakeInboxMoney", function(index) Trades.OnCollect(index, "money") end)
	wrap(_G, "TakeInboxItem", function(index, slot) Trades.OnCollect(index, "item", slot) end)
	wrap(_G, "AutoLootMailItem", function(index) Trades.OnCollect(index, "all") end)
	wrap(_G, "SendMail", function(recipient) Trades.OnSendMail(recipient) end)
end

---------------------------------------------------------------------------
-- Vendors
---------------------------------------------------------------------------

function Trades.OnMerchantBuy(index, quantity)
	local item = GetMerchantItemID(index)
	if not item then return nil end
	local price, stack, currency
	if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
		local info = C_MerchantFrame.GetItemInfo(index)
		if not info then return nil end
		price, stack, currency = info.price, info.stackCount, info.hasExtendedCost
	else
		local _, _, p, s, _, _, _, extended = GetMerchantItemInfo(index)
		price, stack, currency = p, s, extended
	end
	if currency or not price or price <= 0 then return nil end
	stack = math.max(1, stack or 1)
	local n = quantity or stack
	return recorded(Ledger.Buy(context(), "buy_vendor", item, n, price / stack * n))
end

-- Buying back something you sold: bought again, at what you sold it for.
function Trades.OnBuyback(index)
	local item = itemFromLink(GetBuybackItemLink(index))
	local _, _, price, quantity = GetBuybackItemInfo(index)
	if not item or not price or price <= 0 then return nil end
	return recorded(Ledger.Buy(context(), "buy_vendor", item, math.max(1, quantity or 1), price))
end

-- The merchant's Sell junk button: sells every grey item in your bags.
local POOR = 0
function Trades.OnSellJunk()
	local sold = {}
	for bag = 0, LAST_BAG do
		for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
			local info = C_Container.GetContainerItemInfo(bag, slot)
			if info and info.quality == POOR then sold[#sold + 1] = Trades.OnUseContainerItem(bag, slot) end
		end
	end
	return sold
end

local function merchantOpen()
	return MerchantFrame ~= nil and MerchantFrame:IsShown()
end

function sellPrice(item)
	local info = Recipes.Item(item)
	if info and info.vendorSell then return info.vendorSell end
	if C_Item and C_Item.GetItemInfo then
		local price = select(11, C_Item.GetItemInfo(item))
		if price and price > 0 then return price end
	end
	return nil
end

-- Using a bag item at a merchant sells it.
function Trades.OnUseContainerItem(bag, slot)
	if not merchantOpen() then return nil end
	local info = C_Container.GetContainerItemInfo(bag, slot)
	if not info or not info.itemID or info.hasNoValue then return nil end
	Trades.LearnName(info.itemID, info.hyperlink and info.hyperlink:match("%[(.-)%]"))
	local price = sellPrice(info.itemID)
	if not price or price <= 0 then return nil end
	local n = info.stackCount or 1
	return recorded(Ledger.Sell(context(), "sell_vendor", info.itemID, n, price * n))
end

---------------------------------------------------------------------------
-- Crafting and farming
---------------------------------------------------------------------------

function Trades.OnSpellcast(unit, spell)
	if unit ~= "player" or secret(spell) then return nil end
	local recipe = Recipes.Get(spell)
	if not recipe then return nil end
	return recorded(Ledger.Craft(context(), recipe, math.floor(Seen.Yield(recipe) + 0.5)))
end

local lootPattern = Trades.Pattern

-- A quest's reward comes as "You receive item", which buying and mail do too:
-- counted only just after handing a quest in.
local REWARD_WINDOW = 3
local rewardUntil = 0

local function matchLoot(text, multipleFormat, singleFormat)
	local multiple = lootPattern(multipleFormat)
	local link, n
	if multiple then link, n = text:match(multiple) end
	if not link then
		local single = lootPattern(singleFormat)
		link, n = single and text:match(single), 1
	end
	return link, n
end

function Trades.OnLoot(text)
	if type(text) ~= "string" or secret(text) then return nil end
	local reward = false
	local link, n = matchLoot(text, LOOT_ITEM_SELF_MULTIPLE, LOOT_ITEM_SELF)
	if not link and GetTime() < rewardUntil then
		link, n = matchLoot(text, LOOT_ITEM_PUSHED_SELF_MULTIPLE, LOOT_ITEM_PUSHED_SELF)
		reward = link ~= nil
	end
	local item = itemFromLink(link)
	if not item then return nil end
	Trades.LearnName(item, link:match("%[(.-)%]"))
	local ctx = context()
	local session = ns.Sessions.For(reward and "quest" or "loot")
	ctx.session = session and session.id
	return recorded(Ledger.Farm(ctx, item, tonumber(n) or 1))
end

local function rewardsNow() rewardUntil = GetTime() + REWARD_WINDOW end
for _, event in ipairs({ "QUEST_COMPLETE", "QUEST_TURNED_IN", "QUEST_FINISHED" }) do
	ns.Events.On(event, rewardsNow)
end

---------------------------------------------------------------------------
-- Learning recipes
---------------------------------------------------------------------------

-- Buying a recipe from a trainer.
function Trades.OnTrainerBuy(index)
	local item = itemFromLink(GetTrainerServiceItemLink(index))
	local recipe = item and Recipes.ByItem(item)[1]
	local fee = GetTrainerServiceCost(index)
	if not recipe or not fee or fee <= 0 then return nil end
	return recorded(Ledger.LearnAtTrainer(context(), recipe, fee))
end

-- A recipe just learned: if from a recipe item the ledger holds, its cost.
function Trades.OnRecipeLearned(spell)
	if secret(spell) then return nil end
	local recipe = Recipes.Get(spell)
	local item = recipe and Recipes.TaughtBy(spell)
	if not item then return nil end
	return recorded(Ledger.LearnFromItem(context(), recipe, item))
end

---------------------------------------------------------------------------
-- Gold on your characters
---------------------------------------------------------------------------

-- Notes this character's gold, and the total across your characters for
-- today (ProfiteerDB.gold = { [day] = copper }), for gold over time.
function Trades.RecordGold()
	if not GetMoney then return nil end
	Store.Character().money = GetMoney()
	local total = 0
	for _, char in pairs(ProfiteerDB.characters) do total = total + (char.money or 0) end
	ProfiteerDB.gold = ProfiteerDB.gold or {}
	ProfiteerDB.gold[Store.Today()] = total
	return total
end

---------------------------------------------------------------------------
-- Set up
---------------------------------------------------------------------------

-- Hooks the game's functions; safe to call again (each is hooked once).
local hooked = {}
function Trades.Init()
	if not hooked.mail then
		hooked.mail = true
		wrapMail()
	end
	if BuyMerchantItem and not hooked.merchant then
		hooked.merchant = true
		hooksecurefunc("BuyMerchantItem", Trades.OnMerchantBuy)
		wrap(_G, "BuybackItem", function(index) Trades.OnBuyback(index) end)
		wrap(C_MerchantFrame, "SellAllJunkItems", function() Trades.OnSellJunk() end)
	end
	if BuyTrainerService and not hooked.trainer then
		hooked.trainer = true
		hooksecurefunc("BuyTrainerService", Trades.OnTrainerBuy)
	end
	if C_Container and C_Container.UseContainerItem and not hooked.bags then
		hooked.bags = true
		hooksecurefunc(C_Container, "UseContainerItem", Trades.OnUseContainerItem)
	end
end

local Events = ns.Events
Events.OnLoad(Trades.Init)
-- The mail window's Send button, in case its sending doesn't go through the
-- SendMail wrapped above.
Events.On("PLAYER_LOGIN", function()
	if SendMailMailButton and SendMailMailButton.HookScript and SendMailNameEditBox then
		SendMailMailButton:HookScript("PreClick", function()
			Trades.OnSendMail(SendMailNameEditBox:GetText())
		end)
	end
end)
Events.On("PLAYER_LOGIN", function() Trades.RecordGold() end)
Events.On("PLAYER_MONEY", function() Trades.RecordGold() end)
Events.On("UNIT_SPELLCAST_SUCCEEDED", function(unit, _, spell) Trades.OnSpellcast(unit, spell) end)
Events.On("MAIL_INBOX_UPDATE", function() Trades.LoadInvoices() end)
Events.On("CHAT_MSG_LOOT", function(text) Trades.OnLoot(text) end)
Events.On("NEW_RECIPE_LEARNED", function(spell) Trades.OnRecipeLearned(spell) end)
