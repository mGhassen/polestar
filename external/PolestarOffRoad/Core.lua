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
-- Dedupe (Integrate):
--   • Off Road card: skip live step + While-here lines from THIS GUIDE's later
--     steps (step > 0). Do NOT skip Engine off-route lines (negative step) —
--     those ARE the side quests the card is for (filtering them emptied it).
--   • While you're here: drop Off Road–labeled lines, and drop quests the
--     Off Road card already lists (card owns those).
--   • Other-tab tip: never tip for the Off Road guide while Integrate is on.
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

-- Lua 5.1: cannot stick fields on functions — keep hook state in upvalues.
local whileHereOrig -- Engine.GetWhileHereList before our wrap
local whileHereHooked

-- While-here quests from the loaded guide's own later steps only (step > 0).
-- Engine uses negative steps for off-route / stranded / later-guide lines —
-- those must NOT block the Off Road card.
function ns.WhileHereQuests()
	local set = {}
	local E = Polestar and Polestar.Engine
	if not (E and E.GetWhileHereList) then return set end
	local orig = whileHereOrig or E.GetWhileHereList
	local ok, list = pcall(orig)
	if not ok or type(list) ~= "table" then return set end
	for _, v in ipairs(list) do
		local step = tonumber(v.step) or tonumber(v.firstStep)
		if step and step > 0 then
			addQuest(set, v.quest)
		end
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

-- Quests + names on Off Road / Dungeon prep cards.
function ns.CardQuestSet()
	local quests, names = {}, {}
	if ns.Integrate and ns.Integrate.Stops then takeStops(quests, names, ns.Integrate.Stops()) end
	if ns.DungeonPrep and ns.DungeonPrep.Stops then takeStops(quests, names, ns.DungeonPrep.Stops()) end
	if ns.GuidePanel and ns.GuidePanel.AllStops then takeStops(quests, names, ns.GuidePanel.AllStops()) end
	return quests, names
end

-- Live step + While you're here — what the Off Road card must not repeat.
function ns.WindowShownQuests()
	local set = ns.LiveStepQuests()
	for q in pairs(ns.WhileHereQuests()) do set[q] = true end
	return set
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

-- Drop stops already on the live step or in While you're here.
function ns.FilterWindowShown(stops)
	local block = ns.WindowShownQuests()
	local out = {}
	for _, s in ipairs(stops or {}) do
		if not ns.StopOnLiveStep(s, block) then
			out[#out + 1] = s
		end
	end
	return out
end

-- Back-compat: older call sites.
ns.FilterLiveStep = ns.FilterWindowShown
ns.WindowShown = function()
	return ns.WindowShownQuests(), {}, {}
end

--------------------------------------------------------------------------------
-- While you're here: hide the Off Road–labeled duplicate only.
--------------------------------------------------------------------------------

local function fieldHasOffRoad(s)
	if type(s) ~= "string" or s == "" then return false end
	local low = s:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	return low:find("off road", 1, true) ~= nil or low:find("off-road", 1, true) ~= nil
end

local function isOffRoadWhileHereLine(v)
	if not v then return false end
	for _, field in ipairs({
		v.hereText, v.text, v.subject, v.hereTitle, v.hereSub, v.keptFor, v.detail,
	}) do
		if fieldHasOffRoad(field) then return true end
	end
	-- Off Road guide route open: drop a while-here line that is the Off Road
	-- tab's own surfacing of a quest already listed as a normal while-here row.
	-- Detected by matching Route.Stops AND (another row for same quest exists
	-- without Off Road label) — handled in the filter loop below via quest set.
	return false
end

function ns.InstallWhileHereFilter()
	local E = Polestar and Polestar.Engine
	if not (E and type(E.GetWhileHereList) == "function") then return end
	-- Re-bind if Engine replaced the function after our first hook.
	if whileHereHooked and E.GetWhileHereList ~= whileHereHooked then
		whileHereHooked, whileHereOrig = nil, nil
	end
	if whileHereHooked then return end
	local orig = E.GetWhileHereList
	whileHereOrig = orig
	local function filtered(...)
		local list = orig(...)
		if type(list) ~= "table" or #list == 0 then return list end

		-- Quests the Off Road / dungeon cards already list → card owns them.
		local cardQ = {}
		if ns.Integrate and ns.Integrate.Stops then takeStops(cardQ, {}, ns.Integrate.Stops()) end
		if ns.DungeonPrep and ns.DungeonPrep.Stops then takeStops(cardQ, {}, ns.DungeonPrep.Stops()) end
		if ns.GuidePanel and ns.GuidePanel.AllStops then takeStops(cardQ, {}, ns.GuidePanel.AllStops()) end

		-- Off Road guide tab route (when open): used to collapse dups.
		local routeQ = {}
		if ns.Route and ns.Route.IsOpen and ns.Route.IsOpen() and ns.Route.Stops then
			takeStops(routeQ, {}, ns.Route.Stops())
		end

		local pass = {}
		for _, v in ipairs(list) do
			local q = tonumber(v.quest)
			-- Drop Off Road–labeled lines.
			if isOffRoadWhileHereLine(v) then
				-- skip
			-- Drop off-route / any line the blue card already shows.
			elseif q and cardQ[q] then
				-- skip
			else
				pass[#pass + 1] = v
			end
		end

		-- Off Road tab open → one while-here row per quest on that route.
		if next(routeQ) then
			local best = {}
			for _, v in ipairs(pass) do
				local q = tonumber(v.quest)
				if q and routeQ[q] then
					local prev = best[q]
					if not prev then
						best[q] = v
					elseif isOffRoadWhileHereLine(prev) and not isOffRoadWhileHereLine(v) then
						best[q] = v
					end
				end
			end
			local out, used = {}, {}
			for _, v in ipairs(pass) do
				local q = tonumber(v.quest)
				if q and routeQ[q] then
					if best[q] == v and not used[q] then
						used[q] = true
						out[#out + 1] = v
					end
				else
					out[#out + 1] = v
				end
			end
			return out
		end
		return pass
	end
	whileHereHooked = filtered
	E.GetWhileHereList = filtered
end

-- Other-tab tip: do NOT filter Engine.OtherTabPlaces. Polestar's
-- guideWindow.otherTabNear (exposed in Off Road settings) is the only switch.

function ns.RefreshGuideWindow()
	ns.InstallWhileHereFilter()
	ns.After(0, function()
		ns.InstallWhileHereFilter()
		local G = Polestar and Polestar.UI and Polestar.UI.GuideFrame
		local E = Polestar and Polestar.Engine
		if G and G.FillHere and E then pcall(G.FillHere, E) end
		local OT = Polestar and Polestar.UI and Polestar.UI.OtherTabCard
		if OT and OT.Check then pcall(OT.Check) end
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
