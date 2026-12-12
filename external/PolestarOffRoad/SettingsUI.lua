--[[
	Settings sub-page under the Route hub section.
]]

local ADDON, ns = ...

ns.SettingsUI = ns.SettingsUI or {}
local SUI = ns.SettingsUI

local PAD = 24

local W = Polestar and Polestar.Widgets

local hub, root, scroll, body
local rows = {}

local function getBool(key)
	return function() return ns.Settings.Get(key) and true or false end
end

local function setBool(key)
	return function(v)
		ns.Settings.Set(key, v == nil and nil or (v and true or false))
	end
end

local function getNum(key, fallback)
	return function() return tonumber(ns.Settings.Get(key)) or fallback end
end

local function setNum(key)
	return function(v)
		if v == nil then ns.Settings.Set(key, nil)
		else ns.Settings.Set(key, v) end
	end
end

local function head(text)
	local h = W.SectionHeader(body, { plain = true })
	h.Text:SetText(text)
	h.Count:Hide()
	rows[#rows + 1] = { kind = "head", frame = h }
end

local function toggle(key, label, desc, depends)
	local row = W.Toggle(body, label, nil, desc, nil, { get = getBool(key), set = setBool(key) })
	rows[#rows + 1] = { kind = "toggle", key = key, frame = row, depends = depends }
end

local function slider(key, label, lo, hi, step, fmt, desc, depends, fallback)
	if not W.Slider then return end
	local row = W.Slider(body, label, nil, lo, hi, step, fmt, desc, nil, {
		get = getNum(key, fallback or lo),
		set = setNum(key),
	})
	rows[#rows + 1] = { kind = "slider", key = key, frame = row, depends = depends }
end

local function dropdown(key, label, choices, desc)
	if not W.Dropdown then return end
	local row = W.Dropdown(body, label, nil, choices, desc, nil, {
		get = function() return ns.Settings.Get(key) end,
		set = function(v)
			if v == nil then ns.Settings.Set(key, nil) else ns.Settings.Set(key, v) end
		end,
		reset = true,
	})
	rows[#rows + 1] = { kind = "drop", key = key, frame = row }
end

-- Setting-style row with a ghost action button (matches Toggle/Slider chrome).
local function action(label, desc, btnText, onClick)
	local row = CreateFrame("Button", nil, body)
	row:SetHeight(W.RowH and W.RowH() or W.ROW_H or 40)
	row.Rule = W.Divider(row, false, 0.6)
	row.Rule:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
	row.Rule:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
	row.Label = W.Text(row, "body", "rowLabel")
	row.Label:SetWordWrap(true)
	row.Label:SetText(label)
	row.Label:SetPoint("LEFT", row, "LEFT", 12, 0)
	row.psLabel, row.psDesc, row.psTip = label, desc, label
	row.psTipLines = desc and { desc } or nil
	row.psTipAnchor = "ANCHOR_TOPLEFT"
	row.Btn = W.Button(row, btnText, onClick, { ghost = true })
	row.Btn:SetPoint("RIGHT", row, "RIGHT", -12, 0)
	row.Label:SetPoint("RIGHT", row.Btn, "LEFT", -10, 0)
	row.psSpan = function()
		return 12 + (row.Btn:GetWidth() or 72) + 10
	end
	row:SetScript("OnClick", onClick)
	if W.RowEnter and W.HideTip then
		row:SetScript("OnEnter", W.RowEnter)
		row:SetScript("OnLeave", W.HideTip)
	end
	rows[#rows + 1] = { kind = "action", frame = row }
end

local LEVEL_ABOVE = {
	{ value = 0, text = "Your level only" },
	{ value = 3, text = "+3 levels" },
	{ value = 6, text = "+6 levels" },
	{ value = 9, text = "+9 levels" },
}

local LEVEL_BELOW = {
	{ value = 3, text = "3 levels below" },
	{ value = 6, text = "6 levels below" },
	{ value = 9, text = "9 levels below" },
	{ value = 0, text = "No lower limit" },
}

local function scaleFmt(v)
	return string.format("%d%%", math.floor((tonumber(v) or 1) * 100 + 0.5))
end

local function waypointsFmt(v)
	v = math.floor((tonumber(v) or 0) + 0.5)
	return v == 0 and "All" or tostring(v)
end

function SUI.Build(parent, shell)
	if root then return root end
	if not W then return parent end
	hub = shell
	root = CreateFrame("Frame", nil, parent)
	root:SetAllPoints(parent)
	root:Hide()

	scroll = W.Scroll(root)
	scroll:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
	scroll:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -4, 4)
	body = scroll.Child

	head("General")
	toggle("writeToChat", "Write to chat", "Echo status, slash replies, and load messages in the chat frame.")
	action("What's new", "Show the update popup again. It also appears once after each Off Road update.", "Show", function()
		if ns.WhatsNew and ns.WhatsNew.Show then ns.WhatsNew.Show() end
	end)

	head("Map markers")
	toggle("showMapPins", "Map pins", "Route stops on the world map.")
	toggle("showStepNumbers", "Step numbers", "Number each pin in route order.", "showMapPins")
	toggle("showTrail", "Trail", "Marching dots between stops.")
	toggle("showMinimapMarkers", "Minimap markers", "Show route pins on the minimap.", "showMapPins")
	slider("markerScale", "Pin size", 0.6, 1.6, 0.05, scaleFmt, "World-map pin scale.", "showMapPins", 1)
	slider("minimapMarkerScale", "Minimap pin size", 0.6, 1.6, 0.05, scaleFmt, "Minimap pin scale.", "showMinimapMarkers", 1)
	slider("waypointsShown", "Waypoints shown", 0, 40, 1, waypointsFmt, "How many stops to draw ahead (0 = whole route).", "showMapPins", 0)
	toggle("hideQuestPins", "Hide quest pins", "Hide Questie / Blizzard / Polestar quest pins for quests on the route.")

	head("Route")
	toggle("bringTurnInsForward", "Bring turn-ins forward", "Hand in ready quests when you pass near the NPC.")
	slider("turnInReach", "Turn-in reach", 100, 600, 25, "%d yd", "How close a ready hand-in can be to pull it forward.", "bringTurnInsForward", 300)
	toggle("hideInInstances", "Hide in instances", "Pause Off Road map pins inside dungeons and battlegrounds.")
	toggle("hideInRaids", "Hide in raids", "Pause Off Road map pins inside raids.")

	head("Active guide")
	toggle("integrateSideQuests", "Integrate side quests",
		"On your leveling guide tab: a blue Off Road card for side quests in this zone (whole region plan, not While-you're-here range). Never a second Integrated tab. Skips anything already on the live step or in While you're here.")
	toggle("dungeonPrep", "Dungeon prep",
		"Violet Off Road · Dungeon prep card: dungeon quests to accept, hand in, or start a series in this zone once you’re the right level. Uses Polestar’s dungeon pickup/hand-in data.")
	-- Polestar’s own Other-tab tip (guideWindow.otherTabNear) — exposed here so
	-- you can kill “Other tab · N yd / Off Road: step …” without digging Polestar settings.
	do
		local row = W.Toggle(body, "Other tab tip", nil,
			"When another guide tab’s step is nearby (including Off Road), show the blue tip above the step. Off = hide that card.",
			nil, {
				get = function()
					local P = Polestar
					if P and P.Get then return P.Get("guideWindow.otherTabNear") ~= false end
					return true
				end,
				set = function(v)
					local P = Polestar
					if P and P.Set then P.Set("guideWindow.otherTabNear", v and true or false) end
				end,
			})
		rows[#rows + 1] = { kind = "toggle", key = "otherTabNear", frame = row }
	end

	head("What to route")
	dropdown("planAhead", "Pick up along route", {
		{ value = "off", text = "Off — log only" },
		{ value = "nearby", text = "Nearby givers" },
		{ value = "zone", text = "Whole zone" },
	}, "Accept quests you’ll farm and turn in on this route (needs Polestar QuestDB).")
	slider("localQuestRange", "Search range", 100, 800, 25, "%d yd",
		"How far a giver can be for Nearby pick-ups.", nil, 400)
	dropdown("highestQuestLevel", "Highest quest level", LEVEL_ABOVE,
		"Skip quests more than this many levels above you.")
	dropdown("lowestQuestLevel", "Lowest quest level", LEVEL_BELOW,
		"Skip quests more than this many levels below you.")
	toggle("includeElite", "Elite / group quests", "Include elite or group-tagged quests.")
	toggle("includeDungeon", "Dungeon quests", "Include dungeon-tagged quests.")
	toggle("includePvP", "PvP quests", "Include PvP-tagged quests.")

	if W.SetDisabledWhen then
		for _, entry in ipairs(rows) do
			if entry.depends then
				local dep = entry.depends
				W.SetDisabledWhen(entry.frame, function()
					return ns.Settings.Get(dep) == false
				end)
			elseif entry.key == "localQuestRange" then
				W.SetDisabledWhen(entry.frame, function()
					return ns.Settings.Get("planAhead") ~= "nearby"
				end)
			end
		end
	end

	return root
end

function SUI.Show()
	if root then root:Show() end
end

function SUI.Hide()
	if root then root:Hide() end
end

function SUI.Render()
	if not root or not W then return end
	W.ShellTitle(hub, "Off Road", "Settings")
	local MW = (hub and hub.BodyWidth) or 640
	body:SetWidth(MW)
	local contentW = MW - PAD * 2
	local y = 16
	for _, entry in ipairs(rows) do
		local f = entry.frame
		f:ClearAllPoints()
		f:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
		local h
		if entry.kind == "head" then
			f:SetWidth(contentW)
			h = f:GetHeight() or 28
		elseif entry.kind == "action" then
			if f.Btn and W.SetButtonText then
				W.SetButtonText(f.Btn, f.Btn.Label and f.Btn.Label:GetText() or "Show")
			end
			h = W.LayoutRow and W.LayoutRow(f, contentW) or (f:GetHeight() or W.ROW_H or 40)
		else
			h = W.LayoutRow and W.LayoutRow(f, contentW) or (f:GetHeight() or W.ROW_H or 36)
			if f.Refresh then f:Refresh() end
		end
		f:Show()
		y = y + h + (entry.kind == "head" and 4 or 0)
	end
	W.SetScrollContent(scroll, y + 24)
end

function SUI.Refresh()
	for _, entry in ipairs(rows) do
		if entry.frame and entry.frame.Refresh then entry.frame:Refresh() end
	end
end
