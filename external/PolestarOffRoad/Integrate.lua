--[[
	Integrate: Off Road for the zone you're in, as a blue card on the SAME
	guide tab (never a second "Integrated" tab, never woven into steps).
	Skips anything already on the live step (card text only). While you're here is not touched.
]]

local ADDON, ns = ...

ns.Integrate = ns.Integrate or {}
local Integ = ns.Integrate

local LEGACY_ID = "off-road/integrated"
local SETTLE = 0.6

local lastSig
local lastInputSig -- cheap gate: skip Nodes.Build / Solve when inputs match
local settleArmed
local settleAgain -- Request while settling → run once more after
local active
local status
local sideStops = {}

local function enabled()
	return ns.Settings and ns.Settings.Get("integrateSideQuests") == true
end

function Integ.Status()
	return status
end

function Integ.IsActive()
	return active and true or false
end

function Integ.IntegratedId()
	return LEGACY_ID
end

function Integ.Stops()
	return sideStops
end

local function setStatus(msg, chat)
	status = msg
	if chat and msg and msg ~= "" then ns.Print(msg) end
end

local function activeGuide()
	local E = Polestar and Polestar.Engine
	if not (E and E.GetGuide) then return nil end
	return E.GetGuide()
end

local function questIdsInSteps(steps)
	local set = {}
	for _, st in ipairs(steps or {}) do
		for _, g in ipairs(st.goals or {}) do
			if g.quest then set[g.quest] = true end
		end
	end
	return set
end

