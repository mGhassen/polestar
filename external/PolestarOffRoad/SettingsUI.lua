--[[
	Off Road settings — section cards, two-column compact rows (Polestar
	W.CompactRow), short blurbs + tooltips. Not a single tall stack of
	full-width lines.
]]

local ADDON, ns = ...

ns.SettingsUI = ns.SettingsUI or {}
local SUI = ns.SettingsUI

local PAD = 20
local GAP = 16 -- between the two columns
local SECTION_GAP = 18
local PANEL_PAD = 10

local W = Polestar and Polestar.Widgets

local hub, root, scroll, body
local sections = {} -- { head, blurb, panel, items = { {frame, span, depends, key} } }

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

local function tipOf(desc)
	return function()
		return desc and { desc } or nil
	end
end

local function compact(row, desc)
	if W.CompactRow then
		W.CompactRow(row, { tip = tipOf(desc) })
	end
	return row
end

local LEVEL_ABOVE = {
	{ value = 0, text = "Your level" },
	{ value = 3, text = "+3" },
	{ value = 6, text = "+6" },
	{ value = 9, text = "+9" },
}

local LEVEL_BELOW = {
	{ value = 3, text = "−3" },
	{ value = 6, text = "−6" },
	{ value = 9, text = "−9" },
	{ value = 0, text = "Any" },
}

local function scaleFmt(v)
	return string.format("%d%%", math.floor((tonumber(v) or 1) * 100 + 0.5))
end

local function waypointsFmt(v)
	v = math.floor((tonumber(v) or 0) + 0.5)
	return v == 0 and "All" or tostring(v)
end

local function pxFmt(v)
	return string.format("%d px", math.floor((tonumber(v) or 0) + 0.5))
end

--------------------------------------------------------------------------------
-- Section builders
--------------------------------------------------------------------------------

local cur -- active section being filled

