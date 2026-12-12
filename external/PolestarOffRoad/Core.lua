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

local function addTitle(titles, s)
	if type(s) ~= "string" or s == "" then return end
	-- Strip colour codes / counts ("Hand of Dagun  0/1").
	s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	s = s:gsub("%s+%d+%s*/%s*%d+%s*$", ""):gsub("^%s+", ""):gsub("%s+$", "")
	if s == "" then return end
	titles[s:lower()] = true
end

local function addName(titles, s)
	addTitle(titles, s)
	-- "Collect Hand of Dagun" / "Hand in X to Y" → keep the named bit.
	if type(s) ~= "string" then return end
	local plain = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	local m = plain:match("^[Cc]ollect%s+(.+)$")
		or plain:match("^[Kk]ill%s+(.+)$")
		or plain:match("^Accept%s+[“\"']?(.-)[”\"']?$")
		or plain:match("^[Hh]and in%s+[“\"']?(.-)[”\"']?")
	if m then
		m = m:gsub("%s+%d+%s*/%s*%d+.*$", ""):gsub(",%s*%d+%s+more%s*$", "")
		addTitle(titles, m)
	end
end

-- Quests + names the live guide window already lists (live step +
-- While you're here). Off Road cards must not repeat these.
function ns.WindowShown()
	local quests, titles, spots = {}, {}, {}
	local E = Polestar and Polestar.Engine
	if not E then return quests, titles, spots end

	local function takeGoal(g)
		if not g then return end
		local q = tonumber(g.quest)
		if q then quests[q] = true end
		addName(titles, g.subject)
		addName(titles, g.hereTitle)
		addName(titles, g.hereText)
		addName(titles, g.text)
		addName(titles, g.itemName)
		addName(titles, g.target)
		addName(titles, g.npcName)
		addName(titles, g.objName)
		if g.progress and type(g.progress.label) == "string" then
			addName(titles, g.progress.label)
		end
		if g.map and g.x and g.y then
			spots[#spots + 1] = { map = g.map, x = g.x, y = g.y, f = g.f }
		end
	end

	local live = E.GetLiveStep and E.GetLiveStep()
	local guide = E.GetGuide and E.GetGuide()
	local step = guide and live and guide.steps and guide.steps[live]
	if step then
		for _, g in ipairs(step.goals or {}) do takeGoal(g) end
	end
	local view = live and E.GetStepView and E.GetStepView(live)
	if view and view.goals then
		for _, g in ipairs(view.goals) do takeGoal(g) end
	end
	for _, v in ipairs(E.GetWhileHereList and E.GetWhileHereList() or {}) do
		takeGoal(v)
	end
	return quests, titles, spots
end

local function titleHit(titles, s)
	if type(s) ~= "string" or s == "" or not titles then return false end
	local low = s:lower():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
	if titles[low] then return true end
	for t in pairs(titles) do
		if #t >= 5 and (low:find(t, 1, true) or t:find(low, 1, true)) then
			return true
		end
	end
	return false
end

local function nearSpot(stop, spots)
	if not (stop and stop.map and stop.mx and stop.my and spots) then return false end
	for _, p in ipairs(spots) do
		if p.map == stop.map then
			local dx, dy = (p.x or 0) - stop.mx, (p.y or 0) - stop.my
			-- Map % coords: ~3% ≈ same camp / objective.
			if (dx * dx + dy * dy) <= 9 then return true end
		end
	end
	return false
end

local function stopNames(stop)
	local out = { stop.title, stop.detail }
	for _, g in ipairs(stop.goals or {}) do
		out[#out + 1] = g.itemName or g.target or g.npcName or g.objName or g.subject or g.text
	end
	return out
end

-- True when a stop is already on the live step / While you're here.
function ns.StopIsWindowShown(stop, quests, titles, spots)
	if not stop then return false end
	if not quests or not titles then
		local q, t, s = ns.WindowShown()
		quests, titles, spots = quests or q, titles or t, spots or s
	end
	local qid = tonumber(stop.quest)
	if qid and quests[qid] then return true end
	for q in pairs(stop.quests or {}) do
		if quests[tonumber(q) or q] then return true end
	end
	for _, g in ipairs(stop.goals or {}) do
		local gq = tonumber(g.quest)
		if gq and quests[gq] then return true end
	end
	for _, name in ipairs(stopNames(stop)) do
		if titleHit(titles, name) then return true end
	end
	if nearSpot(stop, spots) then return true end
	return false
end

function ns.FilterWindowShown(stops)
	local quests, titles, spots = ns.WindowShown()
	local out = {}
	for _, s in ipairs(stops or {}) do
		if not ns.StopIsWindowShown(s, quests, titles, spots) then
			out[#out + 1] = s
		end
	end
	return out
end

