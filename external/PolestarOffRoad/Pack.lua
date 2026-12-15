--[[
	Pack registration, hub Route section, slash commands, event wiring.
]]

local ADDON, ns = ...

local API = Polestar and Polestar.API
if not (API and API.version == 1) then
	ns.Print("Needs Polestar with API version 1.")
	return
end

local ok, err = Polestar.RegisterPack({
	addon = ADDON,
	id = ns.PACK_ID,
	format = 11,
	title = "Off Road",
	author = "Schmenka",
	version = ns.VERSION,
	license = "MIT",
	notes = "Off-route planner: open + → Off Road, pick a zone, then Start guide.",
})
if not ok then
	ns.Print("RegisterPack failed: " .. tostring(err))
	return
end

-- Must register a guide at load: a pack with zero guides is marked "broken"
-- and later RegisterGuide / SetGuide fail ("pack broken"). Listed under
-- Miscellaneous; Start still goes through the Off Road rail.
do
	local regOk, regErr = Polestar.RegisterGuide(ns.Route.StubGuide())
	if not regOk then
		ns.Print("RegisterGuide failed: " .. tostring(regErr))
		return
	end
end

if not ns.Page.Register() then
	ns.Print("Could not register hub section Off Road (Polestar UI missing?). Use /or on.")
end

--------------------------------------------------------------------------------
-- Map layer follows our guide tab only (started from the Off Road rail)
--------------------------------------------------------------------------------

local function syncActive(guideId)
	if guideId == ns.GUIDE_ID then
		ns.Map.Activate()
		ns.Route.RequestPlan(false, true)
	else
		ns.Map.Deactivate()
	end
	if ns.Integrate then ns.Integrate.OnGuideChanged(guideId) end
	if ns.DungeonPrep then ns.DungeonPrep.OnGuideChanged(guideId) end
end

Polestar.On("GUIDE_CHANGED", function(guideId)
	ns.After(0, function() syncActive(guideId) end)
end)

Polestar.On("TABS_CHANGED", function()
	ns.After(0, function()
		if ns.Route.IsActive() then
			ns.Map.Activate()
		else
			ns.Map.Deactivate()
		end
	end)
end)

--------------------------------------------------------------------------------
-- Replan on quest log / zone while guide is open; refresh page preview on zone
--------------------------------------------------------------------------------

local events = CreateFrame("Frame")
events:RegisterEvent("QUEST_LOG_UPDATE")
events:RegisterEvent("QUEST_ACCEPTED")
events:RegisterEvent("QUEST_REMOVED")
events:RegisterEvent("QUEST_TURNED_IN")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("PLAYER_CONTROL_LOST")
events:RegisterEvent("PLAYER_CONTROL_GAINED")
events:RegisterEvent("ADDON_LOADED")

-- Taxi: GetBestMapForUnit stays the continent for the whole flight, so a
-- zone event mid-air plans continent-wide cards. Landing often fires no new
-- zone event (that zone already changed overhead). Refresh once the player
-- map is a region again — the client keeps the continent for a moment after
-- the gryphon lands.
local aloft

local function onTaxi()
	return UnitOnTaxi and UnitOnTaxi("player") and true or false
end

local function mapIsWide(map)
	if not map then return true end
	local C = Polestar and Polestar.Compat
	if C and C.IsWideMap then return C.IsWideMap(map) and true or false end
	local info = C_Map and C_Map.GetMapInfo and C_Map.GetMapInfo(map)
	local t = info and info.mapType
	return type(t) == "number" and t < 3
end

local function refreshPlans(force)
	local UI = Polestar and Polestar.UI
	local P = UI and UI.Picker
	local onPage = P and P.Section and P.Section() == "OffRoad"
	if ns.Route.IsOpen() or onPage then ns.Route.Plan(force) end
	if ns.Settings and ns.Settings.Get("integrateSideQuests") then
		ns.Integrate.Request(force)
	end
	if ns.Settings and ns.Settings.Get("dungeonPrep") then
		ns.DungeonPrep.Request(force)
	end
end

local function refreshAfterLanding(tries)
	if onTaxi() then
		aloft = true
		return
	end
	local from = Polestar and Polestar.PlayerPoint and Polestar.PlayerPoint()
	if mapIsWide(from and from.map) and tries < 6 then
		ns.After(0.4, function() refreshAfterLanding(tries + 1) end)
		return
	end
	aloft = nil
	refreshPlans(true)