-- Whole-zone side plan. Not while-here radius.
--   • Work / pickups: only quests the leveling guide never touches
--   • Ready turn-ins: always candidates (even if the guide has them later) —
--     FilterWindowShown drops ones already on the live step
local function planSideStops(guideQuests, yield)
	local nodes, start, _, _, err = ns.Nodes.Build(yield or function() end)
	if err then return nil, nil, err end
	nodes = nodes or {}
	local side = {}
	for _, node in ipairs(nodes) do
		local q = node.quest
		if q then
			local readyTurnIn = node.kind == "turnin" and node.ready
			if readyTurnIn or not guideQuests[q] then
				side[#side + 1] = node
			end
		end
	end
	if #side == 0 then return {}, start, nil end
	start = start or { x = 0, y = 0 }
	local route = ns.Solver.Solve(start, side, yield or function() end, nil)
	if ns.Route.PullTurnIns then ns.Route.PullTurnIns(route, start) end
	local made = ns.Route.BuildStops and ns.Route.BuildStops(route, start.continent) or {}
	return made, start, nil
end

local function sideKey(stops)
	local parts = {}
	for _, s in ipairs(stops) do
		for q in pairs(s.quests or {}) do parts[#parts + 1] = tostring(q) end
		if s.quest then parts[#parts + 1] = tostring(s.quest) end
		if s.title then parts[#parts + 1] = tostring(s.title) end
		if s.detail then parts[#parts + 1] = tostring(s.detail) end
	end
	table.sort(parts)
	return table.concat(parts, ",")
end

-- Inputs that change the side plan (mirrors Route.signature + guide/live block).
-- No solve — used to skip Nodes.Build when nothing relevant moved.
local function inputSignature(guideId, live)
	local Compat = Polestar and Polestar.Compat
	if not Compat then return "" end
	local from = Polestar.PlayerPoint and Polestar.PlayerPoint()
	local S = ns.Settings
	local parts = {
		tostring(guideId),
		tostring(live),
		tostring(from and from.map),
		tostring(S and S.Get("zoneMap") or 0),
		tostring(S and S.Get("highestQuestLevel") or 3),
		tostring(S and S.Get("lowestQuestLevel") or 6),
		S and S.Get("includeElite") ~= false and "1" or "0",
		S and S.Get("includeDungeon") and "1" or "0",
		S and S.Get("includePvP") and "1" or "0",
		tostring(S and S.Get("planAhead") or "nearby"),
		tostring(S and S.Get("localQuestRange") or 400),
		S and S.IgnoredSignature and S.IgnoredSignature() or "",
	}
	local block = ns.WindowShownQuests and ns.WindowShownQuests()
		or (ns.LiveStepQuests and ns.LiveStepQuests()) or {}
	local sp = {}
	for q in pairs(block) do sp[#sp + 1] = tostring(q) end
	table.sort(sp)
	parts[#parts + 1] = table.concat(sp, ",")

	local held = Compat.GetLogQuests and Compat.GetLogQuests() or {}
	for _, q in ipairs(held) do
		if not (S and S.IsQuestIgnored and S.IsQuestIgnored(q)) then
			local s = tostring(q)
			if Compat.IsQuestReadyForTurnIn and Compat.IsQuestReadyForTurnIn(q) then
				s = s .. "r"
			elseif Compat.GetQuestObjectives then
				for _, line in ipairs(Compat.GetQuestObjectives(q) or {}) do
					s = s .. (line.finished and "1" or "0")
				end
			end
			parts[#parts + 1] = s
		end
	end
	local mode = S and S.Get("planAhead")
	if mode and mode ~= "off" then
		local Q = Polestar and Polestar.QuestDB
		for _, q in ipairs(Q and Q.GetAvailableQuests and Q.GetAvailableQuests() or {}) do
			parts[#parts + 1] = "a" .. q
		end
	end
	return table.concat(parts, "|")
end

local function signature(guideId, live, keys, zone)
	local parts = { tostring(guideId), tostring(live), keys, tostring(zone) }
	local S = ns.Settings
	if S then
		parts[#parts + 1] = tostring(S.Get("zoneMap") or 0)
		parts[#parts + 1] = tostring(S.Get("highestQuestLevel"))
		parts[#parts + 1] = tostring(S.Get("lowestQuestLevel"))
		parts[#parts + 1] = tostring(S.Get("planAhead") or "nearby")
	end
	-- Live step only — do not strip While you're here.
	local block = ns.WindowShownQuests and ns.WindowShownQuests() or (ns.LiveStepQuests and ns.LiveStepQuests()) or {}
	local sp = {}
	for q in pairs(block) do sp[#sp + 1] = tostring(q) end
	table.sort(sp)
	parts[#parts + 1] = table.concat(sp, ",")
	return table.concat(parts, "|")
end

-- Kill leftover "Integrated · …" tabs from older builds only — never the
-- real Off Road guide tab.
local function closeLegacyClone()
	local E = Polestar and Polestar.Engine
	if not (E and E.GetTabs and E.CloseTab) then return end
	local tabs = E.GetTabs() or {}
	for i = #tabs, 1, -1 do
		if tabs[i].guideId == LEGACY_ID then
			pcall(E.CloseTab, i)
		end
	end
end

local function zoneLabel()
	if ns.Nodes and ns.Nodes.ZoneName then
		return ns.Nodes.ZoneName(ns.Nodes.lastZone)
	end
	local from = Polestar and Polestar.PlayerPoint and Polestar.PlayerPoint()
	local map = from and from.map
	local UI = Polestar and Polestar.UI
	if map and UI and UI.MapName then return UI.MapName(map) end
	return nil
end

local function publish(stops, msg, chat)
	sideStops = stops or {}
	active = #sideStops > 0
	closeLegacyClone()
	if ns.GuidePanel then
		if active then
			ns.GuidePanel.SetStops(sideStops, zoneLabel())
		else
			ns.GuidePanel.Clear()
		end
	end
	if ns.RefreshGuideWindow then ns.RefreshGuideWindow() end
	if msg ~= nil then setStatus(msg, chat) end
end

local function restore()
	closeLegacyClone()
	sideStops = {}
	active, lastSig, lastInputSig, status = nil, nil, nil, nil
	if ns.GuidePanel then ns.GuidePanel.Clear() end
	if ns.RefreshGuideWindow then ns.RefreshGuideWindow() end
end

function Integ.Clear()
	restore()
end

local function run()
	closeLegacyClone()
	if not enabled() then
		if active or status then restore() end
		return
	end

	local g = activeGuide()
	if not g or not g.id then
		publish({}, "Off Road card: open a leveling guide first.", true)
		active = false
		return
	end
	-- Cards sit on the leveling guide; while you're on Off Road itself, idle.
	if g.id == ns.GUIDE_ID or g.id == LEGACY_ID then
		publish({}, nil, false)
		active, status = false, nil
		return
	end

	local E = Polestar.Engine
	local live = (E.GetLiveStep and E.GetLiveStep()) or 1
	if live < 1 then live = 1 end

	local inSig = inputSignature(g.id, live)
	if inSig == lastInputSig then
		return
	end

	local guideQuests = questIdsInSteps(g.steps)
	local rawStops, _, err = planSideStops(guideQuests)
	if err == "missing" then
		setStatus("Codex needed for Off Road.", true)
		publish({}, nil, false)
		return
	end
	rawStops = rawStops or {}

	-- Skip quests already on the live step (card text only).
	local filtered = (ns.FilterWindowShown or ns.FilterLiveStep)(rawStops)
	local zone = ns.Nodes and ns.Nodes.lastZone
	local sig = signature(g.id, live, sideKey(filtered), zone)
	lastInputSig = inSig
	if sig == lastSig then
		return
	end
	lastSig = sig

	if #filtered == 0 then
		publish({}, "Off Road · no side quests in this zone (or they’re already on this step).", true)
		active = false
		return
	end

	publish(filtered, string.format(
		"Off Road · %s · %d stop%s on this guide tab.",
		zoneLabel() or "this zone", #filtered, #filtered == 1 and "" or "s"), true)
end

function Integ.Request(force)
	if force then lastSig, lastInputSig = nil, nil end
	if settleArmed then
		settleAgain = true
		if force then settleAgain = "force" end
		return
	end
	settleArmed = true
	ns.After(SETTLE, function()
		settleArmed = nil
		local again = settleAgain
		settleAgain = nil
		run()
		if again then Integ.Request(again == "force") end
	end)
end

function Integ.OnGuideChanged(guideId)
	closeLegacyClone()
	if guideId == LEGACY_ID then
		ns.After(0, closeLegacyClone)
		return
	end
	if guideId == ns.GUIDE_ID then
		publish({}, nil, false)
		active, status = false, nil
		return
	end
	if not enabled() then return end
	Integ.Request(true)
end

if Polestar and Polestar.On then
	-- Not WHILE_HERE_CHANGED: cards skip the live step only; proximity churn
	-- used to re-solve + relayout on every walk tick for no content change.
	Polestar.On("STEP_CHANGED", function()
		if enabled() then Integ.Request(false) end
	end)
	Polestar.On("TABS_CHANGED", function()
		closeLegacyClone()
		if enabled() then Integ.Request(false) end
	end)
end
