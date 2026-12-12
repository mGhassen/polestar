--[[
	Build solver nodes from the quest log + Codex for the player's zone.
]]

local ADDON, ns = ...

ns.Nodes = ns.Nodes or {}
local Nodes = ns.Nodes

local WORK = { kill = true, collect = true, interact = true, talk = true, use = true, complete = true }

local function relatedMaps(mapID, zone)
	if not mapID or not zone then return false end
	if mapID == zone then return true end
	local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
	while info and info.parentMapID do
		if info.parentMapID == zone then return true end
		info = C_Map.GetMapInfo(info.parentMapID)
	end
	info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(zone)
	while info and info.parentMapID do
		if info.parentMapID == mapID then return true end
		info = C_Map.GetMapInfo(info.parentMapID)
	end
	return false
end

local function worldOf(pt)
	local C = Polestar and Polestar.Compat
	if not (C and C.MapToWorld and pt and pt.map and pt.x and pt.y) then return nil end
	local c, wx, wy = C.MapToWorld(pt.map, pt.x, pt.y, pt.f)
	if not (c and wx and wy) then return nil end
	return { continent = c, x = wx, y = wy, map = pt.map, f = pt.f, mx = pt.x, my = pt.y, c = c }
end

local function playerStart()
	local P = Polestar
	local from = P and P.PlayerPoint and P.PlayerPoint()
	local w = from and worldOf(from)
	if w then return w, from end
	-- Fallback: map percent as fake yards (solver still orders relatively).
	if from then
		return { x = (from.x or 0) * 10, y = (from.y or 0) * 10, map = from.map, f = from.f, mx = from.x, my = from.y }, from
	end
	return { x = 0, y = 0 }, nil
end

local function goalOpen(g, ready, lines)
	if g.t == "turnin" then return ready end
	if not WORK[g.t] or ready then return false end
	if lines and g.oi and lines[g.oi] then
		return not lines[g.oi].finished
	end
	return true
end

local function collectPlaces(g, zone, points)
	local Blobs = ns.Blobs
	local function add(pt, name)
		if not relatedMaps(pt.map, zone) then return end
		local w = worldOf(pt)
		if not w then return end
		Blobs.AddPoint(points, w.x, w.y, name)
		points.map = points.map or {}
		points.f = points.f or {}
		points.mx = points.mx or {}
		points.my = points.my or {}
		points.continent = points.continent or {}
		local n = points.count
		points.map[n], points.f[n] = w.map, w.f
		points.mx[n], points.my[n] = w.mx, w.my
		points.continent[n] = w.continent
	end

	if g.map and g.x and g.y then
		add(g, g.target or g.itemName or g.objName or g.npcName)
	end
	for _, s in ipairs(g.spots or {}) do
		if not s.alt and s.x and s.y then
			add({ map = g.map, x = s.x, y = s.y, f = g.f }, g.target or g.itemName or g.objName)
		end
	end
end

local function candidatesFromPoints(points, start)
	if points.count == 0 then return nil end
	local blobs = ns.Blobs.Cluster(points)
	-- Attach map/f from nearest original point to each blob centre
	for _, blob in ipairs(blobs) do
		local best, bd
		for i = 1, points.count do
			local dx, dy = points.x[i] - blob.x, points.y[i] - blob.y
			local d = dx * dx + dy * dy
			if not bd or d < bd then
				best, bd = i, d
			end
		end
		if best and points.map then
			blob.map = points.map[best]
			blob.f = points.f[best]
			blob.mx = points.mx[best]
			blob.my = points.my[best]
			blob.continent = points.continent and points.continent[best]
		end
	end
	local cands = ns.Blobs.Candidates(blobs, start, true)
	for _, c in ipairs(cands) do
		c.continent = c.continent or start.continent
		if not (c.mx and c.my) and c.continent and (c.map or start.map) then
			local Compat = Polestar and Polestar.Compat
			if Compat and Compat.WorldToMap then
				local mapID = c.map or start.map
				local x, y = Compat.WorldToMap(c.continent, c.x, c.y, mapID)
				if x and y then
					c.map, c.mx, c.my = mapID, x, y
				end
			end
		end
		if c.mx then
			c.mapX, c.mapY = c.mx, c.my
		end
	end
	return cands
end

local function byKey(a, b)
	return (a.key or "") < (b.key or "")
end

local function mapName(mapID)
	if not mapID then return "?" end
	local UI = Polestar and Polestar.UI
	if UI and UI.MapName then
		local n = UI.MapName(mapID)
		if n then return n end
	end
	local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(mapID)
	return (info and info.name) or ("Map " .. tostring(mapID))
