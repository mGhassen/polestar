--[[
	Integrate side quests (in the log, not in the active guide) into that
	guide's route using the Off Road solver.

	Community / pack guides: Polestar.API.ReplaceSteps.
	Polestar's own guides: refused by ReplaceSteps — session clone under
	off-road/integrated in a second tab (does not steal the active guide).
]]

local ADDON, ns = ...

ns.Integrate = ns.Integrate or {}
local Integ = ns.Integrate

local INTEGRATED_ID = "off-road/integrated"
local SETTLE = 1.0

local baseByGuide = {} -- [guideId] = { steps = {...}, title = "..." }
local lastSig
local settleArmed
local mode -- nil | "inplace" | "clone"
local cloneSource -- original guide id when mode == "clone"
local status -- short string for the Route page

local function enabled()
	return ns.Settings and ns.Settings.Get("integrateSideQuests") == true
end

function Integ.Status()
	return status
end

function Integ.IsActive()
	return mode ~= nil
end

function Integ.IntegratedId()
	return INTEGRATED_ID
end

-- Goals from a live Polestar guide often have spotsPacked *and* a materialized
-- spots table (PACKED __index rawsets it). RegisterGuide rejects that without
-- the PACKED metatable ("bad spots") — drop spots when packed, fix floor ids.
local function copyGoal(g)
	local out = {}
	for k, v in pairs(g) do
		if k ~= "spots" then out[k] = v end
	end
	if rawget(g, "spotsPacked") then
		out.spotsPacked = rawget(g, "spotsPacked")
		out.spots = nil
	else
		local spots = rawget(g, "spots")
		if type(spots) == "table" then
			local copy = {}
			for i, s in ipairs(spots) do
				if type(s) == "table" then
					local sc = {}
					for sk, sv in pairs(s) do sc[sk] = sv end
					-- Exact points may only expose r via Own.POINT.
					if sc.r == nil and s.r ~= nil then sc.r = s.r end
					if sc.x == nil and s.x ~= nil then sc.x, sc.y, sc.z = s.x, s.y, s.z end
					copy[i] = sc
				end
			end
			out.spots = #copy > 0 and copy or nil
		end
	end
	if out.f ~= nil and out.f ~= "e" then out.f = nil end
	out.candidates = nil
	return out
end

local function copyStep(st)
	local out = {}
	for k, v in pairs(st) do
		if k ~= "goals" then out[k] = v end
	end
	local goals = {}
	for i, g in ipairs(st.goals or {}) do goals[i] = copyGoal(g) end
	out.goals = goals
	return out
end

local function copySteps(list)
	local out = {}
	for i, st in ipairs(list or {}) do out[i] = copyStep(st) end
	return out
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

local function stepPoint(st)
	for _, g in ipairs(st.goals or {}) do
		if g.map and g.x and g.y then
			local Compat = Polestar and Polestar.Compat
			if Compat and Compat.MapToWorld then
				local c, wx, wy = Compat.MapToWorld(g.map, g.x, g.y, g.f)
				if c and wx and wy then return { x = wx, y = wy, c = c } end
			end
			return { x = g.x * 10, y = g.y * 10 }
		end
	end
	return nil
end

local function dist(a, b)
	if not (a and b and a.x and b.x) then return math.huge end
	local dx, dy = a.x - b.x, a.y - b.y
	return math.sqrt(dx * dx + dy * dy)
end

local function playerPos()
	local from = Polestar and Polestar.PlayerPoint and Polestar.PlayerPoint()
	if not from then return { x = 0, y = 0 } end
	local Compat = Polestar.Compat
	if Compat and Compat.MapToWorld and from.map then
		local c, wx, wy = Compat.MapToWorld(from.map, from.x, from.y, from.f)
		if wx then return { x = wx, y = wy, c = c } end
	end
	return { x = (from.x or 0) * 10, y = (from.y or 0) * 10 }
end

local function stopToStep(stop)
	-- Prefer Route's step builder (goto + quest goal) so sides hold the arrow.
	if ns.Route and ns.Route.StepFromStop then
		return ns.Route.StepFromStop(stop)
	end
	local goals = {}
	for i, g in ipairs(stop.goals or {}) do
		goals[i] = copyGoal(g)
	end
	if #goals == 0 then
		goals[1] = { t = "task", text = stop.detail or stop.title or "Side quest" }
	end
	return {
		title = stop.title or "Side quest",
		goals = goals,
	}
end

-- Keep guide order; pull a side stop in when it's near you or on the way
-- to the next guide step (old "+80 yd nearer" rule buried sides at the end,
-- so the live guide looked unchanged).
local NEAR_YARDS = 250
local DETOUR_SLACK = 120

