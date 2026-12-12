--[[
	Off Road region card on the leveling guide tab — same idea as
	"While you're here": own wash, title "Off Road · Zone", under the step.

	Polestar has no pack card API. We use Skin hooks guidePlace + guideLayout:
	  - claim after/along/upnext/party/xp so we can sit under "here"
	  - anchor our card to here (or the step card), chain claimed parts under us
	  - return height so the window grows

	Must NOT use absolute body-y alone: fitGoals repositions "here" afterward
	and leaves absolute children in a hole / clipped (empty space bug).
]]

local ADDON, ns = ...

ns.GuidePanel = ns.GuidePanel or {}
local GP = ns.GuidePanel

local PAD = 14
local ICON = 16
local TEXT_X = 14 + 16 + 8
local MAX_ROWS = 10
local STACK = { "after", "along", "upnext", "party", "xp" }

local STYLES = {
	side = {
		tint = 0.32,
		edge = { r = 0.45, g = 0.58, b = 1.0 },
		sub = "Side quests in this zone",
	},
	dungeon = {
		tint = 0.34,
		edge = { r = 0.78, g = 0.58, b = 1.0 },
		sub = "Dungeon quests to pick up, hand in, or start",
	},
}

local ORDER = { "side", "dungeon" }
local cards = {} -- id -> card state
local held = {} -- name -> { frame, w, h }
local hooked

local function gf()
	return Polestar and Polestar.UI and Polestar.UI.GuideFrame
end

local function theme()
	return Polestar and Polestar.Theme
end

local function widgets()
	return Polestar and Polestar.Widgets
end

