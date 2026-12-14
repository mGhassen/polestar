local ADDON, ns = ...
_G.PolestarOffRoad = ns

ns.ADDON = ADDON
ns.PACK_ID = "off-road"
ns.GUIDE_ID = "off-road/current"
ns.VERSION = "0.4.2"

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
