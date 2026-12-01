-- Long jobs over thousands of items, run a slice per frame so the game never
-- stalls: the price sync, recording a full scan, sell-timing patterns and
-- finding flips.
--
--   Batches.Run(name, items, fn, done)   fn(item) for each item, then done()
--   Batches.Stop(name)                   stops a run under way
--   Batches.Progress(name)               done, total; nil when not running
--
-- Each frame gets up to BUDGET_MS of work, shared by every run under way (each
-- does at least one item a frame), so a cheap job races through and an
-- expensive one spreads out. Starting a run under a name already running
-- stops the old one: newer data has made it pointless.
local _, ns = ...

local Batches = {}
ns.Batches = Batches

Batches.BUDGET_MS = 4
Batches.MAX_ITEMS = 50   -- per frame, when there's no clock to measure by

local runs = {}   -- [name] = { items, from, done }
local frame, spent = nil, 0   -- this frame (GetTime() holds still through one), and the ms used in it

local function clock()
	return debugprofilestop and debugprofilestop() or nil
end

local function step(name, run)
	if runs[name] ~= run then return end   -- stopped, or replaced by a newer run
	local start = clock()
	if start and GetTime() ~= frame then frame, spent = GetTime(), 0 end
	local items, last = run.items, #run.items
	local i = run.from
	while i <= last do
		run.fn(items[i])
		i = i + 1
		if start then
			if spent + clock() - start >= Batches.BUDGET_MS then break end
		elseif i - run.from >= Batches.MAX_ITEMS then
			break
		end
	end
	if start then spent = spent + clock() - start end
	run.from = i
	if i > last then
		-- What's done with the result (often starting other runs) gets a frame
		-- of its own; the run stays under way until then, so it can still be
		-- stopped.
		C_Timer.After(0, function()
			if runs[name] ~= run then return end
			runs[name] = nil
			if run.done then run.done() end
		end)
	else
		C_Timer.After(0, function() step(name, run) end)
	end
end

function Batches.Run(name, items, fn, done)
	local run = { items = items, from = 1, fn = fn, done = done }
	runs[name] = run
	C_Timer.After(0, function() step(name, run) end)
end

function Batches.Stop(name)
	runs[name] = nil
end

function Batches.Progress(name)
	local run = runs[name]
	if not run then return nil end
	return run.from - 1, #run.items
end