local function visibleStops(id)
	local data = cards[id]
	local stops = data and data.stops or nil
	if not stops or #stops == 0 then return nil end
	-- Only hide stops that are the live step — never strip for While you're here.
	if not ns.StopOnLiveStep then return stops end
	local live = ns.LiveStepQuests and ns.LiveStepQuests() or {}
	local kept = {}
	for _, s in ipairs(stops) do
		if not ns.StopOnLiveStep(s, live) then
			kept[#kept + 1] = s
		end
	end
	return #kept > 0 and kept or nil
end

local function anyVisible()
	for _, id in ipairs(ORDER) do
		if visibleStops(id) then return true end
	end
	return false
end

local function anyStored()
	for _, id in ipairs(ORDER) do
		local c = cards[id]
		if c and c.stops and #c.stops > 0 then return true end
	end
	return false
end

local function fmtDist(yards)
	if type(yards) ~= "number" then return "" end
	if Polestar and Polestar.FormatDistance then return Polestar.FormatDistance(yards) end
	return string.format("%.0f yd", yards)
end

local function playerYardsTo(stop)
	local Compat = Polestar and Polestar.Compat
	if not (Compat and Compat.GetPlayerWorldPosition and stop and stop.x and stop.y) then return nil end
	local c, px, py = Compat.GetPlayerWorldPosition()
	if not (c and px and py) then return nil end
	if stop.c and stop.c ~= c then return nil end
	local dx, dy = stop.x - px, stop.y - py
	return math.sqrt(dx * dx + dy * dy)
end

local function rowText(stop)
	local title = stop.title or "Quest"
	local detail = stop.detail
	if stop.kind == "turnin" then
		return detail and ("Turn in " .. title .. " · " .. detail) or ("Turn in " .. title)
	end
	if stop.kind == "pickup" or stop.kind == "accept" then
		return detail and ("Accept " .. title .. " · " .. detail) or ("Accept " .. title)
	end
	if stop.kind == "series" then
		return detail and ("Start: " .. title .. " · " .. detail) or ("Start: " .. title)
	end
	if detail and detail ~= "" and detail ~= title then
		return title .. " — " .. detail
	end
	return title
end

local function aimStop(stop)
	local Nav = Polestar and Polestar.Nav
	if not (Nav and Nav.SetTarget and stop and stop.map and stop.mx and stop.my) then return end
	local name = stop.title or "Off Road"
	local t = Nav.SetTarget(stop.map, stop.mx, stop.my, name, stop.f)
	if t and Nav.StartTrip then Nav.StartTrip(t, name, "Off Road") end
end

local function questIdOf(stop)
	if not stop then return nil end
	local q = tonumber(stop.quest)
	if q then return q end
	for id in pairs(stop.quests or {}) do
		q = tonumber(id)
		if q then return q end
	end
	return nil
end

-- Open the quest log WITH details on this quest. Polestar.ShowInQuestLog only
-- selects + opens the map (avoids taint); Forever still needs the details pane.
local function openQuestDetails(questID)
	questID = tonumber(questID)
	if not questID then return end
	-- Full opener when the client has it (user click from our button).
	if type(QuestMapFrame_OpenToQuestDetails) == "function" then
		local ok = pcall(QuestMapFrame_OpenToQuestDetails, questID)
		if ok then return end
	end
	local show = Polestar and Polestar.ShowInQuestLog
	if show then show(questID) end
	ns.After(0, function()
		if C_QuestLog and C_QuestLog.SetSelectedQuest then
			pcall(C_QuestLog.SetSelectedQuest, questID)
		end
		if type(QuestMapFrame_ShowQuestDetails) == "function" then
			pcall(QuestMapFrame_ShowQuestDetails, questID)
			return
		end
		-- Classic-style log.
		local idx = GetQuestLogIndexByID and GetQuestLogIndexByID(questID)
		if idx and QuestLog_SetSelection then
			pcall(QuestLog_SetSelection, idx)
			if QuestLog_UpdateQuestDetails then pcall(QuestLog_UpdateQuestDetails) end
			if QuestLogFrame and ShowUIPanel then pcall(ShowUIPanel, QuestLogFrame) end
		end
	end)
end

local function dismissStop(cardId, stop)
	for q in pairs(stop.quests or {}) do
		if ns.Settings then ns.Settings.IgnoreQuest(q, true) end
	end
	if stop.quest and ns.Settings then ns.Settings.IgnoreQuest(stop.quest, true) end
	if cardId == "dungeon" and ns.DungeonPrep and ns.DungeonPrep.Request then
		ns.DungeonPrep.Request(true)
	elseif ns.Integrate and ns.Integrate.Request then
		ns.Integrate.Request(true)
	end
end

local function paintPanel(c)
	local Theme = theme()
	if not (Theme and c.panel) then return end
	local edge = c.style.edge
	-- Own blue/violet wash — not Theme.AccentGround (that matches While you're here).
	c.panel:SetVertexColor(edge.r, edge.g, edge.b, c.style.tint or 0.32)
	if c.edge then
		c.edge:SetVertexColor(edge.r, edge.g, edge.b, 1)
		c.edge:Show()
	end
end

local function ensureCard(id, parent)
	local c = cards[id]
	if c and c.frame and c.frame:GetParent() == parent then return c end
	local Theme, W = theme(), widgets()
	if not (Theme and parent) then return nil end
	local style = STYLES[id] or STYLES.side

	c = c or { id = id, stops = {}, title = "Off Road", rows = {} }
	c.style = style

	if c.frame then c.frame:Hide() end
	c.frame = CreateFrame("Frame", "PolestarOffRoadCard_" .. id, parent)
	c.frame:Hide()

	c.body = CreateFrame("Frame", nil, c.frame)
	c.body:SetPoint("TOPLEFT", c.frame, "TOPLEFT", 0, 0)
	c.body:SetPoint("TOPRIGHT", c.frame, "TOPRIGHT", 0, 0)

	c.panel = c.body:CreateTexture(nil, "BACKGROUND", nil, -6)
	c.panel:SetTexture(Theme.Media("white"))
	c.panel:SetPoint("TOPLEFT", c.body, "TOPLEFT", PAD - 6, -3)
	c.panel:SetPoint("BOTTOMRIGHT", c.body, "BOTTOMRIGHT", -(PAD - 6), 3)

	c.edge = c.body:CreateTexture(nil, "ARTWORK")
	c.edge:SetTexture(Theme.Media("white"))
	c.edge:SetPoint("TOPLEFT", c.panel, "TOPLEFT", 0, 0)
	c.edge:SetPoint("BOTTOMLEFT", c.panel, "BOTTOMLEFT", 0, 0)
	c.edge:SetWidth(2)

	if W and W.Painter then
		W.Painter(c.panel, function() paintPanel(c) end)
	else
		paintPanel(c)
	end

	if W and W.Text then
		c.label = W.Text(c.body, "small", "accent")
		c.sub = W.Text(c.body, "caption", "textMuted")
	else
		c.label = c.body:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		c.sub = c.body:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	end
	c.label:SetJustifyH("LEFT")
	c.sub:SetJustifyH("LEFT")
	local e = style.edge
	c.label:SetTextColor(e.r, e.g, e.b, 1)

	c.rows = {}
	cards[id] = c
	return c
end

local function row(c, i)
	local r = c.rows[i]
	if r then return r end
	local W = widgets()
	local style = c.style or STYLES.side
	r = CreateFrame("Button", nil, c.body)
	r:RegisterForClicks("LeftButtonUp", "RightButtonUp", "MiddleButtonUp")
	if W and W.Hover then W.Hover(r) end

	r.Icon = r:CreateTexture(nil, "ARTWORK")
	r.Icon:SetSize(ICON, ICON)
	if W and W.Color then W.Color(r.Icon, "textDim") end

	if W and W.Text then
		r.Text = W.Text(r, "goal", "text")
		r.Dist = W.Text(r, "small", "textMuted")
	else
		r.Text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		r.Dist = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	end
	r.Text:SetJustifyH("LEFT")
	r.Text:SetJustifyV("TOP")
	r.Text:SetWordWrap(true)
	r.Dist:SetJustifyH("RIGHT")

	if W and W.IconButton then
		r.Close = W.IconButton(r, "close", 18, "Not now", function()
			if r.stop then dismissStop(c.id, r.stop) end
		end)
	else
		r.Close = CreateFrame("Button", nil, r)
		r.Close:SetSize(18, 18)
		r.Close:SetScript("OnClick", function()
			if r.stop then dismissStop(c.id, r.stop) end
		end)
	end

	r:SetScript("OnClick", function(_, button)
		if not r.stop then return end
		if button == "RightButton" then
			dismissStop(c.id, r.stop)
			return
		end
		local q = questIdOf(r.stop)
		-- Shift / middle: open quest log details for this quest.
		local shift = IsShiftKeyDown and IsShiftKeyDown()
		if q and (button == "MiddleButton" or (button == "LeftButton" and shift)) then
			openQuestDetails(q)
			return
		end
		aimStop(r.stop)
	end)
	r:SetScript("OnEnter", function(self)
		local W2 = widgets()
		if not (W2 and W2.Tooltip and self.stop) then return end
		local e = style.edge
		local lines = {
			rowText(self.stop),
			{ "Off Road — side quest in this zone, not on this leveling step.", 0.7, 0.74, 0.92 },
			{ "Click to point the arrow here", e.r, e.g, e.b },
			{ "Shift-click or middle-click: open in quest log", 0.65, 0.70, 0.85 },
			{ "Right-click: hide from Off Road", 0.65, 0.70, 0.85 },
		}
		W2.Tooltip(self, "ANCHOR_RIGHT", c.title or "Off Road", lines)
	end)
	r:SetScript("OnLeave", function(self)
		local W2 = widgets()
		if W2 and W2.HideTooltip then W2.HideTooltip(self) end
	end)

	c.rows[i] = r
	return r
end

-- Fill card contents; height only (points set by chain).
local function measureCard(c, width)
	local style = c.style or STYLES.side
	paintPanel(c)
	c.label:SetText(c.title or "Off Road")
	c.sub:SetText(c.subtitle or style.sub)
	c.label:ClearAllPoints()
	c.label:SetPoint("TOPLEFT", c.body, "TOPLEFT", PAD, -9)
	c.sub:ClearAllPoints()
	c.sub:SetPoint("TOPLEFT", c.label, "BOTTOMLEFT", 0, -2)

	local iy = 9 + (c.label:GetStringHeight() or 12) + 2 + (c.sub:GetStringHeight() or 11) + 6
	local n = 0
	for _, stop in ipairs(c.stops or {}) do
		if n >= MAX_ROWS then break end
		n = n + 1
		local r = row(c, n)
		r.stop = stop
		r:Show()
		local tex = ns.Icons and select(1, ns.Icons.ForStop(stop))
		if tex then r.Icon:SetTexture(tex) end
		r.Text:SetText(rowText(stop))
		r.Dist:SetText(fmtDist(playerYardsTo(stop)))
		r.Icon:ClearAllPoints()
		r.Icon:SetPoint("CENTER", r, "TOPLEFT", PAD + ICON / 2, -16)
		r.Close:ClearAllPoints()
		r.Close:SetPoint("CENTER", r, "TOPRIGHT", -(PAD - 4 + 9), -16)
		r.Dist:ClearAllPoints()
		r.Dist:SetPoint("RIGHT", r.Close, "LEFT", -4, 0)
		r.Text:ClearAllPoints()
		r.Text:SetPoint("TOPLEFT", r, "TOPLEFT", TEXT_X, -8)
		local right = PAD - 4 + 18 + 4 + (r.Dist:GetStringWidth() or 0) + 8
		r.Text:SetWidth(math.max(40, width - TEXT_X - right))
		local th = math.max(16, r.Text:GetStringHeight() or 14)
		local rh = 8 + th + 4
		r:ClearAllPoints()
		r:SetPoint("TOPLEFT", c.body, "TOPLEFT", 0, -iy)
		r:SetSize(width, rh)
		iy = iy + rh
	end
	for i = n + 1, #(c.rows or {}) do
		c.rows[i]:Hide()
		c.rows[i].stop = nil
	end

	local h = math.max(36, iy + 6)
	c.body:SetSize(width, h)
	c.frame:SetHeight(h)
	return h
end

local function hideAllCards()
	for _, id in ipairs(ORDER) do
		if cards[id] and cards[id].frame then cards[id].frame:Hide() end
	end
end

-- Chain: anchor → cards → claimed stack. Anchored to here/card so fitGoals
-- moving "here" keeps us glued. -> height added under the anchor.
local function layoutChain(parts, width)
	hideAllCards()
	if not (parts and parts.body) or not anyVisible() then
		wipe(held)
		return 0
	end

	local body = parts.body
	local here = parts.here
	local card = parts.card
	local anchor = (here and here:IsShown()) and here
		or (card and card:IsShown()) and card
		or body

	local prev = anchor
	local added = 0
	local gap = 4

	for _, id in ipairs(ORDER) do
		local stops = visibleStops(id)
		local data = cards[id]
		if stops and data then
			local c = ensureCard(id, body)
			if c then
				c.title = data.title
				c.subtitle = data.subtitle
				c.stops = stops
				local h = measureCard(c, width)
				c.frame:ClearAllPoints()
				c.frame:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -gap)
				c.frame:SetPoint("TOPRIGHT", prev, "BOTTOMRIGHT", 0, -gap)
				c.frame:Show()
				c.body:Show()
				prev = c.frame
				added = added + gap + h
				gap = 6
			end
		end
	end

	-- Claimed Polestar parts hang under our last card (or under here if no card).
	for _, name in ipairs(STACK) do
		local it = held[name]
		local f = it and it.frame
		if f and f:IsShown() then
			local h = it.h or f:GetHeight() or 0
			f:ClearAllPoints()
			f:SetParent(body)
			f:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", f.psInset or 0, -gap)
			f:SetPoint("TOPRIGHT", prev, "BOTTOMRIGHT", 0, -gap)
			prev = f
			added = added + gap + h
			gap = 0
		end
	end
	wipe(held)
	return added
end

local function installHook()
	local Theme = theme()
	if hooked or not Theme then return end
	if type(Theme.SkinHookValue) ~= "function" then return end
	hooked = true

	-- Hook Theme so every layout/skin path hits us (GF.HookValue delegates here).
	local origSV = Theme.SkinHookValue
	local origSVFor = Theme.SkinHookValueFor

	local function wrapGuidePlace(orig, surface, ...)
		if surface ~= "guidePlace" then return orig(surface, ...) end
		local name, frame, width, height = ...
		local ran, v = orig(surface, ...)
		if ran and v == true then return true, true end
		if anyStored() and (name == "after" or name == "along" or name == "upnext"
			or name == "party" or name == "xp") then
			held[name] = { frame = frame, w = width, h = height }
			return true, true
		end
		return ran, v
	end

	local function wrapGuideLayout(orig, surface, ...)
		if surface ~= "guideLayout" then return wrapGuidePlace(orig, surface, ...) end
		local parts, width, y = ...
		local ran, v = orig(surface, ...)
		local base = (ran and type(v) == "number" and v) or 0
		local ours = layoutChain(parts, width)
		if ours > 0 or base > 0 then
			return true, base + ours
		end
		return ran, v
	end

	function Theme.SkinHookValue(surface, ...)
		return wrapGuideLayout(origSV, surface, ...)
	end

	if type(origSVFor) == "function" then
		function Theme.SkinHookValueFor(choice, surface, ...)
			return wrapGuideLayout(function(s, ...)
				return origSVFor(choice, s, ...)
			end, surface, ...)
		end
	end
	-- Do not also wrap GF.HookValue — it already calls Theme.SkinHookValue*.
end

local function requestLayout()
	installHook()
	local G = gf()
	if G and G.Layout then
		ns.After(0, function()
			if G.Layout then G.Layout() end
		end)
	end
end

function GP.SetCard(id, opts)
	opts = opts or {}
	local c = cards[id] or { id = id, rows = {} }
	c.title = opts.title or "Off Road"
	c.subtitle = opts.subtitle
	c.stops = opts.stops or {}
	cards[id] = c
	requestLayout()
end

function GP.ClearCard(id)
	if cards[id] then
		cards[id].stops = {}
		if cards[id].frame then cards[id].frame:Hide() end
	end
	requestLayout()
end

function GP.SetStops(list, zoneName)
	GP.SetCard("side", {
		title = zoneName and ("Off Road · " .. zoneName) or "Off Road",
		subtitle = STYLES.side.sub,
		stops = list or {},
	})
end

function GP.Clear()
	GP.ClearCard("side")
end

function GP.AllStops()
	local out = {}
	for _, id in ipairs(ORDER) do
		local c = cards[id]
		for _, s in ipairs(c and c.stops or {}) do
			out[#out + 1] = s
		end
	end
	return out
end

function GP.Refresh()
	requestLayout()
end

local ticker = CreateFrame("Frame")
ticker.elapsed = 0
ticker:SetScript("OnUpdate", function(self, dt)
	self.elapsed = self.elapsed + dt
	if self.elapsed < 1 then return end
	self.elapsed = 0
	for _, id in ipairs(ORDER) do
		local c = cards[id]
		if c and c.frame and c.frame:IsShown() then
			for _, r in ipairs(c.rows or {}) do
				if r:IsShown() and r.stop then
					r.Dist:SetText(fmtDist(playerYardsTo(r.stop)))
				end
			end
		end
	end
end)

ns.After(0, installHook)
ns.After(0.5, installHook)
ns.After(2, installHook)
if Polestar and Polestar.On then
	Polestar.On("GUIDE_CHANGED", function()
		ns.After(0, function()
			installHook()
			if anyStored() then requestLayout() end
		end)
	end)
end