end

-- Zones the held quests touch (objectives / turn-ins), for the zone picker.
-- -> { { value = mapID|0, text = "..." }, ... }  (0 = current zone)
function Nodes.ZoneChoices()
	local start, from = playerStart()
	local here = from and from.map
	local choices = {
		{ value = 0, text = here and ("Current zone · " .. mapName(here)) or "Current zone" },
	}
	local seen = { [0] = true }
	if here then seen[here] = true end

	local P = Polestar
	local Compat, Lookup, Codex = P and P.Compat, P and P.Lookup, P and P.Codex
	if not (Compat and Lookup and Codex and Codex.IsLoaded and Codex.IsLoaded()) then
		return choices
	end

	local function addMap(mapID)
		if not mapID or seen[mapID] then return end
		seen[mapID] = true
		choices[#choices + 1] = { value = mapID, text = mapName(mapID) }
	end

	local held = Compat.GetLogQuests and Compat.GetLogQuests() or {}
	for _, q in ipairs(held) do
		local rec = Codex.Quest(q)
		if rec then
			local built = Lookup.QuestStep(rec, from, { direct = true })
			for _, g in ipairs(built and built.goals or {}) do
				if g.map then addMap(g.map) end
				for _, s in ipairs(g.spots or {}) do
					if s.map then addMap(s.map) end
				end
			end
			if rec["end"] and Lookup.QuestEnd then
				local finish = Lookup.QuestEnd(rec["end"], from, Lookup.PlayerInfo and Lookup.PlayerInfo() or {}, true)
				if finish and finish.map then addMap(finish.map) end
			end
		end
	end

	table.sort(choices, function(a, b)
		if a.value == 0 then return true end
		if b.value == 0 then return false end
		return (a.text or "") < (b.text or "")
	end)
	return choices
end

function Nodes.ZoneName(mapID)
	return mapName(mapID or Nodes.lastZone)
end

-- -> nodes, startWorld, playerPoint, questIdsOnRoute
function Nodes.Build(yield)
	yield = yield or function() end
	local P = Polestar
	if not P then return {}, { x = 0, y = 0 }, nil, {} end
	local Compat, Lookup, Codex = P.Compat, P.Lookup, P.Codex
	if not (Compat and Lookup and Codex and Codex.IsLoaded and Codex.IsLoaded()) then
		return nil, nil, nil, nil, "missing"
	end

	local start, from = playerStart()
	local zone = from and from.map
	-- Optional lock: plan a specific zone instead of wherever you stand.
	local locked = ns.Settings and tonumber(ns.Settings.Get("zoneMap"))
	if locked and locked > 0 then zone = locked end
	if not zone then return {}, start, from, {} end

	-- Expose the zone actually planned (page header / dropdown).
	Nodes.lastZone = zone

	local player = Lookup.PlayerInfo and Lookup.PlayerInfo() or {}
	local nodes, questIds = {}, {}
	local held = Compat.GetLogQuests and Compat.GetLogQuests() or {}
	local playerLevel = (UnitLevel and UnitLevel("player")) or 1
	local above = ns.Settings and tonumber(ns.Settings.Get("highestQuestLevel")) or 3
	local below = ns.Settings and tonumber(ns.Settings.Get("lowestQuestLevel")) or 6
	local allowElite = not ns.Settings or ns.Settings.Get("includeElite") ~= false
	local allowDungeon = ns.Settings and ns.Settings.Get("includeDungeon") == true
	local allowPvP = ns.Settings and ns.Settings.Get("includePvP") == true

	local function questAllowed(q, rec, opts)
		opts = opts or {}
		local qlvl = Compat.GetQuestLevel and Compat.GetQuestLevel(q)
		qlvl = tonumber(qlvl) or tonumber(rec and rec.level) or playerLevel
		-- Ready turn-ins skip the "too low" filter — hand them in anyway.
		if not opts.readyTurnIn then
			if above and above >= 0 and qlvl > playerLevel + above then return false end
			if below and below > 0 and qlvl < playerLevel - below then return false end
		else
			if above and above >= 0 and qlvl > playerLevel + above then return false end
		end
		-- Tag: 1 elite/group, 81 dungeon, 41/81/etc vary by client; use GetQuestTagInfo when present.
		local tag
		if GetQuestTagInfo then
			tag = GetQuestTagInfo(q)
		elseif C_QuestLog and C_QuestLog.GetQuestTagInfo then
			local info = C_QuestLog.GetQuestTagInfo(q)
			tag = info and (info.tagID or info.tagId)
		end
		tag = tonumber(tag)
		-- Classic tags: 1 elite, 81 dungeon, 62 raid, 41 PvP.
		if tag == 1 and not allowElite then return false end
		if (tag == 81 or tag == 62) and not allowDungeon then return false end
		if tag == 41 and not allowPvP then return false end
		return true
	end

	local function isIgnored(q)
		return ns.Settings and ns.Settings.IsQuestIgnored and ns.Settings.IsQuestIgnored(q)
	end

	for _, q in ipairs(held) do
		yield()
		-- Skipped out of the Off Road route: stay in the log, leave the plan.
		if not isIgnored(q) then
		local rec = Codex.Quest(q)
		local ready = rec and Compat.IsQuestReadyForTurnIn(q) and true or false
		-- Ready hand-ins bypass the "too low level" skip so Off Road still sees them.
		if rec and questAllowed(q, rec, { readyTurnIn = ready }) then
			local lines = not ready and Compat.GetQuestObjectives and Compat.GetQuestObjectives(q) or nil
			local built = Lookup.QuestStep(rec, from, { direct = true })
			local objectiveNodes = {}
			local title = Compat.GetQuestTitle and Compat.GetQuestTitle(q) or rec.title or ("#" .. q)

			for i, g in ipairs(built and built.goals or {}) do
				if g.t ~= "accept" and g.t ~= "note" and goalOpen(g, ready, lines) then
					if g.t == "turnin" then
						-- handled below
					elseif WORK[g.t] then
						local points = ns.Blobs.NewPoints()
						collectPlaces(g, zone, points)
						local cands = candidatesFromPoints(points, start)
						if cands and #cands > 0 then
							local node = {
								key = q .. ":o" .. (g.oi or i),
								kind = "objective",
								quest = q,
								title = title,
								goal = g,
								candidates = cands,
								requires = {},
							}
							nodes[#nodes + 1] = node
							objectiveNodes[#objectiveNodes + 1] = node
							questIds[q] = true
						end
					end
				end
			end

			-- Turn-in: ready hand-ins in this zone always join the route (solver
			-- can weave them in). Unfinished quests with work here plan the
			-- hand-in ahead so the route ends toward town.
			local turnGoal
			for _, g in ipairs(built and built.goals or {}) do
				if g.t == "turnin" then turnGoal = g; break end
			end
			if not turnGoal and rec["end"] and Lookup.QuestEnd then
				local finish = Lookup.QuestEnd(rec["end"], from, player, true)
				if finish and finish.map and finish.x and finish.y and not finish.hostile then
					turnGoal = {
						t = "turnin",
						quest = q,
						title = title,
						map = finish.map,
						x = finish.x,
						y = finish.y,
						f = finish.f,
						npc = finish.npc,
						npcName = finish.name,
						object = finish.object,
						objName = finish.name,
					}
				end
			end
			local wantTurnIn = turnGoal and (ready or #objectiveNodes > 0)
			if wantTurnIn then
				local points = ns.Blobs.NewPoints()
				collectPlaces(turnGoal, zone, points)
				-- Finisher only on a parent/child map: still try QuestEnd spawn.
				if points.count == 0 and Lookup.QuestEnd and rec["end"] then
					local finish = Lookup.QuestEnd(rec["end"], from, player, true)
					if finish and finish.map and finish.x and finish.y then
						collectPlaces({
							map = finish.map, x = finish.x, y = finish.y, f = finish.f,
							npcName = finish.name,
						}, zone, points)
						if points.count > 0 then
							turnGoal.map, turnGoal.x, turnGoal.y, turnGoal.f =
								finish.map, finish.x, finish.y, finish.f
						end
					end
				end
				local cands = candidatesFromPoints(points, start)
				if cands and #cands > 0 then
					local node = {
						key = q .. ":turnIn",
						kind = "turnin",
						quest = q,
						title = title,
						goal = turnGoal,
						candidates = cands,
						requires = ready and {} or objectiveNodes,
						ready = ready,
					}
					nodes[#nodes + 1] = node
					questIds[q] = true
				end
			end
		end
		end -- not ignored
	end

	-- Pick-ups: available quests you can accept, farm, and turn in in this zone.
	local planAhead = ns.Settings and ns.Settings.Get("planAhead") or "nearby"
	if planAhead ~= "off" then
		local QuestDB = P.QuestDB
		if QuestDB and QuestDB.Flush then pcall(QuestDB.Flush) end
		local available = QuestDB and QuestDB.GetAvailableQuests and QuestDB.GetAvailableQuests() or {}
		local heldSet = {}
		for _, q in ipairs(held) do heldSet[q] = true end
		local free = (Compat.GetLogCap and Compat.GetLogCap() or 40) - #held
		if free < 0 then free = 0 end
		local range = tonumber(ns.Settings and ns.Settings.Get("localQuestRange")) or 400
		local range2 = range * range

		local function nearestDist2(cands)
			local best
			for _, c in ipairs(cands or {}) do
				local dx, dy = c.x - start.x, c.y - start.y
				local d = dx * dx + dy * dy
				if not best or d < best then best = d end
			end
			return best or math.huge
		end

		local pickups = {}
		for _, q in ipairs(available) do
			yield()
			if not heldSet[q] and not questIds[q] and not isIgnored(q) then
				local rec = Codex.Quest(q)
				if rec and questAllowed(q, rec) then
					local built = Lookup.QuestStep(rec, from, { direct = true })
					local acceptGoal, turnGoal
					local acceptPts = ns.Blobs.NewPoints()
					local turnPts = ns.Blobs.NewPoints()
					local objParts = {}
					for i, g in ipairs(built and built.goals or {}) do
						if g.t == "accept" then
							acceptGoal = g
							collectPlaces(g, zone, acceptPts)
						elseif WORK[g.t] then
							local pts = ns.Blobs.NewPoints()
							collectPlaces(g, zone, pts)
							if pts.count > 0 then
								objParts[#objParts + 1] = { g = g, points = pts, oi = g.oi or i }
							end
						elseif g.t == "turnin" then
							turnGoal = g
							collectPlaces(g, zone, turnPts)
						end
					end
					if not turnGoal and rec["end"] and Lookup.QuestEnd then
						local finish = Lookup.QuestEnd(rec["end"], from, player, true)
						if finish and finish.map and finish.x and finish.y and not finish.hostile then
							turnGoal = {
								t = "turnin",
								quest = q,
								title = rec.title,
								map = finish.map,
								x = finish.x,
								y = finish.y,
								f = finish.f,
								npc = finish.npc,
								npcName = finish.name,
								object = finish.object,
								objName = finish.name,
							}
							collectPlaces(turnGoal, zone, turnPts)
						end
					end
					-- Finishable in-zone: giver and turn-in both here (talk quests OK with no objs).
					if acceptGoal and acceptPts.count > 0 and turnGoal and turnPts.count > 0 then
						local acceptCands = candidatesFromPoints(acceptPts, start)
						local turnCands = candidatesFromPoints(turnPts, start)
						if acceptCands and #acceptCands > 0 and turnCands and #turnCands > 0 then
							local d2 = nearestDist2(acceptCands)
							if planAhead == "zone" or d2 <= range2 then
								local title = rec.title or ("#" .. q)
								pickups[#pickups + 1] = {
									q = q,
									title = title,
									acceptGoal = acceptGoal,
									acceptCands = acceptCands,
									objParts = objParts,
									turnGoal = turnGoal,
									turnCands = turnCands,
									dist = d2,
								}
							end
						end
					end
				end
			end
		end

		table.sort(pickups, function(a, b)
			if a.dist ~= b.dist then return a.dist < b.dist end
			return a.q < b.q
		end)

		for i = 1, math.min(free, #pickups) do
			local e = pickups[i]
			local acceptNode = {
				key = e.q .. ":pickup",
				kind = "pickup",
				quest = e.q,
				title = e.title,
				goal = e.acceptGoal,
				candidates = e.acceptCands,
				requires = {},
			}
			nodes[#nodes + 1] = acceptNode
			local objectiveNodes = {}
			for _, part in ipairs(e.objParts) do
				local cands = candidatesFromPoints(part.points, start)
				if cands and #cands > 0 then
					local node = {
						key = e.q .. ":o" .. part.oi,
						kind = "objective",
						quest = e.q,
						title = e.title,
						goal = part.g,
						candidates = cands,
						requires = { acceptNode },
					}
					nodes[#nodes + 1] = node
					objectiveNodes[#objectiveNodes + 1] = node
				end
			end
			nodes[#nodes + 1] = {
				key = e.q .. ":turnIn",
				kind = "turnin",
				quest = e.q,
				title = e.title,
				goal = e.turnGoal,
				candidates = e.turnCands,
				requires = #objectiveNodes > 0 and objectiveNodes or { acceptNode },
				ready = false,
			}
			questIds[e.q] = true
		end
	end

	table.sort(nodes, byKey)
	return nodes, start, from, questIds
end
