local ADDON, ns = ...
_G.PolestarOffRoad = ns

ns.ADDON = ADDON
ns.PACK_ID = "off-road"
ns.GUIDE_ID = "off-road/current"
ns.VERSION = "0.4.0"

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
-- Dedupe model (Integrate):
--   • Off Road blue card: skip only what's on the LIVE STEP (not While you're here)
--   • While you're here: hide lines whose quest is already on the Off Road card
-- So the card owns side quests; While you're here doesn't repeat them.
--------------------------------------------------------------------------------

local function addQuest(set, q)
	q = tonumber(q)
	if q then set[q] = true end
end

-- Quests on the live step only.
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

local function addName(set, s)
	if type(s) ~= "string" or s == "" then return end
	s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	s = s:gsub("%s+%d+%s*/%s*%d+.*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
	if #s < 5 then return end
	set[s:lower()] = true
	local m = s:match("^[Cc]ollect%s+(.+)$") or s:match("^[Kk]ill%s+(.+)$")
	if m then set[m:lower()] = true end
end

local function takeStops(quests, names, stops)
	for _, s in ipairs(stops or {}) do
		addQuest(quests, s.quest)
		for q in pairs(s.quests or {}) do addQuest(quests, q) end
		addName(names, s.title)
		addName(names, s.detail)
		for _, g in ipairs(s.goals or {}) do
			addQuest(quests, g.quest)
			addName(names, g.itemName or g.target or g.npcName or g.objName or g.subject or g.text)
		end
	end
end

-- Quests + names on Off Road / Dungeon prep cards (and the Off Road guide route
-- while Integrate is on — so While you're here doesn’t keep an “Off Road” line).
function ns.CardQuestSet()
	local quests, names = {}, {}
	if ns.Integrate and ns.Integrate.Stops then takeStops(quests, names, ns.Integrate.Stops()) end
	if ns.DungeonPrep and ns.DungeonPrep.Stops then takeStops(quests, names, ns.DungeonPrep.Stops()) end
	if ns.GuidePanel and ns.GuidePanel.AllStops then takeStops(quests, names, ns.GuidePanel.AllStops()) end
	if ns.Settings and ns.Settings.Get("integrateSideQuests") and ns.Route and ns.Route.Stops then
		takeStops(quests, names, ns.Route.Stops())
	end
	return quests, names
end

local function whileHereBlocked(v, quests, names)
	if not v then return false end
	local q = tonumber(v.quest)
	if q and quests[q] then return true end
	for _, field in ipairs({ v.subject, v.hereTitle, v.hereText, v.text, v.itemName, v.target, v.npcName, v.objName }) do
		if type(field) == "string" then
			local low = field:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
			if names[low] then return true end
			for n in pairs(names) do
				if #n >= 5 and low:find(n, 1, true) then return true end
			end
		end
	end
	return false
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

-- Drop stops that are already the live step (keep While-you're-here quests on the card).
function ns.FilterLiveStep(stops)
	local live = ns.LiveStepQuests()
	local out = {}
	for _, s in ipairs(stops or {}) do
		if not ns.StopOnLiveStep(s, live) then
			out[#out + 1] = s
		end
	end
	return out
end

-- Back-compat aliases used by older GuidePanel / DungeonPrep paths.
ns.WindowShown = function()
	return ns.LiveStepQuests(), {}, {}
end
ns.StopIsWindowShown = function(stop, quests)
	return ns.StopOnLiveStep(stop, quests or ns.LiveStepQuests())
end
ns.FilterWindowShown = ns.FilterLiveStep

--------------------------------------------------------------------------------
-- While you're here: hide quests the Off Road card already lists.
--------------------------------------------------------------------------------

function ns.InstallWhileHereFilter()
	local E = Polestar and Polestar.Engine
	if not (E and type(E.GetWhileHereList) == "function") then return end
	-- Re-bind if Engine replaced the function after our first hook.
	if E.GetWhileHereList._orFilter then return end
	local orig = E.GetWhileHereList
	local function filtered(...)
		local list = orig(...)
		local quests, names = ns.CardQuestSet()
		if not next(quests) and not next(names) then return list end
		local out = {}
		for _, v in ipairs(list or {}) do
			if not whileHereBlocked(v, quests, names) then
				out[#out + 1] = v
			end
		end
		return out
	end
	filtered._orFilter = true
	E.GetWhileHereList = filtered
end

function ns.RefreshGuideWindow()
	ns.InstallWhileHereFilter()
	ns.After(0, function()
		ns.InstallWhileHereFilter()
		local G = Polestar and Polestar.UI and Polestar.UI.GuideFrame
		local E = Polestar and Polestar.Engine
		if G and G.FillHere and E then pcall(G.FillHere, E) end
		if G and G.Layout then pcall(G.Layout) end
	end)
end

ns.After(0, ns.InstallWhileHereFilter)
ns.After(0.5, ns.InstallWhileHereFilter)
ns.After(2, ns.InstallWhileHereFilter)
if Polestar and Polestar.On then
	Polestar.On("GUIDE_CHANGED", function()
		ns.After(0, ns.InstallWhileHereFilter)
	end)
	Polestar.On("WHILE_HERE_CHANGED", function()
		ns.InstallWhileHereFilter()
	end)
end
