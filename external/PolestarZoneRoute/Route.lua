--[[
	Build guide steps from the solver route and push them into Polestar.
]]

local ADDON, ns = ...

ns.Route = ns.Route or {}
local Route = ns.Route

local MERGE_YARDS = 1
local QUEST_LOG_DELAY = 1.0 -- PWQL: wait for the log to settle
local FRAME_SHARE = 0.25
local MIN_BUDGET = 1
local MAX_BUDGET = 4
-- Ready hand-ins brought forward when on the way (PWQL BringTurnInsForward).
local TURN_IN_REACH_DEFAULT = 300
local TURN_IN_SLACK = 100

local function turnInReach()
	local v = ns.Settings and ns.Settings.Get("turnInReach")
	return tonumber(v) or TURN_IN_REACH_DEFAULT
end

local lastSig
local lastSnapshot
local planning
local replanQueued
local questIds = {}
local stops = {} -- { map, x, y, quests = {}, title }
local lastError -- "missing" | "combat" | string | nil
local listeners = {} -- page refresh callbacks
local settleArmed
local pendingForce

-- One planner frame for the addon lifetime (never CreateFrame per plan).
local planner = CreateFrame("Frame")
planner:Hide()
local job
local sliceStarted
local budget = MAX_BUDGET

function Route.QuestIds()
	return questIds
end

function Route.Stops()
	return stops
end

function Route.LastError()
	return lastError
end

function Route.IsPlanning()
	return planning and true or false
end

function Route.IsActive()
	local E = Polestar and Polestar.Engine
	if not (E and E.GetGuide) then return false end
	local g = E.GetGuide()
	return g and g.id == ns.GUIDE_ID or false
end

-- Is the guide open in any tab (active or not)?
function Route.IsOpen()
	local E = Polestar and Polestar.Engine
	if not (E and E.GetTabs) then return Route.IsActive() end
	for _, t in ipairs(E.GetTabs() or {}) do
		if t.guideId == ns.GUIDE_ID then return true end
	end
	return false
end

