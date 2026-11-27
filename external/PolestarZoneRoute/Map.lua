--[[
	While Zone Route is the active guide: hide Polestar quest pin layers,
	draw route stops + trail, and hide matching Questie / Blizzard quest pins.
	Pins.* is not in Polestar's versioned public API — may change between releases.
]]

local ADDON, ns = ...

ns.Map = ns.Map or {}
local Map = ns.Map

local LAYER = "zoneroute.stops"
local QUEST_LAYERS = { "quests.objectives", "quests.turnin", "quests.available" }
local active = false
local questieHooked, blizzardHooked, pinLookHooked
local hideSet = {}

-- Distinct fills per stop index (cycle). Turn-ins keep a warm rim.
local PALETTE = {
	{ 0.95, 0.55, 0.22 }, -- orange
	{ 0.30, 0.72, 0.95 }, -- sky
	{ 0.40, 0.82, 0.45 }, -- green
	{ 0.82, 0.42, 0.88 }, -- magenta
	{ 0.95, 0.78, 0.22 }, -- gold
	{ 0.48, 0.52, 0.95 }, -- indigo
	{ 0.95, 0.40, 0.48 }, -- coral
	{ 0.25, 0.82, 0.72 }, -- teal
}
local PIN_SIZE = 30
local PIN_MINI = 24
local TEXT_DARK = { 0.08, 0.09, 0.12, 1 }
local RIM_TURNIN = { 1.0, 0.92, 0.45 }
local RIM_OBJECTIVE = { 1, 1, 1 }

