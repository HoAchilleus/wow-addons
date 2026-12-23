-- Dungeon and raid runs, and stretches of play out in the world, so what each
-- earned can be compared by the hour.
--
--   dungeon, raid  from entering an instance to leaving it. Running back
--                  after dying keeps the same run going.
--   questing       out in the world with quest progress (kills, items,
--                  hand-ins): herbing and mob loot along the way count too.
--   farming        out in the world with no quest progress.
--
-- A world session starts with the first thing that earns or costs something,
-- and ends on entering a capital city or an instance. It also ends after
-- 15 minutes without quest progress if it was questing, or on quest progress
-- after 15 minutes of farming, so the two split apart. Farming also splits by
-- zone, on the first thing earned or fought in another one: the way there
-- counts for the zone you left.
--
-- A run's time is all of it, from entering to leaving. Out in the world, time
-- counts only while you're doing something: gaps of over 5 minutes are AFK.
--
-- Quest rewards handed in at a city go to the last session out in the
-- world, and repairs to the last session of any kind.
--
-- ProfiteerDB.sessions = { { id, who, kind, label (your own kind for a world
--   session), place, instance, start, last, active (seconds), quests (handed
--   in), lastQuest, money = { [source] = signed copper }, open, leftDead }, ... }
-- Each character's current session is characters[key].session, and its last
-- one lastSession.
local _, ns = ...
local Store, Events = ns.Store, ns.Events

local Sessions = {}
ns.Sessions = Sessions

Sessions.AFK = 300       -- seconds without doing anything in the world that count as away
Sessions.SPLIT = 900     -- seconds of questing or farming before the other splits off
Sessions.RETURN = 900    -- seconds to run back into an instance after dying

Sessions.KINDS = {
	{ key = "dungeon", text = "Dungeon" },
	{ key = "raid", text = "Raid" },
	{ key = "questing", text = "Questing" },
	{ key = "farming", text = "Farming" },
}
local KIND_TEXT = {}
for _, kind in ipairs(Sessions.KINDS) do KIND_TEXT[kind.key] = kind.text end

-- Capital cities, by zone name: entering one ends a session in the world.
Sessions.CITIES = {
	["Orgrimmar"] = true, ["Thunder Bluff"] = true, ["Undercity"] = true, ["Silvermoon City"] = true,
	["Stormwind City"] = true, ["Ironforge"] = true, ["Darnassus"] = true, ["The Exodar"] = true,
	["Shattrath City"] = true, ["Dalaran"] = true,
}

local function list()
	ProfiteerDB.sessions = ProfiteerDB.sessions or {}
	return ProfiteerDB.sessions
end

function Sessions.All() return list() end
function Sessions.Get(id) return id and list()[id] or nil end

local function character() return Store.Character() end

-- This character's session under way, or nil.
function Sessions.Current()
	local s = Sessions.Get(character().session)
	if s and s.open then return s end
	return nil
end

function Sessions.IsWorld(s) return s.kind == "questing" or s.kind == "farming" end
-- What a session counts as: your own choice, if you changed it.
function Sessions.Kind(s) return s.label or s.kind end
function Sessions.KindText(s) return KIND_TEXT[Sessions.Kind(s)] or Sessions.Kind(s) end

-- Where you are: "instance", "city", "world" or "other" (battlegrounds and
-- the like), or nil before the game has said.
local here

local function zone()
	return GetRealZoneText and GetRealZoneText() or nil
end

local function start(kind, t, place, instance)
	local all = list()
	local s = { id = #all + 1, who = Store.CharacterKey(), kind = kind, place = place, instance = instance,
		start = t, last = t, active = 0, quests = 0, money = {}, open = true }
	all[s.id] = s
	local char = character()
	char.session, char.lastSession = s.id, s.id
	return s
end

local function stop(s)
	if not s then return end
	s.open = nil
	local char = character()
	if char.session == s.id then char.session = nil end
	char.lastSession = s.id
end

-- Counts the time since the last thing you did: all of it in a run, and in
-- the world unless you were away.
local function busy(s, t)
	local gap = t - s.last
	if t > s.last then s.last = t end
	if not Sessions.IsWorld(s) then
		s.active = s.last - s.start
	elseif gap > 0 and gap <= Sessions.AFK then
		s.active = s.active + gap
	end
end

-- Whether you're farming in another zone than the session's. One you've
-- counted as questing stays whole.
local function movedOn(s)
	local where = zone()
	return s.kind == "farming" and Sessions.Kind(s) == "farming"
		and where ~= nil and where ~= "" and where ~= s.place
end

