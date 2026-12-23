-- What's been taken from the mailbox but is still in it, so nothing is
-- recorded twice: a mail keeps its gold and items until the server answers,
-- and mail addons (or you) may ask again meanwhile, or after a try that
-- failed with full bags.
--
-- Mails have no ID, and two may be just alike (two sales of the same thing at
-- the same price). So alike ones are counted: of each kind of gold or stack,
-- no more is recorded than the inbox holds, and once some leave it, as many
-- are forgotten.
local _, ns = ...
local Events = ns.Events

local MailTaken = {}
ns.MailTaken = MailTaken

MailTaken.SLACK = 60   -- seconds a mail's arrival, worked out from its days left, may be off by

local MAX_ATTACHMENTS = 16

-- [key] = { n (recorded and still there), present (alike, when last looked),
-- t (when last recorded), gold (whether it's gold), at = { ["index:part"] = true } (which, until the
-- inbox changes) }
local pending = {}
local size          -- mails in the inbox, when last looked
local closed = false

local function keyOf(subject, content) return (subject or "") .. "\n" .. content end

-- What a part ("money", or an attachment's slot) of a mail holds, as a key
-- alike ones share. Nil when it's empty.
local function contentOf(index, part)
	local _, _, _, subject, money = GetInboxHeaderInfo(index)
	if part == "money" then
		return (money or 0) > 0 and keyOf(subject, "money " .. money) or nil
	end
	local _, item, _, n = GetInboxItem(index, part)
	return item and keyOf(subject, "item " .. item .. " x" .. (n or 1)) or nil
end

-- How many the inbox holds of each pending key, leaving out mail that came
-- after it was recorded: a new one, not one of those taken.
local function present()
	local counts = {}
	local function count(index, part, arrived)
		local key = contentOf(index, part)
		local entry = key and pending[key]
		if entry and not (arrived and arrived > entry.t + MailTaken.SLACK) then
			counts[key] = (counts[key] or 0) + 1
		end
	end
	for index = 1, GetInboxNumItems() do
		local _, _, _, _, _, _, daysLeft, hasItem = GetInboxHeaderInfo(index)
		local arrived = ns.Trades.ArrivedAt(daysLeft, time())
		count(index, "money", arrived)
		if hasItem then
			for slot = 1, ATTACHMENTS_MAX_RECEIVE or MAX_ATTACHMENTS do count(index, slot, arrived) end
		end
	end
	return counts
end

-- Forgets what has left the inbox since the last look.
function MailTaken.Update()
	if closed or not next(pending) then return end
	local counts, mails = present(), GetInboxNumItems()
	for key, entry in pairs(pending) do
		local now = counts[key] or 0
		if now < entry.present then
			entry.n, entry.at = entry.n - (entry.present - now), {}
		elseif mails ~= size then
			entry.at = {}      -- mails have moved along
		end
		entry.present = now
		if entry.n <= 0 or now == 0 then pending[key] = nil end
	end
	size = mails
end

-- Whether a part of a mail is still to be recorded.
function MailTaken.IsNew(index, part)
	MailTaken.Update()
	local entry = pending[contentOf(index, part)]
	return not entry or (not entry.at[index .. ":" .. part] and entry.n < entry.present)
end

-- Notes a part of a mail as recorded.
function MailTaken.Mark(index, part)
	local key = contentOf(index, part)
	if not key then return end
	local entry = pending[key]
	if not entry then
		entry = { n = 0, t = time(), gold = part == "money", at = {} }
		pending[key] = entry
		entry.present = present()[key] or 1
		size = GetInboxNumItems()
	end
	entry.n, entry.t, entry.at[index .. ":" .. part] = entry.n + 1, time(), true
end

Events.On("MAIL_SHOW", function() closed = false end)
Events.On("MAIL_CLOSED", function()
	closed = true      -- the inbox may read as empty now
	-- Full bags can leave items behind, but gold always comes.
	for key, entry in pairs(pending) do
		if entry.gold then pending[key] = nil end
	end
end)
Events.On("MAIL_INBOX_UPDATE", MailTaken.Update)