local function beginSection(title, blurb)
	local head = W.SectionHeader(body, { plain = true })
	head.Text:SetText(title)
	head.Count:Hide()

	local blurbFS
	if blurb and W.Text then
		blurbFS = W.Text(body, "caption", "textMuted")
		blurbFS:SetJustifyH("LEFT")
		blurbFS:SetWordWrap(true)
		blurbFS:SetText(blurb)
	end

	local panel = W.RowPanel and W.RowPanel(body) or CreateFrame("Frame", nil, body)
	cur = { head = head, blurb = blurbFS, panel = panel, items = {} }
	sections[#sections + 1] = cur
	return cur
end

-- span: "half" (default, packs two per row) | "full"
local function addItem(frame, opts)
	opts = opts or {}
	cur.items[#cur.items + 1] = {
		frame = frame,
		span = opts.span or "half",
		depends = opts.depends,
		key = opts.key,
		disableWhen = opts.disableWhen,
	}
	frame:SetParent(cur.panel)
end

local function toggle(key, label, desc, opts)
	opts = opts or {}
	local row = W.Toggle(cur.panel, label, nil, desc, nil, { get = getBool(key), set = setBool(key) })
	compact(row, desc)
	addItem(row, { key = key, depends = opts.depends, span = opts.span, disableWhen = opts.disableWhen })
	return row
end

local function slider(key, label, lo, hi, step, fmt, desc, opts)
	opts = opts or {}
	if not W.Slider then return end
	local row = W.Slider(cur.panel, label, nil, lo, hi, step, fmt, desc, nil, {
		get = getNum(key, opts.fallback or lo),
		set = setNum(key),
	})
	compact(row, desc)
	addItem(row, { key = key, depends = opts.depends, span = opts.span or "half", disableWhen = opts.disableWhen })
	return row
end

local function dropdown(key, label, choices, desc, opts)
	opts = opts or {}
	if not W.Dropdown then return end
	local row = W.Dropdown(cur.panel, label, nil, choices, desc, nil, {
		get = function() return ns.Settings.Get(key) end,
		set = function(v)
			if v == nil then ns.Settings.Set(key, nil) else ns.Settings.Set(key, v) end
		end,
		reset = true,
	})
	compact(row, desc)
	addItem(row, { key = key, span = opts.span or "half", disableWhen = opts.disableWhen })
	return row
end

local function action(label, desc, btnText, onClick, opts)
	opts = opts or {}
	local row = CreateFrame("Button", nil, cur.panel)
	row:SetHeight(W.COMPACT_H or 36)
	row.Label = W.Text(row, "body", "rowLabel")
	row.Label:SetWordWrap(false)
	row.Label:SetText(label)
	row.Label:SetPoint("LEFT", row, "LEFT", 16, 0)
	row.psLabel, row.psDesc = label, desc
	row.Button = W.Button(row, btnText, onClick, { ghost = true })
	row.Button:SetPoint("RIGHT", row, "RIGHT", -16, 0)
	row.Label:SetPoint("RIGHT", row.Button, "LEFT", -10, 0)
	row.psSpan = function()
		return 16 + (row.Button:GetWidth() or 72) + 10
	end
	row:SetScript("OnClick", onClick)
	if W.RowEnter and W.HideTip then
		row.psTipFn = tipOf(desc)
		row.psTipAnchor = "ANCHOR_TOPLEFT"
		row:SetScript("OnEnter", W.RowEnter)
		row:SetScript("OnLeave", W.HideTip)
	end
	compact(row, desc)
	addItem(row, { span = opts.span or "half", disableWhen = opts.disableWhen })
	return row
end

local function polestarToggle(path, label, desc, opts)
	opts = opts or {}
	local row = W.Toggle(cur.panel, label, path, desc)
	compact(row, desc)
	local prev = row:GetScript("OnClick")
	row:SetScript("OnClick", function(self, button)
		if prev then prev(self, button) end
		ns.After(0, function()
			local OT = Polestar and Polestar.UI and Polestar.UI.OtherTabCard
			if OT and OT.Check then pcall(OT.Check) end
			local G = Polestar and Polestar.UI and Polestar.UI.GuideFrame
			if G and G.Layout then pcall(G.Layout) end
		end)
	end)
	addItem(row, { span = opts.span or "half" })
	return row
end

--------------------------------------------------------------------------------
-- Build
--------------------------------------------------------------------------------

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
	wipe(sections)

	------------------------------------------------------------------------
	beginSection("On your leveling guide",
		"Cards on the leveling tab or their own window. Quests already on the live step are skipped inside the card — While you're here is untouched.")

	toggle("integrateSideQuests", "Zone side quests",
		"Blue Off Road · Zone card: side quests and ready turn-ins in this region. Zone-wide, not While-you're-here range.")
	toggle("dungeonPrep", "Dungeon prep",
		"Violet card: dungeon accepts, hand-ins, and series starts in this zone at your level (needs Polestar Dungeons + Codex).")
	polestarToggle("guideWindow.otherTabNear", "Other-tab tip",
		"Polestar's blue tip when another open guide tab (including Off Road) has a nearby step. Off hides it.",
		{ span = "full" })

	------------------------------------------------------------------------
	beginSection("Card placement",
		"Under the guide step, or a movable window like the party panel. Stick the window with Polestar’s Lock HUD (Shift-drag still moves it).")

	dropdown("cardPlacement", "Where cards show", {
		{ value = "guide", text = "In the guide" },
		{ value = "window", text = "Own window" },
	}, "In the guide hangs under the step. Own window is draggable; position is remembered.")
	dropdown("cardWindows", "Window layout", {
		{ value = "one", text = "One window (stacked)" },
		{ value = "two", text = "Two windows (Zone + Dungeon)" },
	}, "One stacks Zone and Dungeon prep. Two lets you place each separately.", {
		disableWhen = function() return ns.Settings.Get("cardPlacement") ~= "window" end,
	})
	toggle("cardWindowOpen", "Show window",
		"Closed with the window’s ×. Turn on again here.", {
			disableWhen = function()
				return ns.Settings.Get("cardPlacement") ~= "window"
					or ns.Settings.Get("cardWindows") == "two"
			end,
		})
	toggle("cardWindowOpenSide", "Show Zone window",
		"Closed with that window’s ×.", {
			disableWhen = function()
				return ns.Settings.Get("cardPlacement") ~= "window"
					or ns.Settings.Get("cardWindows") ~= "two"
			end,
		})
	toggle("cardWindowOpenDungeon", "Show Dungeon window",
		"Closed with that window’s ×.", {
			disableWhen = function()
				return ns.Settings.Get("cardPlacement") ~= "window"
					or ns.Settings.Get("cardWindows") ~= "two"
			end,
		})
	action("Reopen window(s)", "Show again after closing with ×.", "Show", function()
		if ns.CardWindow and ns.CardWindow.Reopen then ns.CardWindow.Reopen() end
	end, {
		span = "full",
		disableWhen = function() return ns.Settings.Get("cardPlacement") ~= "window" end,
	})

	------------------------------------------------------------------------
	beginSection("Card look",
		"Height and fold work in the guide and in the window. Window scale, width and style apply only to Own window.")

	slider("cardHeight", "Card height", 120, 480, 10, pxFmt,
		"Tallest each card grows. Extra tasks scroll inside. A shorter list stays short.",
		{ fallback = 220 })
	dropdown("windowStyle", "Window style", {
		{ value = "theme", text = "Theme" },
		{ value = "transparent", text = "Transparent" },
		{ value = "solid", text = "Solid" },
	}, "Theme follows Polestar. Transparent is bare text. Solid is full ground + border.", {
		disableWhen = function() return ns.Settings.Get("cardPlacement") ~= "window" end,
	})
	slider("windowScale", "Window scale", 0.5, 2, 0.05, scaleFmt,
		"Size of the floating window.", {
			fallback = 1,
			disableWhen = function() return ns.Settings.Get("cardPlacement") ~= "window" end,
		})
	slider("windowWidth", "Window width", 180, 480, 10, pxFmt,
		"Width of the floating window.", {
			fallback = 280,
			disableWhen = function() return ns.Settings.Get("cardPlacement") ~= "window" end,
		})
	slider("windowAlpha", "Window opacity", 0.15, 1, 0.05, scaleFmt,
		"Overall opacity.", {
			fallback = 1,
			disableWhen = function() return ns.Settings.Get("cardPlacement") ~= "window" end,
		})
	slider("windowBgAlpha", "Background", 0, 1, 0.05, scaleFmt,
		"Ground wash strength (Theme / Solid).", {
			fallback = 1,
			disableWhen = function() return ns.Settings.Get("cardPlacement") ~= "window" end,
		})
	slider("windowTitleSize", "Title size", 0.6, 2, 0.05, scaleFmt,
		"Header text scale inside the window.", {
			fallback = 1,
			disableWhen = function() return ns.Settings.Get("cardPlacement") ~= "window" end,
		})
	slider("windowBodySize", "Body size", 0.6, 2, 0.05, scaleFmt,
		"Row text scale inside the window.", {
			fallback = 1,
			disableWhen = function() return ns.Settings.Get("cardPlacement") ~= "window" end,
		})
	toggle("windowOutline", "Outline text",
		"Stroke on window text (on automatically for Transparent).", {
			disableWhen = function() return ns.Settings.Get("cardPlacement") ~= "window" end,
		})

	------------------------------------------------------------------------
	beginSection("Card window behaviour",
		"When the floating window shows. Stick it with Polestar → Lock HUD.")

	toggle("windowWithGuide", "Only with the guide",
		"Hide the card window while the guide window is hidden.", {
			disableWhen = function() return ns.Settings.Get("cardPlacement") ~= "window" end,
		})
	dropdown("windowCombat", "In combat", {
		{ value = "guide", text = "As the guide window" },
		{ value = "show", text = "Keep visible" },
		{ value = "fade", text = "Fade out" },
		{ value = "hide", text = "Hide" },
	}, "What the floating window does in a fight.", {
		disableWhen = function() return ns.Settings.Get("cardPlacement") ~= "window" end,
	})
	dropdown("windowInstance", "In instances", {
		{ value = "show", text = "Show" },
		{ value = "hide", text = "Hide" },
	}, "Inside dungeons, raids and battlegrounds.", {
		disableWhen = function() return ns.Settings.Get("cardPlacement") ~= "window" end,
	})

	------------------------------------------------------------------------
	beginSection("What to put on the route",
		"Which log quests and pick-ups Off Road plans — for the guide tab and the zone card.")

	dropdown("planAhead", "Pick up along route", {
		{ value = "off", text = "Log only" },
		{ value = "nearby", text = "Nearby givers" },
		{ value = "zone", text = "Whole zone" },
	}, "Accept quests you'll farm and turn in on this route. Needs Polestar QuestDB.")
	slider("localQuestRange", "Nearby range", 100, 800, 25, "%d yd",
		"How far a giver can be when Pick up is set to Nearby.", {
			fallback = 400,
			disableWhen = function() return ns.Settings.Get("planAhead") ~= "nearby" end,
		})

	dropdown("highestQuestLevel", "Max level", LEVEL_ABOVE,
		"Skip quests more than this many levels above you.")
	dropdown("lowestQuestLevel", "Min level", LEVEL_BELOW,
		"Skip quests more than this many levels below you. Ready turn-ins ignore this.")

	toggle("includeElite", "Elite / group", "Include elite or group-tagged quests.")
	toggle("includeDungeon", "Dungeon", "Include dungeon-tagged quests.")
	toggle("includePvP", "PvP", "Include PvP-tagged quests.", { span = "full" })

	------------------------------------------------------------------------
	beginSection("Route behaviour",
		"How the planner orders stops, and when map pins pause.")

	toggle("bringTurnInsForward", "Pull turn-ins forward",
		"When you pass near a ready hand-in NPC, weave that turn-in into the route early.")
	slider("turnInReach", "Turn-in reach", 100, 600, 25, "%d yd",
		"How close you must pass for Pull turn-ins forward.", {
			fallback = 300,
			depends = "bringTurnInsForward",
		})

	toggle("hideInInstances", "Hide in instances", "Pause Off Road map pins in dungeons and battlegrounds.")
	toggle("hideInRaids", "Hide in raids", "Pause Off Road map pins inside raids.")

	------------------------------------------------------------------------
	beginSection("Map & minimap",
		"Pins and trail for the Off Road guide tab. Scales and counts stay out of the way until pins are on.")

	toggle("showMapPins", "World map pins", "Draw route stops on the world map.")
	toggle("showMinimapMarkers", "Minimap pins", "Same stops on the minimap.", { depends = "showMapPins" })
	toggle("showStepNumbers", "Step numbers", "Number pins in route order.", { depends = "showMapPins" })
	toggle("showTrail", "Trail", "Marching dots between stops.", { depends = "showMapPins" })

	slider("markerScale", "Map pin size", 0.6, 1.6, 0.05, scaleFmt,
		"World-map pin scale.", { fallback = 1, depends = "showMapPins" })
	slider("minimapMarkerScale", "Minimap size", 0.6, 1.6, 0.05, scaleFmt,
		"Minimap pin scale.", { fallback = 1, depends = "showMinimapMarkers" })

	slider("waypointsShown", "Pins ahead", 0, 40, 1, waypointsFmt,
		"How many stops to draw ahead. All = whole route.", { fallback = 0, depends = "showMapPins", span = "half" })
	toggle("hideQuestPins", "Hide other quest pins",
		"Hide Questie / Blizzard / Polestar quest pins for quests already on this route.")

	------------------------------------------------------------------------
	beginSection("Chat & updates",
		"Quiet by default. Reopen What's new any time — it also appears once after each Off Road update.")

	toggle("writeToChat", "Write to chat",
		"Echo status, slash replies, and load lines into the chat frame.")
	action("What's new", "Reopen the update popup (also shows once after each Off Road update).", "Show", function()
		if ns.WhatsNew and ns.WhatsNew.Show then ns.WhatsNew.Show() end
	end)

	------------------------------------------------------------------------
	if W.SetDisabledWhen then
		for _, sec in ipairs(sections) do
			for _, item in ipairs(sec.items) do
				local dep, when = item.depends, item.disableWhen
				if dep or when then
					W.SetDisabledWhen(item.frame, function()
						if when and when() then return true end
						if dep and ns.Settings.Get(dep) == false then return true end
						return false
					end)
				end
			end
		end
	end

	return root
end

--------------------------------------------------------------------------------
-- Layout
--------------------------------------------------------------------------------

local function layoutHalf(frame, panel, x, y, halfW)
	frame:ClearAllPoints()
	frame:SetPoint("TOPLEFT", panel, "TOPLEFT", x, -y)
	if frame.Button and W.SetButtonText then
		W.SetButtonText(frame.Button, frame.Button.Label and frame.Button.Label:GetText() or "Show")
	end
	local h = W.LayoutRow and W.LayoutRow(frame, halfW) or (frame:GetHeight() or W.COMPACT_H or 36)
	if frame.Refresh then frame:Refresh() end
	frame:Show()
	return h
end

function SUI.Show()
	if root then root:Show() end
end

function SUI.Hide()
	if root then root:Hide() end
end

-- Full main column (details pane is hidden on custom sections). hub.BodyWidth
-- stays at the Guides mid-pane width — using it left a dead half-page.
local function mainWidth()
	local w = hub and (hub:GetWidth() - (hub.psRail or 0) - (hub.psSidebar or 240) - 2) or 0
	if w <= 0 and root then w = root:GetWidth() or 0 end
	if w <= 0 then w = 878 end
	return w
end

function SUI.Render()
	if not root or not W then return end
	W.ShellTitle(hub, "Off Road", string.format(
		"Side quests, dungeon prep, and a zone route for your leveling guide.\nv%s · by Schmenka",
		ns.VERSION or "?"
	))
	local MW = mainWidth()
	body:SetWidth(MW)
	local contentW = MW - PAD * 2
	local halfW = math.max(160, (contentW - 2 * PANEL_PAD - GAP) / 2)
	local y = 12

	for _, sec in ipairs(sections) do
		local head = sec.head
		head:ClearAllPoints()
		head:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
		head:SetWidth(contentW)
		head:Show()
		y = y + (head:GetHeight() or 28)

		if sec.blurb then
			sec.blurb:ClearAllPoints()
			sec.blurb:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
			sec.blurb:SetWidth(contentW)
			sec.blurb:Show()
			y = y + (sec.blurb:GetStringHeight() or 12) + 6
		end

		local panel = sec.panel
		panel:ClearAllPoints()
		panel:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
		panel:SetWidth(contentW)

		local py = PANEL_PAD
		local i = 1
		local items = sec.items
		while i <= #items do
			local a = items[i]
			local b = items[i + 1]
			if a.span == "full" or not b or b.span == "full" then
				local h = layoutHalf(a.frame, panel, PANEL_PAD, py, contentW - 2 * PANEL_PAD)
				py = py + h
				i = i + 1
			else
				local h1 = layoutHalf(a.frame, panel, PANEL_PAD, py, halfW)
				local h2 = layoutHalf(b.frame, panel, PANEL_PAD + halfW + GAP, py, halfW)
				py = py + math.max(h1, h2)
				i = i + 2
			end
		end
		panel:SetHeight(math.max(PANEL_PAD * 2, py + PANEL_PAD))
		panel:Show()
		y = y + panel:GetHeight() + SECTION_GAP
	end

	W.SetScrollContent(scroll, y + 16)
end

function SUI.Refresh()
	for _, sec in ipairs(sections) do
		for _, item in ipairs(sec.items) do
			if item.frame and item.frame.Refresh then item.frame:Refresh() end
		end
	end
end
