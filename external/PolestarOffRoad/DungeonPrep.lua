--[[
	Off Road · Dungeon prep: dungeon pickup / hand-in / series starts that
	touch the zone you're in, as a violet card on the leveling guide tab.
]]

local ADDON, ns = ...

ns.DungeonPrep = ns.DungeonPrep or {}
local DP = ns.DungeonPrep

local SETTLE = 0.8
local SIDE = { Alliance = "A", Horde = "H" }
local MAX_STOPS = 10

local lastSig
local lastInputSig -- cheap gate: skip dungeon scan when inputs match
local settleArmed
local settleAgain
local active
local status
local prepStops = {}

local function enabled()
	return ns.Settings and ns.Settings.Get("dungeonPrep") == true
end

function DP.Status()
	return status
end

function DP.IsActive()
	return active and true or false
end

function DP.Stops()
	return prepStops
end

local function setStatus(msg, chat)
	status = msg
	if chat and msg and msg ~= "" then ns.Print(msg) end
end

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

local function playerZone()
	local locked = ns.Settings and tonumber(ns.Settings.Get("zoneMap"))
	if locked and locked > 0 then return locked end
	local from = Polestar and Polestar.PlayerPoint and Polestar.PlayerPoint()
	return from and from.map
end

local function worldOf(pt)
	local Compat = Polestar and Polestar.Compat
	if not (Compat and Compat.MapToWorld and pt and pt.map and pt.x and pt.y) then return nil end
	local c, wx, wy = Compat.MapToWorld(pt.map, pt.x, pt.y, pt.f)
	if not (c and wx and wy) then return nil end
	return { c = c, x = wx, y = wy, map = pt.map, mx = pt.x, my = pt.y, f = pt.f }
end

