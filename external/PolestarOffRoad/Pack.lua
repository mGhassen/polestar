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
events:RegisterEvent("ADDON_LOADED")

-- Init settings as soon as our SV loads (also safe if already loaded).
local boot = CreateFrame("Frame")
boot:RegisterEvent("ADDON_LOADED")
boot:SetScript("OnEvent", function(self, _, name)
	if name ~= ADDON then return end
	self:UnregisterEvent("ADDON_LOADED")
	ns.Settings.Init()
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
		elseif ns.Settings.Replans(key) then
			ns.Route.Plan(true)
			if ns.Settings.Get("integrateSideQuests") then
				ns.Integrate.Request(true)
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
	local UI = Polestar and Polestar.UI
	local P = UI and UI.Picker
	local onPage = P and P.Section and P.Section() == "OffRoad"
	local integrating = ns.Settings and ns.Settings.Get("integrateSideQuests")
	if event == "PLAYER_REGEN_ENABLED" then
		if ns.Route.IsOpen() or onPage then ns.Route.Plan(true) end
		if integrating then ns.Integrate.Request(true) end
		return
	end
	if ns.Route.IsOpen() or onPage then
		ns.Route.Plan(false)
	end
	if integrating then
		ns.Integrate.Request(false)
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
	if msg == "page" or msg == "menu" then
		if ns.Page.Show then ns.Page.Show() end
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