end

-- Init settings as soon as our SV loads (also safe if already loaded).
local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:SetScript("OnEvent", function(self, _, name)
	if name ~= ADDON then return end
	self:UnregisterEvent("ADDON_LOADED")
	ns.Settings.Init()
	if ns.WhatsNew and ns.WhatsNew.OnReady then ns.WhatsNew.OnReady() end
	if ns.WhatsNew and ns.WhatsNew.MaybeShowLogin then
		ns.After(1, function() ns.WhatsNew.MaybeShowLogin() end)
	end
	ns.Settings.OnChange(function(key)
		if ns.Settings.AffectsMap(key) or key == "hideInInstances" or key == "hideInRaids" then
			if ns.Map and ns.Map.IsActive and ns.Map.IsActive() then
				ns.Map.Refresh()
			end
		end
		if key == "integrateSideQuests" then
			if ns.Settings.Get("integrateSideQuests") then
				ns.Integrate.Request(true)
			else
				ns.Integrate.Clear()
			end
		elseif key == "dungeonPrep" then
			if ns.Settings.Get("dungeonPrep") then
				ns.DungeonPrep.Request(true)
			else
				ns.DungeonPrep.Clear()
			end
		elseif ns.Settings.Replans(key) then
			ns.Route.Plan(true)
			if ns.Settings.Get("integrateSideQuests") then
				ns.Integrate.Request(true)
			end
			if ns.Settings.Get("dungeonPrep") then
				ns.DungeonPrep.Request(true)
			end
		end
		if ns.Page and ns.Page.RefreshSettings then ns.Page.RefreshSettings() end
	end)
end)

events:SetScript("OnEvent", function(_, event, arg1)
	if event == "ADDON_LOADED" then
		if arg1 == "Blizzard_WorldMap" and ns.Map.IsActive() then
			ns.Map.Refresh()
		end
		return
	end
	if event == "PLAYER_CONTROL_LOST" then
		ns.After(0.5, function()
			if onTaxi() then aloft = true end
		end)
		return
	end
	if event == "PLAYER_CONTROL_GAINED" then
		if aloft or onTaxi() then
			ns.After(0.4, function() refreshAfterLanding(0) end)
		end
		return
	end
	if event == "PLAYER_REGEN_ENABLED" then
		refreshPlans(true)
		return
	end
	local UI = Polestar and Polestar.UI
	local P = UI and UI.Picker
	local onPage = P and P.Section and P.Section() == "OffRoad"
	local integrating = ns.Settings and ns.Settings.Get("integrateSideQuests")
	local dungeonPrep = ns.Settings and ns.Settings.Get("dungeonPrep")
	-- Zone change / login: rebuild Off Road region cards.
	local zoneEvent = event == "ZONE_CHANGED_NEW_AREA" or event == "PLAYER_ENTERING_WORLD"
	if ns.Route.IsOpen() or onPage then
		ns.Route.Plan(zoneEvent)
	end
	if integrating then
		ns.Integrate.Request(zoneEvent and true or false)
	end
	if dungeonPrep then
		ns.DungeonPrep.Request(zoneEvent and true or false)
	end
end)

-- First paint after load if Integrate is already on.
ns.After(1.5, function()
	if ns.Settings and ns.Settings.Get("integrateSideQuests") then
		ns.Integrate.Request(true)
	end
	if ns.Settings and ns.Settings.Get("dungeonPrep") then
		ns.DungeonPrep.Request(true)
	end
end)

-- Available-quest churn (planAhead) — signature picks up the new list.
if Polestar and Polestar.On then
	Polestar.On("QUESTDB_UPDATED", function()
		local mode = ns.Settings and ns.Settings.Get("planAhead")
		if not mode or mode == "off" then return end
		local UI = Polestar.UI
		local P = UI and UI.Picker
		local onPage = P and P.Section and P.Section() == "OffRoad"
		if ns.Route.IsOpen() or onPage then
			ns.Route.Plan(false)
		end
	end)
end

--------------------------------------------------------------------------------
-- Skip a step / quest → drop it from the Off Road plan (map + guide steps)
--------------------------------------------------------------------------------

local function isOurGuide(id)
	if not id then return false end
	if id == ns.GUIDE_ID then return true end
	local integ = ns.Integrate and ns.Integrate.IntegratedId and ns.Integrate.IntegratedId()
	return integ and id == integ
end

