--[[
	While Off Road is the active guide: hide Polestar quest pin layers,
	draw route stops + trail, and hide matching Questie / Blizzard quest pins.
	Pins.* is not in Polestar's versioned public API — may change between releases.
]]

local ADDON, ns = ...

ns.Map = ns.Map or {}
local Map = ns.Map

local LAYER = "zoneroute.stops"
local QUEST_LAYERS = { "quests.objectives", "quests.turnin", "quests.available" }
local active = false
local questieHooked, blizzardHooked
local hideSet = {}

-- Polestar map: medallion glyphs; step # on badge (map marks hide text).
local PIN_SIZE = 22
local PIN_MINI = 18

local COLOR_GOAL = {
	kill = "danger",
	collect = "item",
	interact = "place",
	talk = "place",
	use = "item",
	complete = "place",
	accept = "quest",
	turnin = "quest",
	pickup = "quest",
}

local function themeRGBA(name, fallback)
	local T = Polestar and Polestar.Theme
	if T and T.Color then
		local ok, r, g, b, a = pcall(T.Color, name)
		if ok and type(r) == "number" then return { r, g, b, a or 1 } end
	end
	return fallback
end

local function stopTint(stop)
	local t = stop.kind == "pickup" and "accept"
		or stop.kind == "turnin" and "turnin"
		or stop.goalType
		or (stop.goals and stop.goals[1] and stop.goals[1].t)
	local token = (t and COLOR_GOAL[t]) or COLOR_GOAL[stop.kind] or "quest"
	return themeRGBA(token, { 0.90, 0.73, 0.40, 1 })
end

-- Trail needs continent + world yards. Stops sometimes only have map %.
local function trailPoint(stop)
	if stop.c and stop.x and stop.y then
		return { c = stop.c, wx = stop.x, wy = stop.y }
	end
	if not (stop.map and stop.mx and stop.my) then return nil end
	local Compat = Polestar and Polestar.Compat
	if not (Compat and Compat.MapToWorld) then return nil end
	local c, wx, wy = Compat.MapToWorld(stop.map, stop.mx, stop.my, stop.f)
	if not (c and wx and wy) then return nil end
	return { c = c, wx = wx, wy = wy }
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

local function inSuppressedInstance()
	local inInst, instType = IsInInstance and IsInInstance()
	if not inInst then return false end
	if instType == "raid" then return setting("hideInRaids", true) ~= false end
	return setting("hideInInstances", true) ~= false
end

-- Own SetTrail calls flip this so the arrow's SetTrail hook can restore us.
local publishingTrail = false