-- The session to credit with something you did at `t` (now if nil), started
-- if need be. `what`:
--   "loot", "use", "combat"   earns or costs something: starts a world session
--   "quest"                   quest progress (in a city: the last world session)
--   "repair"                  the session under way, or the last one
--   "cast", "money"           keeps one going (a spell, a flight), starts none
-- Nil when there's none to credit.
function Sessions.For(what, t)
	t = t or time()
	local s = Sessions.Current()
	if what == "repair" then return s or Sessions.Get(character().lastSession) end
	if here ~= "instance" and here ~= "world" then
		local last = Sessions.Get(character().lastSession)
		if what == "quest" and last and Sessions.IsWorld(last) then return last end
		return nil
	end
	if here == "world" then
		if s and not Sessions.IsWorld(s) then
			stop(s)
			s = nil
		end
		local passing = what == "cast" or what == "money"
		if passing then
			-- Past questing's 15 minutes, only something earned keeps it going.
			if not s or (s.kind == "questing" and t - (s.lastQuest or s.start) > Sessions.SPLIT) then return nil end
		elseif not s then
			s = start(what == "quest" and "questing" or "farming", t, zone())
		elseif what == "quest" and s.kind == "farming" and t - s.start > Sessions.SPLIT then
			stop(s)
			s = start("questing", t, zone())
		elseif what ~= "quest" and s.kind == "questing" and t - (s.lastQuest or s.start) > Sessions.SPLIT then
			stop(s)
			s = start("farming", t, zone())
		elseif what ~= "quest" and movedOn(s) then
			busy(s, t)
			stop(s)
			s = start("farming", t, zone())
		end
	end
	if not s then return nil end
	busy(s, t)
	if what == "quest" then
		s.lastQuest = t
		if s.kind == "farming" then s.kind = "questing" end
	end
	return s
end

-- Works out where you are, starting or ending sessions to match: on loading
-- screens and changing zone.
function Sessions.Update(t)
	t = t or time()
	local inside, instanceType = false, nil
	if IsInInstance then inside, instanceType = IsInInstance() end
	local s = Sessions.Current()
	if inside and (instanceType == "party" or instanceType == "raid") then
		here = "instance"
		local name, _, _, _, _, _, _, instance = GetInstanceInfo()
		if s and not Sessions.IsWorld(s) and s.instance == instance then return s end   -- a reload inside
		stop(s)
		-- Back in after dying: the same run.
		local last = Sessions.Get(character().lastSession)
		if last and last.leftDead and last.instance == instance and t - last.last <= Sessions.RETURN then
			last.open, last.leftDead = true, nil
			busy(last, t)
			character().session = last.id
			return last
		end
		return start(instanceType == "raid" and "raid" or "dungeon", t, name, instance)
	end
	if s and not Sessions.IsWorld(s) then
		busy(s, t)   -- up to leaving
		s.leftDead = UnitIsDeadOrGhost ~= nil and UnitIsDeadOrGhost("player") and true or nil
		stop(s)
	end
	if inside then
		here = "other"
	elseif Sessions.CITIES[zone() or ""] then
		here = "city"
	else
		here = "world"
		return nil
	end
	stop(Sessions.Current())
	return nil
end

-- Adds gold to the session it belongs to: looted coin, quest gold, repairs,
-- flights and trades with players.
local CREDIT = { loot = "loot", quest = "quest", repair = "repair", travel = "money", trade = "money" }
function Sessions.AddMoney(source, delta)
	local what = CREDIT[source]
	if not what or not delta or delta == 0 then return nil end
	local s = Sessions.For(what)
	if s then s.money[source] = (s.money[source] or 0) + delta end
	return s
end

-- For tests.
function Sessions._Where() return here end

---------------------------------------------------------------------------
-- From the game
---------------------------------------------------------------------------

-- Runs recorded before 23 Dec 2026 left out gaps of over 5 minutes: count them
-- from entering to the last thing done (when you left wasn't kept).
Events.OnLoad(function()
	for _, s in ipairs(list()) do
		if not Sessions.IsWorld(s) then s.active = math.max(0, s.last - s.start) end
	end
end)

-- Logging out or reloading inside: the run's time so far.
Events.On("PLAYER_LOGOUT", function()
	local s = Sessions.Current()
	if s and here == "instance" and not Sessions.IsWorld(s) then busy(s, time()) end
end)

Events.On("PLAYER_ENTERING_WORLD", function(login, reload)
	if login or reload then
		-- A session left open when you logged out, or reloaded: carry on with it
		-- unless you've been away.
		local s = Sessions.Current()
		if s and time() - s.last > Sessions.AFK then stop(s) end
		here = nil
	end
	Sessions.Update()
end)
Events.On("ZONE_CHANGED_NEW_AREA", function() Sessions.Update() end)

local function quest() Sessions.For("quest") end
Events.On("QUEST_ACCEPTED", quest)
Events.On("QUEST_WATCH_UPDATE", quest)
Events.On("QUEST_TURNED_IN", function()
	local s = Sessions.For("quest")
	if s then s.quests = s.quests + 1 end
end)
-- Objective progress: "Kobold slain: 3/10" and the like.
local PROGRESS = { "LE_GAME_ERR_QUEST_ADD_KILL_SII", "LE_GAME_ERR_QUEST_ADD_ITEM_SII",
	"LE_GAME_ERR_QUEST_ADD_FOUND_SII", "LE_GAME_ERR_QUEST_ADD_PLAYER_KILL_SII",
	"LE_GAME_ERR_QUEST_OBJECTIVE_COMPLETE_S", "LE_GAME_ERR_QUEST_UNKNOWN_COMPLETE" }
Events.On("UI_INFO_MESSAGE", function(message)
	if issecretvalue and issecretvalue(message) then return end
	for _, name in ipairs(PROGRESS) do
		if message ~= nil and message == _G[name] then return quest() end
	end
end)
Events.On("PLAYER_REGEN_DISABLED", function() Sessions.For("combat") end)
Events.On("LOOT_OPENED", function() Sessions.For("loot") end)
Events.On("UNIT_SPELLCAST_SUCCEEDED", function(unit)
	if unit == "player" then Sessions.For("cast") end
end)
Events.On(Events.MONEY_UPDATED, function(source, delta) Sessions.AddMoney(source, delta) end)
