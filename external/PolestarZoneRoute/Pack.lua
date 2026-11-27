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
	title = "Zone Route",
	author = "Schmenka",
	version = ns.VERSION,
	license = "MIT",
	notes = "Zone quest route: open + → Route, pick a zone, then Start guide.",
})
if not ok then
	ns.Print("RegisterPack failed: " .. tostring(err))
	return
end

-- No RegisterGuide at load: keep it out of Guides / Community. The guide is
-- registered only when the player hits Start on the Route rail.

if not ns.Page.Register() then
	ns.Print("Could not register hub section Route (Polestar UI missing?). Use /zr on.")
end

--------------------------------------------------------------------------------
-- Map layer follows our guide tab only (started from the Route rail)
--------------------------------------------------------------------------------

local function syncActive(guideId)
	if guideId == ns.GUIDE_ID then
		ns.Map.Activate()
		ns.Route.RequestPlan(false, true)
	else
		ns.Map.Deactivate()
	end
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
		if ns.Settings.Replans(key) then
			ns.Route.Plan(true)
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
	local onPage = P and P.Section and P.Section() == "Route"
	if event == "PLAYER_REGEN_ENABLED" then
		if ns.Route.IsOpen() or onPage then ns.Route.Plan(true) end
		return
	end
	-- Quest log / zone: one settled plan, signature-gated (not every event).
	if ns.Route.IsOpen() or onPage then
		ns.Route.Plan(false)
	end
end)

--------------------------------------------------------------------------------
-- Slash
--------------------------------------------------------------------------------

SLASH_POLESTARZONEROUTE1 = "/zoneroute"
SLASH_POLESTARZONEROUTE2 = "/zr"

SlashCmdList.POLESTARZONEROUTE = function(msg)
	msg = type(msg) == "string" and msg:lower():match("^%s*(%S*)") or ""
	if msg == "off" then
		if ns.Route.Stop() then
			ns.Print("Off.")
		else
			ns.Print("Zone route is not open.")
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
		ns.Print("Could not open Zone route (" .. tostring(why) .. ").")
		return
	end
	ns.Print("Guide started — use + → Route.")
end

ns.Print("Loaded. Open + → Route to plan a zone, then Start guide.")