local function buildTrail(stops)
	local trail = {}
	for _, stop in ipairs(stops or {}) do
		local pt = trailPoint(stop)
		if pt then trail[#trail + 1] = pt end
	end
	return trail
end

local function publishTrail(trail, showMini)
	local P = pins()
	if not (P and P.SetTrail) then return end
	if not trail or #trail == 0 then
		if P.ClearTrail then
			publishingTrail = true
			P.ClearTrail()
			publishingTrail = false
		end
		return
	end
	local run = { live = true }
	for i, p in ipairs(trail) do run[i] = p end
	publishingTrail = true
	P.SetTrail({ run }, {
		world = true,
		minimap = showMini and true or false,
		color = themeRGBA("accent", { 0.90, 0.73, 0.40 }),
	})
	publishingTrail = false
end

local function clearRoute()
	local P = pins()
	if not P then return end
	if P.ClearLayer then P.ClearLayer(LAYER) end
	publishTrail(nil, false)
end

-- Quest-style pin tip (title, level, NPC, objectives) — same shape as Polestar's quest pins.
local function tipRGBA(name, fallback)
	local T = Polestar and Polestar.Theme
	if T and T.Color then
		local ok, r, g, b, a = pcall(T.Color, name)
		if ok and type(r) == "number" then return r, g, b, a or 1 end
	end
	return fallback[1], fallback[2], fallback[3], fallback[4] or 1
end

local function quoted(title)
	local P = Polestar
	if P and P.Quoted and title then return P.Quoted(title) end
	return title and ('"' .. title .. '"') or ""
end

local function questIdsOnStop(stop)
	local ids = {}
	if type(stop.quests) == "table" then
		for q in pairs(stop.quests) do
			q = tonumber(q)
			if q then ids[#ids + 1] = q end
		end
		table.sort(ids)
		return ids
	end
	local q = tonumber(stop.quest)
	if q then ids[1] = q end
	return ids
end

local function stopWho(stop)
	for _, g in ipairs(stop.goals or {}) do
		local who = g.npcName or g.objName
		if type(who) == "string" and who ~= "" then return who end
	end
	local d = stop.detail
	if type(d) == "string" and d ~= "" and d ~= stop.title then return d end
	return nil
end

local function questTooltip(stop, index)
	return function(tt)
		local Compat = Polestar and Polestar.Compat
		local qr, qg, qb = tipRGBA("quest", { 1, 0.84, 0.45, 1 })
		local dr, dg, db = tipRGBA("textDim", { 0.765, 0.793, 0.868, 1 })
		local sr, sg, sb = tipRGBA("success", { 0.42, 0.85, 0.6, 1 })

		local head
		if stop.kind == "turnin" then
			head = string.format("%d. Turn in", index)
		elseif stop.kind == "pickup" then
			head = string.format("%d. Accept", index)
		else
			head = string.format("%d. Objective", index)
		end
		tt:AddLine(head, 1, 1, 1)

		local who = stopWho(stop)
		if who then tt:AddLine(who, dr, dg, db) end

		for _, qid in ipairs(questIdsOnStop(stop)) do
			local title = Compat and Compat.GetQuestTitle and Compat.GetQuestTitle(qid)
			title = title or (stop.quest == qid and stop.title) or ("Quest " .. qid)
			local lvl = Compat and Compat.GetQuestLevel and Compat.GetQuestLevel(qid)
			lvl = tonumber(lvl) or (stop.quest == qid and tonumber(stop.level)) or nil

			if stop.kind == "turnin" then
				tt:AddLine("Turn in: " .. quoted(title), qr, qg, qb)
			elseif stop.kind == "pickup" then
				local line = title
				if lvl and lvl > 0 then line = string.format("%s (%d)", title, lvl) end
				tt:AddLine(line, qr, qg, qb)
			else
				local line = title
				if lvl and lvl > 0 then line = string.format("[%d] %s", lvl, title) end
				tt:AddLine(line, qr, qg, qb)
				for _, o in ipairs(Compat and Compat.GetQuestObjectives and Compat.GetQuestObjectives(qid) or {}) do
					if type(o.text) == "string" and o.text ~= "" then
						local r, g, b = dr, dg, db
						if o.finished then r, g, b = sr, sg, sb end
						tt:AddLine("  " .. o.text, r, g, b)
					end
				end
			end
		end
	end
end

local function drawRoute()
	local P = pins()
	if not P then return end
	if inSuppressedInstance() then
		if P.ClearLayer then P.ClearLayer(LAYER) end
		publishTrail(nil, false)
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
	local list = {}
	local drawn = 0

	if showPins then
		for i, stop in ipairs(stops) do
			if limit > 0 and drawn >= limit then break end
			if stop.map and stop.mx and stop.my then
				local _, verb, mapIcon = ns.Icons.ForStop(stop)
				local tint = stopTint(stop)
				local pin = {
					zr = true,
					map = stop.map,
					x = stop.mx,
					y = stop.my,
					f = stop.f,
					icon = mapIcon or ns.Icons.MapIcon(verb),
					size = PIN_SIZE * scale,
					minimapSize = PIN_MINI * miniScale,
					grow = 1.15 * scale,
					color = tint,
					tooltip = questTooltip(stop, i),
					priority = math.max(0, 200 - i),
					glow = i == 1,
					pulse = i == 1,
					ring = i == 1 and { 0.95, 0.85, 0.35, 0.95 } or nil,
				}
				if showNums then pin.badge = i end
				list[#list + 1] = pin
				drawn = drawn + 1
			end
		end
	end

	if P.SetLayer then
		P.SetLayer(LAYER, list, { world = true, minimap = showMini and true or false })
	end
	if showTrail then
		publishTrail(buildTrail(stops), showMini)
	else
		publishTrail(nil, showMini)
	end
end

local function hookTrailRestore()
	if Map._trailHooked then return end
	local P = pins()
	if not (P and P.SetTrail) then return end
	Map._trailHooked = true
	-- Arrow / Nav Layers overwrite Pins.SetTrail; put the zone route back.
	hooksecurefunc(P, "SetTrail", function()
		if publishingTrail or not active then return end
		if setting("showTrail", true) == false then return end
		ns.After(0, function()
			if not active or publishingTrail then return end
			publishTrail(buildTrail(ns.Route.Stops()), setting("showMinimapMarkers", true) ~= false)
		end)
	end)
	if P.ClearTrail then
		hooksecurefunc(P, "ClearTrail", function()
			if publishingTrail or not active then return end
			if setting("showTrail", true) == false then return end
			ns.After(0, function()
				if not active or publishingTrail then return end
				publishTrail(buildTrail(ns.Route.Stops()), setting("showMinimapMarkers", true) ~= false)
			end)
		end)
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
		pin.hiddenByOffRoad = true
		pin:Hide()
	elseif pin.hiddenByOffRoad then
		pin.hiddenByOffRoad = nil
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
			pin.hiddenByOffRoad = true
			pin:Hide()
		elseif pin.hiddenByOffRoad then
			pin.hiddenByOffRoad = nil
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
	if Map._pinLookHooked then return end
	local P = pins()
	if not (P and P.ApplyLook) then return end
	Map._pinLookHooked = true
	hooksecurefunc(P, "ApplyLook", function(f, p)
		if not (active and p and p.zr and f and f.text and p.text) then return end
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
	hookTrailRestore()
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