local function weave(baseSteps, live, sideStops)
	local out = {}
	for i = 1, math.max(0, live - 1) do
		out[#out + 1] = copyStep(baseSteps[i])
	end
	local gi, si = live, 1
	local pos = playerPos()
	local nBase, nSide = #baseSteps, #sideStops
	while gi <= nBase or si <= nSide do
		local gStep = gi <= nBase and baseSteps[gi] or nil
		local side = si <= nSide and sideStops[si] or nil
		local takeSide = false
		if side and gStep then
			local gp = stepPoint(gStep)
			local sp = { x = side.x, y = side.y }
			local ds = dist(pos, sp)
			if not gp then
				takeSide = ds <= NEAR_YARDS
			else
				local dg = dist(pos, gp)
				local detour = ds + dist(sp, gp) - dg
				takeSide = ds <= NEAR_YARDS or detour <= DETOUR_SLACK or ds <= dg
			end
		elseif side and not gStep then
			takeSide = true
		end
		if takeSide then
			out[#out + 1] = stopToStep(side)
			pos = { x = side.x, y = side.y }
			si = si + 1
		else
			out[#out + 1] = copyStep(gStep)
			pos = stepPoint(gStep) or pos
			gi = gi + 1
		end
	end
	if #out == 0 then out[1] = { title = "Off Road", goals = { { t = "note", text = "No steps left." } } } end
	return out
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

local function signature(guideId, live, sideKeys)
	local parts = { tostring(guideId), tostring(live), sideKeys }
	local S = ns.Settings
	if S then
		parts[#parts + 1] = tostring(S.Get("zoneMap") or 0)
		parts[#parts + 1] = tostring(S.Get("highestQuestLevel"))
		parts[#parts + 1] = tostring(S.Get("lowestQuestLevel"))
	end
	return table.concat(parts, "|")
end

local function planSideStops(guideQuests, yield)
	-- Temporarily plan as if only side quests exist: filter Nodes via a hook.
	-- Cleaner: build all nodes then drop those whose quest is in the guide.
	local nodes, start, _, _, err = ns.Nodes.Build(yield or function() end)
	if err then return nil, nil, err end
	nodes = nodes or {}
	local side = {}
	for _, node in ipairs(nodes) do
		if node.quest and not guideQuests[node.quest] then
			side[#side + 1] = node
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
	end
	table.sort(parts)
	return table.concat(parts, ",")
end

local function applyMerged(guide, merged, _, sideCount)
	local API = Polestar and Polestar.API
	local E = Polestar and Polestar.Engine
	if not (API and E) then return false, "api" end

	local ok, err = API.ReplaceSteps(guide.id, copySteps(merged))
	if ok then
		mode = "inplace"
		cloneSource = nil
		setStatus(string.format("Wove %d side stop%s into %s.",
			sideCount or 0, (sideCount or 0) == 1 and "" or "s", guide.title or "guide"), true)
		return true
	end
	if err ~= "Polestar's own guide" then
		setStatus("Could not integrate: " .. tostring(err), true)
		return false, err
	end

	-- Polestar refuses ReplaceSteps on its own packs — session clone in a
	-- separate tab (OpenTab activate=false) so the leveling guide stays put.
	local steps = copySteps(merged)
	local title = "Integrated · " .. (guide.title or "guide")
	local Guides = Polestar.Guides
	local existing = Guides and Guides.Get and Guides.Get(INTEGRATED_ID)
	if existing then
		local okReplace, replaceErr = API.ReplaceSteps(INTEGRATED_ID, steps)
		if not okReplace then
			setStatus("Could not update clone: " .. tostring(replaceErr), true)
			return false, replaceErr
		end
	else
		local def = {
			id = INTEGRATED_ID,
			pack = ns.PACK_ID,
			title = title,
			category = "Miscellaneous",
			author = "Schmenka",
			version = 1,
			steps = steps,
		}
		local regOk, regErr = Polestar.RegisterGuide(def)
		if not regOk then
			setStatus("Could not clone guide: " .. tostring(regErr), true)
			return false, regErr
		end
	end
	cloneSource = guide.id
	mode = "clone"

	local alreadyOpen
	for _, t in ipairs(E.GetTabs and E.GetTabs() or {}) do
		if t.guideId == INTEGRATED_ID then alreadyOpen = true; break end
	end
	if not alreadyOpen then
		if E.OpenTab then
			-- false = don't activate: keep the current leveling guide focused.
			if not E.OpenTab(INTEGRATED_ID, false) then
				setStatus("Clone ready but could not open a tab (tabs full?).", true)
				return false, "opentab"
			end
		elseif E.SetGuide then
			-- No multi-tab: last resort, same as before.
			if not E.SetGuide(INTEGRATED_ID) then
				setStatus("Clone registered but could not open.", true)
				return false, "setguide"
			end
		end
	end
	setStatus(string.format(
		"Side quests in tab \"%s\" (%d stop%s) — your leveling guide stays open.",
		title, sideCount or 0, (sideCount or 0) == 1 and "" or "s"), true)
	return true
end

local function restore()
	local API = Polestar and Polestar.API
	local E = Polestar and Polestar.Engine
	if mode == "inplace" then
		local g = activeGuide()
		local id = g and g.id
		local base = id and baseByGuide[id]
		if API and base and base.steps then
			ns.After(0, function() API.ReplaceSteps(id, copySteps(base.steps)) end)
		end
	elseif mode == "clone" and E then
		-- Drop the session tab; leave the leveling guide alone.
		ns.After(0, function()
			local tabs = E.GetTabs and E.GetTabs() or {}
			for i = #tabs, 1, -1 do
				if tabs[i].guideId == INTEGRATED_ID and E.CloseTab then
					E.CloseTab(i)
				end
			end
		end)
	end
	mode, cloneSource, lastSig, status = nil, nil, nil, nil
end

function Integ.Clear()
	restore()
	wipe(baseByGuide)
end

local function run()
	if not enabled() then
		if mode then restore() end
		status = nil
		return
	end
	local g = activeGuide()
	if not g or not g.id then
		setStatus("Integrate: open a leveling guide first.", true)
		return
	end
	-- Off Road already is the zone planner — nothing to weave into.
	if g.id == ns.GUIDE_ID then
		status = nil
		return
	end

	local E = Polestar.Engine
	local live = (E.GetLiveStep and E.GetLiveStep()) or 1
	if live < 1 then live = 1 end

	-- On the session clone: weave from the original guide's base, apply via ReplaceSteps.
	local baseId = (g.id == INTEGRATED_ID and cloneSource) or g.id
	if g.id == INTEGRATED_ID and not (cloneSource and baseByGuide[cloneSource]) then
		setStatus("Integrated clone missing its source base — toggle Integrate off/on.", true)
		return
	end

	if not baseByGuide[baseId] then
		-- Snapshot the clean guide once (never a previously woven list).
		local src = g
		if g.id == INTEGRATED_ID and cloneSource then
			local Guides = Polestar.Guides
			src = Guides and Guides.Get and Guides.Get(cloneSource) or g
		end
		baseByGuide[baseId] = {
			steps = copySteps(src.steps),
			title = src.title or g.title,
		}
	end
	local base = baseByGuide[baseId].steps
	local guideQuests = questIdsInSteps(base)

	local sideStops, _, err = planSideStops(guideQuests)
	if err == "missing" then
		setStatus("Codex needed to integrate.", true)
		return
	end
	sideStops = sideStops or {}

	local sig = signature(baseId, live, sideKey(sideStops))
	if sig == lastSig then return end
	lastSig = sig

	if #sideStops == 0 then
		setStatus("No side quests in this zone (log quests already in the guide, or none here).", true)
		if mode == "inplace" then
			local API = Polestar.API
			if API then ns.After(0, function() API.ReplaceSteps(g.id, copySteps(base)) end) end
			mode = nil
		elseif mode == "clone" then
			local API = Polestar.API
			if API then ns.After(0, function() API.ReplaceSteps(INTEGRATED_ID, copySteps(base)) end) end
		end
		return
	end

	local merged = weave(base, live, sideStops)
	local sideCount = #sideStops
	ns.After(0, function()
		local cur = activeGuide() or g
		if cur.id == INTEGRATED_ID then
			local API = Polestar.API
			if API then
				local ok, replaceErr = API.ReplaceSteps(INTEGRATED_ID, copySteps(merged))
				if ok then
					mode = "clone"
					setStatus(string.format("Updated integrated guide · %d side stop%s.",
						sideCount, sideCount == 1 and "" or "s"), true)
				else
					setStatus("Could not update clone: " .. tostring(replaceErr), true)
				end
			end
		else
			applyMerged(cur, merged, nil, sideCount)
		end
		local UI = Polestar and Polestar.UI
		local P = UI and UI.Picker
		if P and P.Section and P.Section() == "OffRoad" and ns.Page and ns.Page.Render then
			ns.Page.Render()
		end
	end)
end

function Integ.Request(force)
	if force then lastSig = nil end
	if settleArmed then return end
	settleArmed = true
	ns.After(SETTLE, function()
		settleArmed = nil
		run()
	end)
end

function Integ.OnGuideChanged(guideId)
	if guideId == INTEGRATED_ID then return end
	if guideId == ns.GUIDE_ID then
		status = nil
		return
	end
	if not enabled() then return end
	-- New guide: keep bases for others; re-snapshot this one fresh.
	if guideId and baseByGuide[guideId] then
		-- Keep existing base so we don't nest previous weaves.
	end
	Integ.Request(true)
end