function Route.OnPlan(fn)
	if type(fn) == "function" then listeners[#listeners + 1] = fn end
end

local function notify()
	for _, fn in ipairs(listeners) do
		pcall(fn, stops, lastError)
	end
end

local function stubSteps(text)
	return {
		{
			title = "Zone route",
			goals = {
				{
					t = "note",
					text = text or "Waiting for the zone plan…",
				},
			},
		},
	}
end

local function choicePoint(node, continent)
	local c = node.candidates[node.choice or 1]
	if not c then return nil end
	return {
		x = c.x, y = c.y, c = c.continent or continent,
		map = c.map, f = c.f,
		mx = c.mapX or c.mx, my = c.mapY or c.my,
		radius = c.radius or ns.Blobs.MIN_STOP_RADIUS,
	}
end

-- Lookup goals carry floor ids, spawn blobs and giver candidates that
-- Guides.ReplaceSteps rejects (f must be nil/"e", spots/candidates shaped
-- for the pack format). Strip those and keep a guide-valid goal so the
-- window gets steps (map pins only need stops, so a failed ReplaceSteps
-- looked like "route on map, empty guide").
local function goalAt(g, pt)
	if type(g) ~= "table" then
		return { t = "note", text = "…" }
	end
	local out = {}
	for k, v in pairs(g) do out[k] = v end
	out.candidates, out.spots, out.spotsPacked, out.spread = nil, nil, nil, nil
	if out.f ~= nil and out.f ~= "e" then out.f = nil end
	if pt and pt.map and pt.mx and pt.my then
		out.map, out.x, out.y = pt.map, pt.mx, pt.my
		out.f = (pt.f == "e") and "e" or nil
		local r = tonumber(pt.radius)
		out.r = (r and r > 0) and r or nil
	end
	if out.t == "kill" and type(out.target) ~= "string" then
		out.target = out.logLine or out.title or "Enemy"
	end
	if out.t == "collect" and not (type(out.item) == "number" and type(out.itemName) == "string") then
		out.t, out.text = "note", out.itemName or out.target or out.title or "Collect"
	end
	if out.t == "talk" and not (type(out.npc) == "number" and type(out.npcName) == "string") then
		out.t, out.text = "note", out.npcName or out.target or "Talk"
	end
	if out.t == "interact" and not (type(out.object) == "number" and type(out.objName) == "string") then
		out.t, out.text = "note", out.objName or out.target or "Interact"
	end
	if out.t == "use" and not (type(out.item) == "number" and type(out.itemName) == "string") then
		out.t, out.text = "note", out.itemName or "Use"
	end
	if out.t == "accept" or out.t == "turnin" or out.t == "complete" then
		if type(out.quest) ~= "number" then
			out.t, out.text = "note", out.title or "Quest"
		elseif type(out.title) ~= "string" then
			out.title = "#" .. tostring(out.quest)
		end
	end
	return out
end

local function pointOf(node)
	return node.candidates and node.candidates[node.choice or 1]
end

local function yards(a, b)
	local dx, dy = a.x - b.x, a.y - b.y
	return math.sqrt(dx * dx + dy * dy)
end

local function indexOf(order, node)
	for i, n in ipairs(order) do
		if n == node then return i end
	end
	return nil
end

local function nearestCandidate(node, from)
	local best, bestD
	for i, c in ipairs(node.candidates or {}) do
		local d = yards(from, c)
		if not bestD or d < bestD then best, bestD = i, d end
	end
	return best, bestD or math.huge
end

-- Pull a ready turn-in earlier when the player will pass within reach
-- and the detour is no worse than TURN_IN_SLACK (or the interrupted leg).
local function bringTurnInsForward(order, start)
	if not order or #order < 2 then return order end
	if ns.Settings and ns.Settings.Get("bringTurnInsForward") == false then return order end
	local reach = turnInReach()
	local turnIns = {}
	for _, node in ipairs(order) do
		if node.kind == "turnin" and node.ready then
			turnIns[#turnIns + 1] = node
		end
	end
	for _, turnIn in ipairs(turnIns) do
		local fromIdx = indexOf(order, turnIn)
		if fromIdx then
			table.remove(order, fromIdx)
			local first = 1
			for _, required in ipairs(turnIn.requires or {}) do
				local position = indexOf(order, required)
				if position and position + 1 > first then first = position + 1 end
			end
			local slot
			for at = first, fromIdx - 1 do
				local previous = at == 1 and start or pointOf(order[at - 1])
				if previous then
					local choice, dist = nearestCandidate(turnIn, previous)
					if choice and dist <= reach then
						local nextPoint = pointOf(order[at])
						if nextPoint then
							local leg = yards(previous, nextPoint)
							local detour = dist + yards(turnIn.candidates[choice], nextPoint) - leg
							if detour <= math.max(TURN_IN_SLACK, leg) then
								turnIn.choice, slot = choice, at
								break
							end
						end
					end
				end
			end
			table.insert(order, slot or fromIdx, turnIn)
		end
	end
	return order
end

local function questLevel(qid)
	local Compat = Polestar and Polestar.Compat
	local lvl = Compat and Compat.GetQuestLevel and Compat.GetQuestLevel(qid)
	if lvl then return tonumber(lvl) end
	local Codex = Polestar and Polestar.Codex
	local rec = Codex and Codex.Quest and Codex.Quest(qid)
	return rec and tonumber(rec.level) or nil
end

-- Verb for Theme.VerbIcon / map glyphs ("accept" for pickups).
function Route.GoalVerb(stopOrGoal)
	if type(stopOrGoal) ~= "table" then return "note" end
	if stopOrGoal.kind == "pickup" then return "accept" end
	if stopOrGoal.kind == "turnin" then return "turnin" end
	local t = stopOrGoal.goalType or stopOrGoal.t
		or (stopOrGoal.goals and stopOrGoal.goals[1] and stopOrGoal.goals[1].t)
	return t or "note"
end

-- Detail under the title (icon carries the verb): "8 Kobolds", NPC name, …
function Route.GoalDetail(g)
	if not g then return nil end
	if g.t == "accept" then
		local who = g.npcName or g.objName or g.target
		return who or "Pick up"
	end
	if g.t == "turnin" then
		return g.npcName or g.objName or g.target or "Hand in"
	end
	local name = g.target or g.itemName or g.objName or g.npcName
	local n = tonumber(g.count)
	if g.t == "kill" or g.t == "collect" then
		if n and n > 1 and name then return string.format("%d %s", n, name) end
		return name
	end
	return name or nil
end

local function makeStops(route, continent)
	local out = {}
	for _, node in ipairs(route) do
		local pt = choicePoint(node, continent)
		if pt then
			local last = out[#out]
			local merge = false
			if last and node.kind == "turnin" and last.kind == "turnin" then
				local dx, dy = last.x - pt.x, last.y - pt.y
				if dx * dx + dy * dy <= MERGE_YARDS * MERGE_YARDS then merge = true end
			end
			local goal = goalAt(node.goal, pt)
			if merge then
				last.goals[#last.goals + 1] = goal
				last.quests[node.quest] = true
				local titles = last.title
				if not titles:find(node.title, 1, true) then
					last.title = titles .. ", " .. node.title
				end
				local d = Route.GoalDetail(goal)
				if d and last.detail and not last.detail:find(d, 1, true) then
					last.detail = last.detail .. "; " .. d
				elseif d and not last.detail then
					last.detail = d
				end
			else
				out[#out + 1] = {
					kind = node.kind,
					x = pt.x, y = pt.y, c = pt.c,
					map = pt.map, f = pt.f, mx = pt.mx, my = pt.my,
					radius = pt.radius,
					title = node.title,
					quest = node.quest,
					level = questLevel(node.quest),
					detail = Route.GoalDetail(goal),
					goalType = goal and goal.t,
					ready = node.ready and true or false,
					quests = { [node.quest] = true },
					goals = { goal },
				}
			end
		end
	end
	return out
end

local function stepsFromStops(made)
	local steps = {}
	for i, stop in ipairs(made) do
		steps[i] = {
			title = stop.title,
			goals = stop.goals,
		}
	end
	if #steps == 0 then return stubSteps() end
	return steps
end

local function signature()
	local Compat = Polestar and Polestar.Compat
	if not Compat then return "" end
	local from = Polestar.PlayerPoint and Polestar.PlayerPoint()
	local S = ns.Settings
	local parts = {
		tostring(from and from.map),
		tostring(S and S.Get("zoneMap") or 0),
		tostring(S and S.Get("highestQuestLevel") or 3),
		tostring(S and S.Get("lowestQuestLevel") or 6),
		S and S.Get("includeElite") ~= false and "1" or "0",
		S and S.Get("includeDungeon") and "1" or "0",
		S and S.Get("includePvP") and "1" or "0",
		S and S.Get("bringTurnInsForward") ~= false and "1" or "0",
		tostring(S and S.Get("turnInReach") or 300),
		tostring(S and S.Get("planAhead") or "nearby"),
		tostring(S and S.Get("localQuestRange") or 400),
	}
	local held = Compat.GetLogQuests and Compat.GetLogQuests() or {}
	for _, q in ipairs(held) do
		local s = tostring(q)
		if Compat.IsQuestReadyForTurnIn(q) then
			s = s .. "r"
		else
			for _, line in ipairs(Compat.GetQuestObjectives(q) or {}) do
				s = s .. (line.finished and "1" or "0")
			end
		end
		parts[#parts + 1] = s
	end
	-- Available pick-ups so QuestDB churn replans when planAhead is on.
	local mode = S and S.Get("planAhead")
	if mode and mode ~= "off" then
		local Q = Polestar and Polestar.QuestDB
		for _, q in ipairs(Q and Q.GetAvailableQuests and Q.GetAvailableQuests() or {}) do
			parts[#parts + 1] = "a" .. q
		end
	end
	return table.concat(parts, ",")
end

local function applySteps(steps)
	local API = Polestar and Polestar.API
	if not API then return end
	-- Never from inside a Polestar message handler.
	ns.After(0, function()
		local ok, err = API.ReplaceSteps(ns.GUIDE_ID, steps)
		if not ok and err == "busy" then
			ns.After(0.15, function() applySteps(steps) end)
			return
		end
		if not ok then
			ns.Print("Could not update guide: " .. tostring(err or "?"))
		end
		if ns.Map and ns.Map.Refresh then ns.Map.Refresh() end
	end)
end

local function yieldSlice()
	local clock = debugprofilestop
	if not clock then return end
	if clock() - sliceStarted > budget then
		coroutine.yield()
		sliceStarted = clock()
	end
end

function Route.CancelPlan()
	job, replanQueued, planning = nil, nil, false
	planner:Hide()
	planner:SetScript("OnUpdate", nil)
end

local function finishPlan(sig, made, ids)
	stops = made or {}
	questIds = ids or {}
	lastError = nil
	lastSig = sig
	planning = false
	job = nil
	planner:Hide()
	planner:SetScript("OnUpdate", nil)
	if Route.IsOpen() then applySteps(stepsFromStops(stops)) end
	notify()
	if replanQueued then
		replanQueued = nil
		local f = pendingForce
		pendingForce = nil
		ns.After(0, function() Route.RequestPlan(f == true, true) end)
	end
end

local function runJob(preview)
	local Codex = Polestar and Polestar.Codex
	if not (Codex and Codex.Load) then
		lastError = "missing"
		stops, questIds = {}, {}
		planning = false
		job = nil
		planner:Hide()
		if Route.IsOpen() then applySteps(stubSteps("Polestar Codex is missing or turned off.")) end
		notify()
		return
	end
	local loaded, reason = Codex.Load()
	if not loaded then
		lastError = reason or "missing"
		stops, questIds = {}, {}
		planning = false
		job = nil
		planner:Hide()
		if Route.IsOpen() then
			applySteps(stubSteps(reason == "combat" and "Zone Route waits until combat ends."
				or "Polestar Codex could not load (" .. tostring(reason) .. ")."))
		end
		notify()
		return
	end

	local sig = signature()
	-- Capture before work; log must match for this plan to count.
	local nodes, start, _, ids, err = ns.Nodes.Build(yieldSlice)
	if err == "missing" then
		lastError = "missing"
		stops, questIds = {}, {}
		planning = false
		job = nil
		planner:Hide()
		if Route.IsOpen() then applySteps(stubSteps("Polestar Codex is missing or turned off.")) end
		notify()
		return
	end
	nodes = nodes or {}
	start = start or { x = 0, y = 0 }

	local route = ns.Solver.Solve(start, nodes, yieldSlice, lastSnapshot)
	bringTurnInsForward(route, start)
	lastSnapshot = ns.Solver.Snapshot(route)
	local made = makeStops(route, start.continent)
	finishPlan(sig, made, ids)
end

planner:SetScript("OnUpdate", function(self, elapsed)
	local co = job
	if not co then
		self:Hide()
		planning = false
		return
	end
	-- PWQL: budget scales with frame time so a fast screen isn't hogged.
	budget = math.max(MIN_BUDGET, math.min(MAX_BUDGET, (elapsed or 0.016) * 1000 * FRAME_SHARE))
	sliceStarted = debugprofilestop and debugprofilestop() or 0
	local ok, err = coroutine.resume(co)
	if not ok then
		Route.CancelPlan()
		lastError = tostring(err)
		ns.Print("Plan failed: " .. tostring(err))
		notify()
		return
	end
	if not job or coroutine.status(co) == "dead" then
		if planning then
			planning = false
			job = nil
			self:Hide()
		end
	end
end)

-- force: ignore signature. preview: allow plan while guide tab is closed (hub).
function Route.RequestPlan(force, preview)
	preview = preview or false
	if InCombatLockdown and InCombatLockdown() then
		return
	end
	if not Route.IsOpen() and not preview and not force then
		return
	end
	if planning and job then
		replanQueued = true
		if force then pendingForce = true end
		return
	end
	local sig = signature()
	if not force and sig == lastSig then
		return
	end

	replanQueued = nil
	planning = true
	notify()
	job = coroutine.create(function()
		runJob(preview)
	end)
	planner:Show()
end

-- Debounced (quest log spam). Settles, then plans only if the signature changed.
function Route.Plan(force)
	if force then pendingForce = true end
	if settleArmed then return end
	settleArmed = true
	ns.After(QUEST_LOG_DELAY, function()
		settleArmed = nil
		local f = pendingForce
		pendingForce = nil
		local preview = not Route.IsOpen()
		-- Hub open without the guide: still allow a soft preview.
		local UI = Polestar and Polestar.UI
		local P = UI and UI.Picker
		if P and P.Section and P.Section() == "Route" then preview = true end
		Route.RequestPlan(f == true, preview or Route.IsOpen())
	end)
end

function Route.PlanNow()
	pendingForce = nil
	settleArmed = nil
	Route.RequestPlan(true, true)
end

-- Soft preview (signature-gated). Pass true only for the Replan button.
function Route.PlanPreview(force)
	Route.RequestPlan(force == true, true)
end

function Route.Start()
	local E = Polestar and Polestar.Engine
	if not E then return nil, "engine" end
	-- Guide is registered at pack load (Pack.lua); refresh steps then open.
	if Polestar.RegisterGuide then
		Polestar.RegisterGuide(ns.Route.StubGuide())
	end
	if E.SetGuide and not E.SetGuide(ns.GUIDE_ID) then return nil, "setguide" end
	ns.After(0, function()
		if ns.Map then ns.Map.Activate() end
		Route.RequestPlan(true, true)
	end)
	return true
end

function Route.Stop()
	Route.CancelPlan()
	local E = Polestar and Polestar.Engine
	if not (E and E.GetTabs) then return end
	for i, t in ipairs(E.GetTabs() or {}) do
		if t.guideId == ns.GUIDE_ID and E.CloseTab then
			E.CloseTab(i, true)
			if ns.Map then ns.Map.Deactivate() end
			notify()
			return true
		end
	end
end

function Route.StubGuide()
	return {
		id = ns.GUIDE_ID,
		pack = ns.PACK_ID,
		title = "Zone route",
		category = "Miscellaneous",
		author = "Schmenka",
		version = 1,
		steps = stubSteps("Started from + → Route. Stops update as you clear the zone."),
	}
end

function Route.StepsFromCurrent()
	return stepsFromStops(stops)
end

-- For Integrate: same stop builder / turn-in pull as the zone planner.
function Route.BuildStops(route, continent)
	return makeStops(route, continent)
end

function Route.PullTurnIns(route, start)
	return bringTurnInsForward(route, start)
end
