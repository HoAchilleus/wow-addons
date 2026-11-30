-- What vendors charge. The recipe data knows the usual vendor reagents;
-- every merchant you open adds to that (and keeps prices current, including
-- reputation discounts).
local _, ns = ...

local Vendor = {}
ns.Vendor = Vendor

-- One merchant slot as { item, price (for the stack), stack, limited,
-- currency }, from either the modern or the older merchant API.
local function slot(i)
	local item = GetMerchantItemID(i)
	if not item then return nil end
	if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
		local info = C_MerchantFrame.GetItemInfo(i)
		if not info then return nil end
		return {
			item = item, price = info.price, stack = info.stackCount,
			limited = info.numAvailable and info.numAvailable >= 0, currency = info.hasExtendedCost,
		}
	end
	local _, _, price, stack, numAvailable, _, _, extendedCost = GetMerchantItemInfo(i)
	return {
		item = item, price = price, stack = stack,
		limited = numAvailable and numAvailable >= 0, currency = extendedCost,
	}
end

-- Reads the open merchant into `prices` ([item] = { price, limited, time }).
-- Items that cost currency or tokens are skipped. Returns the items read.
function Vendor.ScanMerchant(prices, now)
	local items = {}
	for i = 1, GetMerchantNumItems() or 0 do
		local s = slot(i)
		if s and not s.currency and s.price and s.price > 0 then
			prices[s.item] = {
				price = s.price / math.max(1, s.stack or 1),
				limited = s.limited or nil,
				time = now,
			}
			items[#items + 1] = s.item
		end
	end
	return items
end

-- What a vendor charges for one, from a merchant you visited, then the
-- recipe data. `prices` is the learned table.
function Vendor.Buy(prices, item)
	local learned = prices[item]
	if learned then return learned.price end
	local info = ns.Recipes.Item(item)
	return info and info.vendorBuy
end

-- Opening a merchant: learn its prices, and note recipes whose recipe item
-- it sells as real.
local function onMerchant()
	local items = Vendor.ScanMerchant(ProfiteerDB.vendor, time())
	local day = ns.Store.Today()
	for _, item in ipairs(items) do ns.Seen.MarkRecipeItem(item, "vendor", day) end
end
ns.Events.On("MERCHANT_SHOW", onMerchant)
ns.Events.On("MERCHANT_UPDATE", onMerchant)