local function questsOnStep(guideId, stepIndex)
	local Guides = Polestar and Polestar.Guides
	local g = Guides and Guides.Get and Guides.Get(guideId)
	local st = g and g.steps and g.steps[stepIndex]
	local out = {}
	if not st then return out end
	for _, goal in ipairs(st.goals or {}) do
		if goal.quest then out[goal.quest] = true end
	end
	return out
end

local function pruneStops(quests)
	local kept, ids = {}, {}
	for _, stop in ipairs(ns.Route.Stops() or {}) do
		local drop
		for q in pairs(stop.quests or {}) do
			if quests[q] then drop = true; break end
		end
		if not drop then
			kept[#kept + 1] = stop
			for q in pairs(stop.quests or {}) do ids[q] = true end
		end
	end
	if ns.Route.ReplaceStops then
		ns.Route.ReplaceStops(kept, ids)
	end
	if ns.Map and ns.Map.IsActive and ns.Map.IsActive() then ns.Map.Refresh() end
end

-- touch: { side?, dungeon?, route? } — only replan what this change owns.
local function refreshAfterIgnore(touch)
	touch = touch or { side = true, dungeon = true, route = true }
	if touch.route ~= false then
		if ns.Route.IsOpen and ns.Route.IsOpen() then
			ns.Route.PlanNow()
		elseif ns.Route.PlanPreview then
			ns.Route.PlanPreview(true)
		end
	end
	if touch.side and ns.Integrate and ns.Integrate.Request then
		ns.Integrate.Request(true)
	end
	if touch.dungeon and ns.DungeonPrep and ns.DungeonPrep.Request then
		ns.DungeonPrep.Request(true)
	end
	if ns.GuidePanel and ns.GuidePanel.Refresh then ns.GuidePanel.Refresh() end
	-- Hub list must update before async PlanPreview finishes.
	if ns.Page and ns.Page.RefreshIfVisible then ns.Page.RefreshIfVisible() end
end

local function questSet(quests)
	local set = {}
	for k, v in pairs(quests or {}) do
		local q
		if type(k) == "number" and v == true then
			q = k
		else
			q = tonumber(v) or tonumber(k)
		end
		q = tonumber(q)
		if q then set[q] = true end
	end
	return set
end

-- on = true → back on the route/card; false → hide (same as card X / Skip).
-- meta (optional): { title, level, card = "side"|"dungeon" } when hiding.
-- opts.unknownSource: engine skip / tick with no card — refresh both cards.
function ns.SetQuestsOnRoute(quests, on, meta, opts)
	local set = questSet(quests)
	if not next(set) then return end

	local touch = { side = false, dungeon = false, route = true }
	local unknown = opts and opts.unknownSource

	for q in pairs(set) do
		if on then
			local m = ns.Settings.GetIgnoredMeta and ns.Settings.GetIgnoredMeta(q)
			local card = (m and m.card) or "side"
			touch[card] = true
			ns.Settings.IgnoreQuest(q, false)
		else
			local card = (meta and meta.card) or "side"
			touch[card] = true
			if unknown or not (meta and meta.card) then
				touch.side, touch.dungeon = true, true
			end
			ns.Settings.IgnoreQuest(q, true, meta)
		end
	end

	if not on then pruneStops(set) end
	refreshAfterIgnore(touch)
end

function ns.SetQuestOnRoute(q, on, meta, opts)
	q = tonumber(q)
	if not q then return end
	ns.SetQuestsOnRoute({ [q] = true }, on, meta, opts)
end

function ns.ClearIgnoredQuests()
	local touch = { side = false, dungeon = false, route = true }
	for _, e in ipairs(ns.Settings.ListIgnoredQuests() or {}) do
		if e.card == "dungeon" then touch.dungeon = true else touch.side = true end
	end
	if not (touch.side or touch.dungeon) then
		touch.side, touch.dungeon = true, true
	end
	ns.Settings.ClearAllIgnored()
	refreshAfterIgnore(touch)
end

local function ignoreAndReplan(quests)
	ns.SetQuestsOnRoute(quests, false, nil, { unknownSource = true })
end

local function restoreAndReplan(quests)
	ns.SetQuestsOnRoute(quests, true)
end

local function questsForGoal(guideId, stepIndex, goalIndex)
	local Guides = Polestar and Polestar.Guides
	local g = Guides and Guides.Get and Guides.Get(guideId)
	local st = g and g.steps and g.steps[stepIndex]
	local goal = st and st.goals and st.goals[goalIndex]
	if goal and goal.quest then return { [goal.quest] = true } end
	-- goto / task tick: drop every quest on that stop.
	return questsOnStep(guideId, stepIndex)
end

local function isManualTick(guideId, stepIndex, goalIndex)
	local CS = Polestar and Polestar.CharState
	local st = CS and CS()
	local m = st and st.manual and st.manual[guideId]
	return m and m[stepIndex .. ":" .. goalIndex] == "tick"
end

if Polestar and Polestar.On then
	Polestar.On("PLAYER_SKIPPED_STEP", function(guideId, stepIndex)
		if not isOurGuide(guideId) then return end
		ignoreAndReplan(questsOnStep(guideId, stepIndex))
	end)
	Polestar.On("PLAYER_SKIPPED_QUEST", function(questID)
		if not (ns.Route.IsOpen and ns.Route.IsOpen()) then return end
		ignoreAndReplan({ [questID] = true })
	end)
	Polestar.On("PLAYER_UNSKIPPED_QUEST", function(questID)
		restoreAndReplan({ [questID] = true })
	end)
end

-- Clear ignore when the quest leaves the log.
do
	local clearFrame = CreateFrame("Frame")
	clearFrame:RegisterEvent("QUEST_REMOVED")
	clearFrame:RegisterEvent("QUEST_TURNED_IN")
	clearFrame:SetScript("OnEvent", function(_, _, questID)
		if questID then ns.Settings.ClearIgnoredQuest(questID) end
	end)
end

-- Undo skip / tick on our guide: put those quests back into the plan.
if Polestar and Polestar.Engine then
	local E = Polestar.Engine
	if hooksecurefunc then
		hooksecurefunc(E, "Unskip", function(stepIndex)
			local g = E.GetGuide and E.GetGuide()
			if not (g and isOurGuide(g.id)) then return end
			restoreAndReplan(questsOnStep(g.id, stepIndex))
		end)
	end
	-- Tick / untick: wrap so we see before→after (hooksecurefunc loses the return).
	if E.ToggleGoal and not E._offRoadToggleGoal then
		local orig = E.ToggleGoal
		E._offRoadToggleGoal = true
		function E.ToggleGoal(stepIndex, goalIndex)
			local g = E.GetGuide and E.GetGuide()
			local ours = g and isOurGuide(g.id)
			local before = ours and isManualTick(g.id, stepIndex, goalIndex)
			local ok = orig(stepIndex, goalIndex)
			if not ok or not ours then return ok end
			local after = isManualTick(g.id, stepIndex, goalIndex)
			local qs = questsForGoal(g.id, stepIndex, goalIndex)
			if after and not before then
				ignoreAndReplan(qs)
			elseif before and not after then
				restoreAndReplan(qs)
			end
			return ok
		end
	end
end

--------------------------------------------------------------------------------
-- Slash
--------------------------------------------------------------------------------

SLASH_POLESTAROFFROAD1 = "/offroad"
SLASH_POLESTAROFFROAD2 = "/or"
SLASH_POLESTAROFFROAD3 = "/zr"
SLASH_POLESTAROFFROAD4 = "/zoneroute"

SlashCmdList.POLESTAROFFROAD = function(msg)
	msg = type(msg) == "string" and msg:lower():match("^%s*(%S*)") or ""
	if msg == "off" then
		if ns.Route.Stop() then
			ns.Print("Off.")
		else
			ns.Print("Off Road is not open.")
		end
		return
	end
	if msg == "plan" or msg == "refresh" then
		ns.Route.PlanNow()
		ns.Print("Replanning.")
		return
	end
	if msg == "unskip" then
		ns.ClearIgnoredQuests()
		ns.Print("Cleared skipped quests from the route — replanning.")
		return
	end
	if msg == "page" or msg == "menu" then
		if ns.Page.Show then ns.Page.Show() end
		return
	end
	if msg == "whatsnew" or msg == "new" then
		if ns.WhatsNew and ns.WhatsNew.Show then ns.WhatsNew.Show() end
		return
	end
	-- on / default
	local okStart, why = ns.Route.Start()
	if not okStart then
		ns.Print("Could not open Off Road (" .. tostring(why) .. ").")
		return
	end
	ns.Print("Guide started — use + → Off Road.")
end

ns.Print("Loaded. Open + → Off Road to plan a zone, then Start guide.")