local function stopColor(i, kind)
	local c = PALETTE[((i - 1) % #PALETTE) + 1]
	-- Slightly brighter on the live (first) stop.
	local boost = i == 1 and 1.05 or 1
	local r = math.min(1, c[1] * boost)
	local g = math.min(1, c[2] * boost)
	local b = math.min(1, c[3] * boost)
	return { r, g, b, 1 }, kind == "turnin" and RIM_TURNIN or RIM_OBJECTIVE
end

local function pins()
	return Polestar and Polestar.Pins
end

local function setting(key, default)
	local S = ns.Settings
	if not S then return default end
	local v = S.Get(key)
	if v == nil then return default end
	return v
end

local function restoreQuestLayers()
	local P = pins()
	if not P then return end
	for _, name in ipairs(QUEST_LAYERS) do
		if P.SetLayerVisible then P.SetLayerVisible(name, true) end
	end
end

local function hideQuestLayers()
	if setting("hideQuestPins", true) == false then
		restoreQuestLayers()
		return
	end
	local P = pins()
	if not P then return end
	for _, name in ipairs(QUEST_LAYERS) do
		if P.SetLayerVisible then P.SetLayerVisible(name, false) end
	end
end

local function clearRoute()
	local P = pins()
	if not P then return end
	if P.ClearLayer then P.ClearLayer(LAYER) end
	if P.ClearTrail then P.ClearTrail() end
end

local function inSuppressedInstance()
	local inInst, instType = IsInInstance and IsInInstance()
	if not inInst then return false end
	if instType == "raid" then return setting("hideInRaids", true) ~= false end
	return setting("hideInInstances", true) ~= false
end

local function drawRoute()
	local P = pins()
	if not P then return end
	if inSuppressedInstance() then
		if P.ClearLayer then P.ClearLayer(LAYER) end
		if P.ClearTrail then P.ClearTrail() end
		return
	end
	local showPins = setting("showMapPins", true) ~= false
	local showNums = setting("showStepNumbers", true) ~= false
	local showTrail = setting("showTrail", true) ~= false
	local showMini = setting("showMinimapMarkers", true) ~= false
	local scale = tonumber(setting("markerScale", 1)) or 1
	local miniScale = tonumber(setting("minimapMarkerScale", 1)) or 1
	local limit = tonumber(setting("waypointsShown", 0)) or 0
	local stops = ns.Route.Stops() or {}
	local list, trail = {}, {}
	local drawn = 0

	if showPins then
		for i, stop in ipairs(stops) do
			if limit > 0 and drawn >= limit then break end
			if stop.map and stop.mx and stop.my then
				local fill, rim = stopColor(i, stop.kind)
				local pin = {
					zr = true,
					map = stop.map,
					x = stop.mx,
					y = stop.my,
					f = stop.f,
					size = PIN_SIZE * scale,
					minimapSize = PIN_MINI * miniScale,
					grow = 1.15 * scale,
					color = fill,
					rimColor = rim,
					tooltip = string.format("%d. %s", i, stop.title or "?"),
					priority = math.max(0, 200 - i),
					glow = i == 1,
					pulse = i == 1,
				}
				if showNums then
					pin.text = tostring(i)
					pin.textScale = 0.95
					pin.textOutline = "OUTLINE"
					pin.textColor = TEXT_DARK
				end
				list[#list + 1] = pin
				drawn = drawn + 1
			end
			if showTrail and stop.c and stop.x and stop.y then
				trail[#trail + 1] = { c = stop.c, wx = stop.x, wy = stop.y }
			end
		end
	elseif showTrail then
		for _, stop in ipairs(stops) do
			if stop.c and stop.x and stop.y then
				trail[#trail + 1] = { c = stop.c, wx = stop.x, wy = stop.y }
			end
		end
	end

	if P.SetLayer then
		P.SetLayer(LAYER, list, { world = true, minimap = showMini and true or false })
	end
	if P.SetTrail and #trail > 0 then
		local run = { live = true }
		for i, p in ipairs(trail) do run[i] = p end
		P.SetTrail({ run }, { world = true, minimap = showMini and true or false })
	elseif P.ClearTrail then
		P.ClearTrail()
	end
end

local function rebuildHideSet()
	wipe(hideSet)
	if setting("hideQuestPins", true) == false then return end
	for q in pairs(ns.Route.QuestIds() or {}) do
		hideSet[q] = true
	end
end

--------------------------------------------------------------------------------
-- Questie pin hide
--------------------------------------------------------------------------------

local function applyQuestieIcon(icon)
	if not (icon and icon.data) then return end
	local data = icon.data
	local id = data.Id or data.QuestData and data.QuestData.Id
	local pin = icon
	while pin and not pin.Hide do pin = pin.GetParent and pin:GetParent() end
	if not pin or not pin.Hide then return end
	if id and hideSet[id] and active then
		pin.hiddenByZoneRoute = true
		pin:Hide()
	elseif pin.hiddenByZoneRoute then
		pin.hiddenByZoneRoute = nil
		pin:Show()
	end
end

local function refreshQuestie()
	if not (WorldMapFrame and WorldMapFrame.EnumeratePinsByTemplate and LibStub) then return end
	local hbdPins = LibStub("HereBeDragonsQuestie-Pins-2.0", true)
		or (Questie and Questie.HBDPins)
	if not hbdPins then return end
	local template = hbdPins.worldmapPinTemplate or "HereBeDragonsPinsTemplateQuestie"
	for pin in WorldMapFrame:EnumeratePinsByTemplate(template) do
		if pin.icon then applyQuestieIcon(pin.icon) end
	end
end

local function hookQuestie()
	if questieHooked then return end
	if not (LibStub and WorldMapFrame) then return end
	local hbdPins = LibStub("HereBeDragonsQuestie-Pins-2.0", true)
		or (Questie and Questie.HBDPins)
	local provider = hbdPins and hbdPins.worldmapProvider
	if not provider then return end
	questieHooked = true
	if provider.RefreshAllData then
		hooksecurefunc(provider, "RefreshAllData", function()
			if not active then return end
			rebuildHideSet()
			ns.After(0, refreshQuestie)
		end)
	end
	if provider.HandlePin then
		hooksecurefunc(provider, "HandlePin", function(_, icon)
			if active then applyQuestieIcon(icon) end
		end)
	end
end

--------------------------------------------------------------------------------
-- Blizzard quest pins
--------------------------------------------------------------------------------

local function isFromMixin(provider, mixin)
	if not (provider and mixin) then return false end
	local n = 0
	for k, v in pairs(mixin) do
		if type(v) == "function" and provider[k] == v then n = n + 1 end
	end
	return n >= 2
end

local function applyBlizzard()
	if not (active and WorldMapFrame and WorldMapFrame.EnumeratePinsByTemplate) then return end
	rebuildHideSet()
	for pin in WorldMapFrame:EnumeratePinsByTemplate("QuestPinTemplate") do
		local q = pin.questID or pin.questId
		if q and hideSet[q] then
			pin.hiddenByZoneRoute = true
			pin:Hide()
		elseif pin.hiddenByZoneRoute then
			pin.hiddenByZoneRoute = nil
			pin:Show()
		end
	end
end

local function hookBlizzard()
	if blizzardHooked or not WorldMapFrame then return end
	blizzardHooked = true
	for provider in pairs(WorldMapFrame.dataProviders or {}) do
		if isFromMixin(provider, QuestDataProviderMixin) or isFromMixin(provider, QuestBlobDataProviderMixin) then
			if provider.RefreshAllData then
				hooksecurefunc(provider, "RefreshAllData", function()
					if active then ns.After(0, applyBlizzard) end
				end)
			end
		end
	end
end

--------------------------------------------------------------------------------
-- Public
--------------------------------------------------------------------------------

local function hookPinLook()
	if pinLookHooked then return end
	local P = pins()
	if not (P and P.ApplyLook) then return end
	pinLookHooked = true
	hooksecurefunc(P, "ApplyLook", function(f, p)
		if not (active and p and p.zr and f and f.text) then return end
		-- Optical center: number fonts sit a hair high in the disc.
		f.text:SetJustifyH("CENTER")
		f.text:SetJustifyV("MIDDLE")
		f.text:ClearAllPoints()
		f.text:SetPoint("CENTER", f, "CENTER", 0, 1)
		if f.text.SetDrawLayer then f.text:SetDrawLayer("OVERLAY", 7) end
	end)
end

function Map.Activate()
	if active then
		Map.Refresh()
		return
	end
	active = true
	hideQuestLayers()
	hookPinLook()
	hookQuestie()
	hookBlizzard()
	Map.Refresh()
end

function Map.Deactivate()
	if not active then return end
	active = false
	clearRoute()
	restoreQuestLayers()
	wipe(hideSet)
	applyBlizzard()
	refreshQuestie()
end

function Map.Refresh()
	if not active then return end
	hideQuestLayers()
	rebuildHideSet()
	drawRoute()
	applyBlizzard()
	refreshQuestie()
end

function Map.IsActive()
	return active
end
