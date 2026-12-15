local ADDON, ns = ...
_G.PolestarOffRoad = ns

ns.ADDON = ADDON
ns.PACK_ID = "off-road"
ns.GUIDE_ID = "off-road/current"
ns.VERSION = "0.4.5"

-- Continent (or wider) is never "this zone": matching it pulls every region
-- on that continent (Maraudon collect in Desolace while standing in Darkshore).
function ns.IsWideMap(map)
	if not map then return true end
	local C = Polestar and Polestar.Compat
	if C and C.IsWideMap then return C.IsWideMap(map) and true or false end
	local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
	local t = info and info.mapType
	return type(t) == "number" and t < 3
end

function ns.RelatedMaps(mapID, zone)
	if not mapID or not zone then return false end
	if ns.IsWideMap(mapID) or ns.IsWideMap(zone) then return false end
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

-- Zone Off Road plans for: never Kalimdor/EK. Caves often leave GetBestMapForUnit
-- on the continent — resolve the zone under the player, else keep the last region.
local ZONE_TYPE = 3
local lastRegion

local function containingZone(map)
	if not map or ns.IsWideMap(map) then return nil end
	local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
	if not (info and type(info.mapType) == "number") then return map end
	if info.mapType == ZONE_TYPE then return map end
	local cur = map
	for _ = 1, 8 do
		info = C_Map.GetMapInfo(cur)
		if not (info and info.parentMapID and info.parentMapID ~= 0 and info.parentMapID ~= cur) then
			break
		end
		if ns.IsWideMap(info.parentMapID) then return cur end
		local parent = C_Map.GetMapInfo(info.parentMapID)
		if parent and parent.mapType == ZONE_TYPE then return info.parentMapID end
		if parent and type(parent.mapType) == "number" and parent.mapType < ZONE_TYPE then
			return cur
		end
		cur = info.parentMapID
	end
	return cur
end

-- from: PlayerPoint-like { map, x, y }. Locked zoneMap setting wins.
function ns.PlayerRegion(from)
	local locked = ns.Settings and tonumber(ns.Settings.Get("zoneMap"))
	if locked and locked > 0 then return locked end
	from = from or (Polestar and Polestar.PlayerPoint and Polestar.PlayerPoint())
	if not from or not from.map then return lastRegion end

	local map = from.map
	if ns.IsWideMap(map) then
		if from.x and from.y and C_Map and C_Map.GetMapInfoAtPosition then
			local at = C_Map.GetMapInfoAtPosition(map, from.x / 100, from.y / 100)
			if at and at.mapID and at.mapID ~= map and not ns.IsWideMap(at.mapID) then
				map = at.mapID
			else
				-- Indoor cave: continent often has no child under the player.
				return lastRegion
			end
		else
			return lastRegion
		end
	end

	map = containingZone(map) or map
	if map and not ns.IsWideMap(map) then lastRegion = map end
	return map
end

function ns.Print(msg)
	-- Quiet until SavedVariables exist and writeToChat is on (default off).
	if type(_G.PolestarOffRoadCharDB) ~= "table" then return end
	local S = ns.Settings
	if not (S and S.Get and S.Get("writeToChat")) then return end
	local text = "|cff7ec8e3Off Road|r: " .. tostring(msg)
	if DEFAULT_CHAT_FRAME then
		DEFAULT_CHAT_FRAME:AddMessage(text)
	end
end

function ns.After(seconds, fn)
	if C_Timer and C_Timer.After then
		C_Timer.After(seconds, fn)
	else
		fn()
	end
end

--------------------------------------------------------------------------------
-- Dedupe (Integrate):
--   • Off Road card: skip quests already on the LIVE STEP only (don't repeat
--     that step's text inside the card). While you're here is left alone —
--     never strip or own its rows.
--   • Other-tab tip: Polestar's guideWindow.otherTabNear only.
--------------------------------------------------------------------------------

local function addQuest(set, q)
	q = tonumber(q)
	if q then set[q] = true end
end

function ns.LiveStepQuests()
	local set = {}
	local E = Polestar and Polestar.Engine
	if not E then return set end
	local live = E.GetLiveStep and E.GetLiveStep()
	local guide = E.GetGuide and E.GetGuide()
	local step = guide and live and guide.steps and guide.steps[live]
	if step then
		for _, g in ipairs(step.goals or {}) do addQuest(set, g.quest) end
	end
	local view = live and E.GetStepView and E.GetStepView(live)
	if view and view.goals then
		for _, g in ipairs(view.goals) do addQuest(set, g.quest) end
	end
	return set
end

-- Kept for callers; empty — we do not treat While-here as owned by the card.
function ns.WhileHereQuests()
	return {}
end

local function takeStops(quests, names, stops)
	for _, s in ipairs(stops or {}) do
		addQuest(quests, s.quest)
		for q in pairs(s.quests or {}) do addQuest(quests, q) end
		for _, g in ipairs(s.goals or {}) do addQuest(quests, g.quest) end
	end
end

function ns.CardQuestSet()
	local quests, names = {}, {}
	if ns.Integrate and ns.Integrate.Stops then takeStops(quests, names, ns.Integrate.Stops()) end
	if ns.DungeonPrep and ns.DungeonPrep.Stops then takeStops(quests, names, ns.DungeonPrep.Stops()) end
	if ns.GuidePanel and ns.GuidePanel.AllStops then takeStops(quests, names, ns.GuidePanel.AllStops()) end
	return quests, names
end

function ns.WindowShownQuests()
	return ns.LiveStepQuests()
end

function ns.StopOnLiveStep(stop, liveQuests)
	if not stop then return false end
	liveQuests = liveQuests or ns.LiveStepQuests()
	local qid = tonumber(stop.quest)
	if qid and liveQuests[qid] then return true end
	for q in pairs(stop.quests or {}) do
		if liveQuests[tonumber(q) or q] then return true end
	end
	for _, g in ipairs(stop.goals or {}) do
		local gq = tonumber(g.quest)
		if gq and liveQuests[gq] then return true end
	end
	return false
end

function ns.StopIsWindowShown(stop, quests)
	return ns.StopOnLiveStep(stop, quests or ns.WindowShownQuests())
end

-- Drop stops already on the live step (card text only — not While-here).
function ns.FilterWindowShown(stops)
	local block = ns.LiveStepQuests()
	local out = {}
	for _, s in ipairs(stops or {}) do
		if not ns.StopOnLiveStep(s, block) then
			out[#out + 1] = s
		end
	end
	return out
end

ns.FilterLiveStep = ns.FilterWindowShown
ns.WindowShown = function()
	return ns.WindowShownQuests(), {}, {}
end

-- No GetWhileHereList wrap — While you're here must show as Polestar built it.
function ns.InstallWhileHereFilter() end

function ns.RefreshGuideWindow()
	ns.After(0, function()
		local G = Polestar and Polestar.UI and Polestar.UI.GuideFrame
		local E = Polestar and Polestar.Engine
		if G and G.FillHere and E then pcall(G.FillHere, E) end
		local OT = Polestar and Polestar.UI and Polestar.UI.OtherTabCard
		if OT and OT.Check then pcall(OT.Check) end
		if G and G.Layout then pcall(G.Layout) end
	end)
end
