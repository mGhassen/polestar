--[[
	Per-character settings (PolestarOffRoadCharDB.settings).
	Names lean on PWQL Routes where the behaviour maps; unused PWQL-only
	features (party share, arrow chrome) stay out until wired.
]]

local ADDON, ns = ...

ns.Settings = ns.Settings or {}
local Settings = ns.Settings

local DEFAULTS = {
	-- Chat: off by default (status / slash / load lines stay out of chat).
	writeToChat = false,

	-- Zone: 0 = follow where you stand; else uiMapID.
	zoneMap = 0,

	-- Map markers (PWQL: showMap / showLine / hideQuestieIcons / scales)
	showMapPins = true,
	showStepNumbers = true,
	showTrail = true,
	showMinimapMarkers = true,
	markerScale = 1,
	minimapMarkerScale = 1,
	waypointsShown = 0, -- 0 = whole route; else first N stops
	hideQuestPins = true,

	-- Route behaviour (PWQL: BringTurnInsForward + hide in instances)
	bringTurnInsForward = true,
	turnInReach = 300,
	hideInInstances = true,
	hideInRaids = true,

	-- What to route from the log (PWQL level band + type filters)
	highestQuestLevel = 3, -- levels above you still included (0 / 3 / 6 / 9)
	lowestQuestLevel = 6, -- levels below you; 0 = no lower limit
	includeElite = true,
	includeDungeon = false,
	includePvP = false,

	-- Weave log quests that aren't in the active (non–Off Road) guide.
	integrateSideQuests = false,

	-- Dungeon prep card: pickups / hand-ins / series for dungeons at your level in this zone.
	dungeonPrep = false,

	-- Leveling-tab cards (Off Road + Dungeon prep).
	cardHeight = 220, -- max px; shorter lists stay short
	cardFoldedSide = false,
	cardFoldedDungeon = false,

	-- Pick up quests along the route: "off" | "nearby" | "zone"
	planAhead = "nearby",
	localQuestRange = 400, -- yards for "nearby"
}

local REPLAN_KEYS = {
	zoneMap = true,
	bringTurnInsForward = true,
	turnInReach = true,
	highestQuestLevel = true,
	lowestQuestLevel = true,
	includeElite = true,
	includeDungeon = true,
	includePvP = true,
	integrateSideQuests = true,
	dungeonPrep = true,
	planAhead = true,
	localQuestRange = true,
}

local MAP_KEYS = {
	showMapPins = true,
	showStepNumbers = true,
	showTrail = true,
	showMinimapMarkers = true,
	markerScale = true,
	minimapMarkerScale = true,
	waypointsShown = true,
	hideQuestPins = true,
}

local listeners = {}
local db

function Settings.Defaults()
	return DEFAULTS
end

function Settings.Replans(key)
	return REPLAN_KEYS[key] and true or false
end

function Settings.AffectsMap(key)
	return MAP_KEYS[key] and true or false
end

function Settings.Init()
	-- Migrate from Polestar Zone Route SV name if present.
	if type(_G.PolestarOffRoadCharDB) ~= "table" and type(_G.PolestarZoneRouteCharDB) == "table" then
		_G.PolestarOffRoadCharDB = _G.PolestarZoneRouteCharDB
	end
	_G.PolestarOffRoadCharDB = _G.PolestarOffRoadCharDB or {}
	_G.PolestarOffRoadDB = _G.PolestarOffRoadDB or {}
	db = _G.PolestarOffRoadCharDB
	if type(db.settings) ~= "table" then db.settings = {} end
	if type(db.ignoredQuests) ~= "table" then db.ignoredQuests = {} end
	-- what's-new seen is account-wide (PolestarOffRoadDB); lift old char flag once.
	if db.whatsNewSeen and not _G.PolestarOffRoadDB.whatsNewSeen then
		_G.PolestarOffRoadDB.whatsNewSeen = db.whatsNewSeen
		db.whatsNewSeen = nil
	end
	for k, v in pairs(DEFAULTS) do
		if db.settings[k] == nil then db.settings[k] = v end
	end
end

-- Quests the player skipped out of the Off Road route (still may be in the log).
function Settings.IsQuestIgnored(q)
	q = tonumber(q)
	if not q then return false end
	if not db then Settings.Init() end
	if db.ignoredQuests[q] then return true end
	local E = Polestar and Polestar.Engine
	if E and E.IsQuestSkipped and E.IsQuestSkipped(q) then return true end
	return false
end

function Settings.IgnoreQuest(q, on)
	q = tonumber(q)
	if not q then return end
	if not db then Settings.Init() end
	if on == false then
		db.ignoredQuests[q] = nil
	else
		db.ignoredQuests[q] = true
	end
end

function Settings.IgnoredSignature()
	if not db then Settings.Init() end
	local parts = {}
	for q in pairs(db.ignoredQuests) do parts[#parts + 1] = tostring(q) end
	table.sort(parts)
	local E = Polestar and Polestar.Engine
	if E and E.IsQuestSkipped then
		-- Engine.SkipQuest set is not iterable publicly; signature still
		-- changes via PLAYER_* events forcing a plan.
	end
	return table.concat(parts, ",")
end

function Settings.ClearIgnoredQuest(q)
	Settings.IgnoreQuest(q, false)
end

function Settings.ClearAllIgnored()
	if not db then Settings.Init() end
	wipe(db.ignoredQuests)
end

function Settings.Get(key)
	if not db then Settings.Init() end
	local v = db.settings[key]
	if v == nil then return DEFAULTS[key] end
	return v
end

function Settings.Set(key, value)
	if not db then Settings.Init() end
	if value == nil then
		db.settings[key] = DEFAULTS[key]
	else
		db.settings[key] = value
	end
	for _, fn in ipairs(listeners) do
		pcall(fn, key, Settings.Get(key))
	end
end

function Settings.OnChange(fn)
	if type(fn) == "function" then listeners[#listeners + 1] = fn end
end

function Settings.All()
	if not db then Settings.Init() end
	local out = {}
	for k, v in pairs(DEFAULTS) do
		local cur = db.settings[k]
		out[k] = cur == nil and v or cur
	end
	return out
end