local function windowBlock()
	-- Live step + Integrate side card (While you're here stays).
	local quests = ns.WindowShownQuests and ns.WindowShownQuests()
		or (ns.LiveStepQuests and ns.LiveStepQuests()) or {}
	if ns.Integrate and ns.Integrate.Stops then
		for _, s in ipairs(ns.Integrate.Stops() or {}) do
			for q in pairs(s.quests or {}) do quests[tonumber(q) or q] = true end
			if s.quest then quests[tonumber(s.quest) or s.quest] = true end
		end
	end
	return quests, {}
end

-- Zone / level / blocked quests / ignores — skip Dg.List scan when unchanged.
local function inputSignature(zone)
	local parts = {
		tostring(zone),
		tostring((UnitLevel and UnitLevel("player")) or 0),
		ns.Settings and ns.Settings.IgnoredSignature and ns.Settings.IgnoredSignature() or "",
	}
	local quests = windowBlock()
	local sp = {}
	for q in pairs(quests) do sp[#sp + 1] = tostring(q) end
	table.sort(sp)
	parts[#parts + 1] = table.concat(sp, ",")
	local Compat = Polestar and Polestar.Compat
	local held = Compat and Compat.GetLogQuests and Compat.GetLogQuests() or {}
	for _, q in ipairs(held) do
		local s = tostring(q)
		if Compat.IsQuestReadyForTurnIn and Compat.IsQuestReadyForTurnIn(q) then
			s = s .. "r"
		end
		parts[#parts + 1] = s
	end
	return table.concat(parts, "|")
end

local function makeStop(kind, title, dungeonName, questId, pt, rank)
	local w = worldOf(pt)
	if not w then return nil end
	local who = pt and (pt.name or pt.npcName)
	local goals
	if who or questId then
		local t = (kind == "turnin" and "turnin") or "accept"
		goals = { {
			t = t,
			quest = questId,
			title = title,
			npcName = who,
			npc = pt and pt.id,
		} }
	end
	return {
		kind = kind,
		title = title or ("#" .. tostring(questId)),
		detail = who or dungeonName,
		quest = questId,
		quests = questId and { [questId] = true } or {},
		map = w.map, mx = w.mx, my = w.my, f = w.f,
		x = w.x, y = w.y, c = w.c,
		rank = rank or 50,
		dungeon = dungeonName,
		goals = goals,
	}
end

local function addUnique(out, seen, stop, quests, titles)
	if not stop then return end
	local q = stop.quest
	if q and seen[q] then return end
	if ns.StopIsWindowShown and ns.StopIsWindowShown(stop, quests, titles) then return end
	if q then seen[q] = true end
	if ns.Settings and ns.Settings.IsQuestIgnored and q and ns.Settings.IsQuestIgnored(q) then return end
	out[#out + 1] = stop
end

local function planDungeonStops(zone)
	local Dg = Polestar and Polestar.Dungeons
	local Compat = Polestar and Polestar.Compat
	if not (Dg and Dg.List and Dg.PickupPlan) then return {}, "nodungeons" end

	-- Need Codex + dungeon pack.
	if Dg.Load then
		local ok, reason = Dg.Load()
		if not ok and reason ~= "off" then return {}, reason or "missing" end
		if reason == "off" then return {}, "off" end
	end

	local level = (UnitLevel and UnitLevel("player")) or 1
	local pinfo = Compat and Compat.GetPlayerInfo and Compat.GetPlayerInfo()
	local side = pinfo and SIDE[pinfo.faction or ""]
	if not side then
		local f = UnitFactionGroup and UnitFactionGroup("player")
		side = SIDE[f or ""]
	end
	if not side then return {}, "faction" end

	local out, seen = {}, {}
	local quests, titles = windowBlock()

	local function push(kind, title, dungeonName, questId, pt, rank)
		questId = tonumber(questId)
		if questId and quests[questId] then return end
		addUnique(out, seen, makeStop(kind, title, dungeonName, questId, pt, rank), quests, titles)
	end

	for _, d in ipairs(Dg.List() or {}) do
		if d.kind == "dungeon" then
			local from = d.floor or d.minLevel
			local top = d.maxLevel or d.minLevel
			local qn = d.quests and (d.quests[side] or 0) or 0
			local eligible = from and level >= from and (not top or level <= top + 2)
				and qn > 0
				and not (Dg.EnemyCapital and Dg.EnemyCapital(d.key, side))
			if eligible then
				local plan = Dg.PickupPlan(d.key, true)
				if plan then
					for _, t in ipairs(plan.take or {}) do
						local pq = t.quest
						local qid = pq and tonumber(pq.id or pq)
						local title = (pq and pq.title) or (t.rec and t.rec.title) or (qid and ("#" .. qid))
						for _, pre in ipairs(t.pre or {}) do
							local pid = tonumber(pre.id or pre)
							local ptitle = pre.title or (pid and ("#" .. pid))
							local giver = Dg.Giver and type(pre) == "table"
								and Dg.Giver({ id = pid, title = ptitle, start = pre.start }, nil, pre)
							if giver and relatedMaps(giver.map, zone) then
								push("series", ptitle, d.name, pid, giver, 20)
							end
						end
						if t.giver and relatedMaps(t.giver.map, zone) then
							push("pickup", title, d.name, qid, t.giver, 30)
						end
					end
					for _, f in ipairs(plan.fetch or {}) do
						local pq = f.quest
						local qid = pq and tonumber(pq.id or pq)
						local title = (pq and pq.title) or (f.rec and f.rec.title)
						if f.giver and relatedMaps(f.giver.map, zone) then
							push("pickup", title or (qid and ("#" .. qid)), d.name .. " · fetch", qid, f.giver, 25)
						end
					end
				end

				if Dg.HandinPlan then
					local hand = Dg.HandinPlan(d.key)
					for _, h in ipairs(hand and hand.hand or {}) do
						local qid = h.quest and h.quest.id
						local title = h.quest and h.quest.title
						if h.ender and relatedMaps(h.ender.map, zone) then
							push("turnin", title, d.name, qid, h.ender, 10)
						end
					end
				end
			end
		end
		if #out >= MAX_STOPS * 2 then break end
	end

	table.sort(out, function(a, b)
		if a.rank ~= b.rank then return a.rank < b.rank end
		local da = (a.x and a.y) and 0 or 1
		local db = (b.x and b.y) and 0 or 1
		if da ~= db then return da < db end
		return tostring(a.title) < tostring(b.title)
	end)

	local trimmed = {}
	for i = 1, math.min(MAX_STOPS, #out) do
		trimmed[i] = out[i]
	end
	return trimmed, nil
end

local function zoneLabel(zone)
	if ns.Nodes and ns.Nodes.ZoneName then return ns.Nodes.ZoneName(zone) end
	local UI = Polestar and Polestar.UI
	if zone and UI and UI.MapName then return UI.MapName(zone) end
	return nil
end

local function publish(stops, msg, chat)
	prepStops = stops or {}
	active = #prepStops > 0
	if ns.GuidePanel and ns.GuidePanel.SetCard then
		if active then
			ns.GuidePanel.SetCard("dungeon", {
				title = "Off Road · Dungeon prep",
				subtitle = (zoneLabel(playerZone()) and ("In " .. zoneLabel(playerZone())) or nil),
				stops = prepStops,
			})
		else
			ns.GuidePanel.ClearCard("dungeon")
		end
	end
	if ns.RefreshGuideWindow then ns.RefreshGuideWindow() end
	if msg ~= nil then setStatus(msg, chat) end
end

local function restore()
	prepStops, active, lastSig, lastInputSig, status = {}, nil, nil, nil, nil
	if ns.GuidePanel and ns.GuidePanel.ClearCard then ns.GuidePanel.ClearCard("dungeon") end
	if ns.RefreshGuideWindow then ns.RefreshGuideWindow() end
end

function DP.Clear()
	restore()
end

local function activeGuideOk()
	local E = Polestar and Polestar.Engine
	local g = E and E.GetGuide and E.GetGuide()
	if not g or not g.id then return false end
	if g.id == ns.GUIDE_ID then return false end
	if g.id == (ns.Integrate and ns.Integrate.IntegratedId and ns.Integrate.IntegratedId()) then return false end
	return true
end

local function run()
	if not enabled() then
		if active or status then restore() end
		return
	end
	if not activeGuideOk() then
		publish({}, nil, false)
		active = false
		return
	end

	local zone = playerZone()
	if not zone then
		publish({}, "Dungeon prep: no zone yet.", true)
		active = false
		return
	end

	local inSig = inputSignature(zone)
	if inSig == lastInputSig then
		return
	end

	local stops, err = planDungeonStops(zone)
	local sig = table.concat({
		tostring(zone),
		tostring((UnitLevel and UnitLevel("player")) or 0),
		tostring(#(stops or {})),
		tostring(err or ""),
	}, "|")
	-- Include quest ids for churn.
	local parts = { sig }
	for _, s in ipairs(stops or {}) do
		parts[#parts + 1] = tostring(s.quest or "")
	end
	sig = table.concat(parts, ",")
	lastInputSig = inSig
	if sig == lastSig then
		return
	end
	lastSig = sig

	if err == "off" then
		publish({}, "Dungeon prep needs Polestar Dungeons enabled.", true)
		active = false
		return
	end
	if err == "missing" or err == "combat" then
		publish({}, "Dungeon prep waiting on Codex (" .. tostring(err) .. ").", true)
		active = false
		return
	end
	if not stops or #stops == 0 then
		publish({}, "Dungeon prep · nothing to pick up or hand in in this zone.", true)
		active = false
		return
	end

	publish(stops, string.format("Dungeon prep · %d step%s in %s.",
		#stops, #stops == 1 and "" or "s", zoneLabel(zone) or "this zone"), true)
end

function DP.Request(force)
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
		if again then DP.Request(again == "force") end
	end)
end

function DP.OnGuideChanged(guideId)
	if not enabled() then return end
	if guideId == ns.GUIDE_ID then
		publish({}, nil, false)
		active, status = false, nil
		return
	end
	DP.Request(true)
end

if Polestar and Polestar.On then
	-- Not WHILE_HERE_CHANGED — same as Integrate: proximity ticks ≠ plan inputs.
	Polestar.On("STEP_CHANGED", function()
		if enabled() then DP.Request(false) end
	end)
	Polestar.On("GUIDE_CHANGED", function(id)
		DP.OnGuideChanged(id)
	end)
end
