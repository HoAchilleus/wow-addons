-- Shift-clicking an item in the profit browser, as elsewhere in the game: links
-- it in chat if you're typing there, otherwise searches for it at the auction
-- house.
--
-- The game's InsertLink does most of it: it puts the link in the open chat
-- box, or the name in the AH's own search box, and Auctionator searches for it
-- when its Shopping tab is showing. From another of the AH's tabs, the
-- Shopping tab is opened first.
local _, ns = ...

local ItemLink = {}
ns.ItemLink = ItemLink

-- Whether a click is one to link with (Shift, unless you've changed it).
function ItemLink.Wanted()
	if IsModifiedClick then return IsModifiedClick("CHATLINK") and true or false end
	return IsShiftKeyDown ~= nil and IsShiftKeyDown() and true or false
end

local function visible(frame)
	return frame ~= nil and frame:IsVisible()
end

local function typingInChat()
	local getActive = ChatFrameUtil and ChatFrameUtil.GetActiveWindow or ChatEdit_GetActiveWindow
	return getActive ~= nil and getActive() ~= nil
end

-- Links `item`, or searches for it. `name` stands in until the game has
-- loaded the item.
function ItemLink.Insert(item, name)
	local insert = ChatFrameUtil and ChatFrameUtil.InsertLink or ChatEdit_InsertLink
	if not (item and insert) then return false end
	local link = C_Item and C_Item.GetItemInfo and select(2, C_Item.GetItemInfo(item))
	if not typingInChat() and visible(AuctionHouseFrame) and not visible(AuctionatorShoppingFrame)
		and not visible(AuctionHouseFrame.SearchBar) and AuctionatorTabs_Shopping then
		AuctionatorTabs_Shopping:Click()
	end
	insert(link or name)
	return true
end
