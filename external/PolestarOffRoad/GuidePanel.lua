--[[
	Off Road region card on the leveling guide tab — same idea as
	"While you're here": own wash, title "Off Road · Zone", under the step.

	Polestar has no pack card API. We use Skin hooks guidePlace + guideLayout:
	  - claim after/along/upnext/party/xp so we can sit under "here"
	  - anchor our card to here, else Journey (non-compact), else the step
	    card; chain claimed parts under us
	  - return height so the window grows

	Must NOT use absolute body-y alone: fitGoals repositions "here" afterward
	and leaves absolute children in a hole / clipped (empty space bug).
	Must NOT prefer the step card over Journey: non-compact puts Journey
	under the step, and anchoring to the card stacks us on top of it.
]]

local ADDON, ns = ...

ns.GuidePanel = ns.GuidePanel or {}
local GP = ns.GuidePanel

local PAD = 14
local ICON = 16
local TEXT_X = 14 + 16 + 8
local STACK = { "after", "along", "upnext", "party", "xp" }
local FOLD_KEY = { side = "cardFoldedSide", dungeon = "cardFoldedDungeon" }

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
	-- Hide stops already on the live step (don't repeat that step's text).
	local block = ns.WindowShownQuests and ns.WindowShownQuests()
		or (ns.LiveStepQuests and ns.LiveStepQuests()) or {}
	if not ns.StopOnLiveStep then return stops end
	local kept = {}
	for _, s in ipairs(stops) do
		if not ns.StopOnLiveStep(s, block) then
			kept[#kept + 1] = s
		end
	end
	return #kept > 0 and kept or nil
end

local function hiddenEntries(cardId)
	return ns.Settings.ListIgnoredQuests(cardId)
end

local function hiddenCount(cardId)
	return ns.Settings.CountIgnored(cardId)
end

local function anyVisible()
	for _, id in ipairs(ORDER) do
		if visibleStops(id) then return true end
		if hiddenCount(id) > 0 then return true end
	end
	return false
end

local function anyStored()
	for _, id in ipairs(ORDER) do
		local c = cards[id]
		if c and c.stops and #c.stops > 0 then return true end
		if hiddenCount(id) > 0 then return true end
	end
	return false
end

local function hiddenStopFromEntry(e)
	return {
		quest = e.id,
		quests = { [e.id] = true },
		title = e.title or ("#" .. tostring(e.id)),
		level = e.level,
		hidden = true,
	}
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

--------------------------------------------------------------------------------
-- Row copy — same shape as Polestar goal rows: quest on top, task under it,
-- optional note. Quest / NPC / item names take Theme colours.
--------------------------------------------------------------------------------

local function hexOf(kind)
	local Theme = theme()
	if Theme and Theme.Hex then return Theme.Hex(kind) end
	return "ffffffff"
end

local function paint(kind, text)
	if type(text) ~= "string" or text == "" then return text end
	return "|c" .. hexOf(kind) .. text .. "|r"
end

local function quoted(title)
	if type(title) ~= "string" or title == "" then return title end
	if Polestar and Polestar.Quoted then return Polestar.Quoted(title) end
	return '"' .. title .. '"'
end

-- Resolve giver / turn-in NPC (Polestar Engine: Names.Npc(npc) or npcName).
local function npcOf(stop, g)
	local N = Polestar and Polestar.Names
	g = g or (stop and stop.goals and stop.goals[1])
	local who
	if g then
		who = (N and g.npc and N.Npc and N.Npc(g.npc))
			or g.npcName
			or (N and g.object and N.Object and N.Object(g.object))
			or g.objName
			or g.target
	end
	if (not who or who == "") and stop then
		-- Route.GoalDetail puts the NPC on stop.detail for accept/turnin.
		local d = stop.detail
		local placeholders = { ["Pick up"] = true, ["Hand in"] = true, ["Accept"] = true, ["Turn in"] = true }
		if type(d) == "string" and d ~= "" and d ~= stop.title and not stop.dungeon and not placeholders[d] then
			who = d
		end
	end
	if type(who) == "string" and who ~= "" then return who end
	return nil
end

local function questTitleOf(stop, g)
	if g and type(g.title) == "string" and g.title ~= "" then return g.title end
	if stop and type(stop.title) == "string" and stop.title ~= "" then return stop.title end
	local q = (g and g.quest) or (stop and stop.quest)
	if q then
		local Compat = Polestar and Polestar.Compat
		local N = Polestar and Polestar.Names
		return (Compat and Compat.GetQuestTitle and Compat.GetQuestTitle(q))
			or (N and N.Quest and N.Quest(q))
			or ("#" .. tostring(q))
	end
	return "Quest"
end

-- Objective count "0/1" for a collect/kill goal, when the quest is in the log.
local function goalProgress(g)
	if not g or not g.quest then return nil end
	local Compat = Polestar and Polestar.Compat
	if not (Compat and Compat.GetQuestObjectives) then return nil end
	local objs = Compat.GetQuestObjectives(g.quest)
	if not objs then return nil end
	local oi = tonumber(g.oi)
	local o = oi and objs[oi]
	if not o and g.itemName then
		local label = Compat.ObjectiveLabel
		for _, line in ipairs(objs) do
			local t = label and label(line.text) or line.text
			if type(t) == "string" and t:find(g.itemName, 1, true) then o = line break end
		end
	end
	o = o or objs[1]
	if not o or not o.numRequired or o.numRequired <= 0 then return nil end
	local Theme = theme()
	local full = (o.numFulfilled or 0) >= o.numRequired
	local h = Theme and Theme.Hex and Theme.Hex(full and "success" or "text") or "ffffffff"
	return "|c" .. h .. string.format("%d/%d", o.numFulfilled or 0, o.numRequired) .. "|r"
end

-- Task line only — quest title is always the Quest row above.
local function taskFromGoal(stop, g)
	if type(g) ~= "table" then return nil end
	local t = g.t
	local who = npcOf(stop, g)
	local item = g.itemName
	local target = g.target

	if t == "accept" then
		return who and ("Accept from " .. paint("npc", who)) or "Accept"
	end
	if t == "turnin" then
		local verb = g.direct and "Hand in" or "Turn in"
		return who and (verb .. " at " .. paint("npc", who)) or verb
	end
	if t == "talk" then
		return "Talk to " .. paint("npc", who or target or "NPC")
	end
	if t == "collect" then
		local line = "Collect " .. (item and paint("item", item) or target and paint("item", target) or "item")
		local prog = goalProgress(g)
		return prog and (line .. "  " .. prog) or line
	end
	if t == "kill" then
		local name = target or who or "enemy"
		local line = (g.tame and "Tame " or "Kill ") .. paint("npc", name)
		local prog = goalProgress(g)
		return prog and (line .. "  " .. prog) or line
	end
	if t == "interact" then
		return "Click " .. paint("object", g.objName or target or "object")
	end
	if t == "use" then
		return "Use " .. paint("item", item or "item")
	end
	if t == "complete" then
		return "Complete"
	end
	if type(g.text) == "string" and g.text ~= "" then return g.text end
	return nil
end

local function taskFromKind(stop)
	local kind = stop.kind
	local who = npcOf(stop)
	if kind == "turnin" then
		return who and ("Turn in at " .. paint("npc", who)) or "Turn in"
	end
	if kind == "pickup" or kind == "accept" then
		return who and ("Accept from " .. paint("npc", who)) or "Accept"
	end
	if kind == "series" then
		return who and ("Start from " .. paint("npc", who)) or "Start"
	end
	if stop.goalType == "collect" or stop.goalType == "kill" or stop.goalType == "talk"
		or stop.goalType == "interact" or stop.goalType == "use" then
		return taskFromGoal(stop, {
			t = stop.goalType,
			npcName = who,
			itemName = stop.goalType == "collect" and stop.detail or nil,
			target = stop.detail,
			quest = stop.quest,
			title = stop.title,
		})
	end
	return who and paint("npc", who) or nil
end

-- -> quest title, task line(s), note (dungeon / extra)
local function rowCopy(stop)
	local title = questTitleOf(stop)
	local titleLine = paint("quest", quoted(title) or title or "Quest")

	local tasks = {}
	local goals = stop.goals
	if goals and #goals > 0 then
		for _, g in ipairs(goals) do
			if g and g.t and g.t ~= "goto" and g.t ~= "note" then
				local task = taskFromGoal(stop, g)
				if task then tasks[#tasks + 1] = task end
			end
		end
	end
	if #tasks == 0 then
		local task = taskFromKind(stop)
		if task then tasks[1] = task end
	end

	local noteParts = {}
	if type(stop.note) == "string" and stop.note ~= "" then
		noteParts[#noteParts + 1] = stop.note
	end
	if stop.dungeon and stop.dungeon ~= "" then
		noteParts[#noteParts + 1] = stop.dungeon
	end

	return titleLine,
		#tasks > 0 and table.concat(tasks, "\n") or nil,
		#noteParts > 0 and table.concat(noteParts, " · ") or nil
end

local function rowPlain(stop)
	local main, detail = rowCopy(stop)
	local s = (main or stop.title or "Quest")
	if detail then s = s .. " — " .. detail end
	return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")):gsub("\n", " · ")
end

local function switchToOffRoad()
	local E = Polestar and Polestar.Engine
	if E and E.GetTabs and E.SelectTab then
		for i, t in ipairs(E.GetTabs() or {}) do
			if t.guideId == ns.GUIDE_ID then
				E.SelectTab(i)
				return
			end
		end
	end
	if not (ns.Route and ns.Route.Start) then return end
	local ok, err = ns.Route.Start(true)
	if ok or err ~= "full" then return end
	if UIErrorsFrame and UIErrorsFrame.AddMessage then
		UIErrorsFrame:AddMessage("Off Road: six tabs is the limit. Close one to open another.", 1, 0.35, 0.35)
	end
end

-- Map % for Nav.SetTarget: stop.mx/my, else goal.x/y, else world → map.
local function stopAimPoint(stop)
	if not stop then return nil end
	local map = stop.map
	local x, y = tonumber(stop.mx), tonumber(stop.my)
	local f = stop.f
	if not (map and x and y) then
		local g = stop.goals and stop.goals[1]
		if g and g.map and g.x and g.y then
			map, x, y, f = g.map, tonumber(g.x), tonumber(g.y), g.f or f
		end
	end
	if not (map and x and y) and stop.c and stop.x and stop.y then
		local Compat = Polestar and Polestar.Compat
		if Compat and Compat.WorldToMap then
			local mx, my = Compat.WorldToMap(stop.c, stop.x, stop.y, stop.map or map)
			if mx and my then
				map, x, y = stop.map or map, mx, my
			end
		end
	end
	if not (map and x and y) then return nil end
	-- 0–1 map coords → percent (some blobs leak that).
	if x <= 1 and y <= 1 then x, y = x * 100, y * 100 end
	return map, x, y, f
end

local aimedStop -- last Off Road card row we pointed at (highlight)

-- Must be above aimStop / row OnClick (Lua local scope — later locals are nil globals).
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

local function paintAimMark(r, on)
	if not r.Mark then
		r.Mark = r:CreateTexture(nil, "ARTWORK")
		r.Mark:SetPoint("TOPLEFT", r, "TOPLEFT", 0, 0)
		r.Mark:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
		r.Mark:SetWidth(3)
		r.Mark:SetTexture("Interface\\Buttons\\WHITE8X8")
	end
	if on then
		local W = widgets()
		if W and W.Color then pcall(W.Color, r.Mark, "accent") end
		r.Mark:Show()
	else
		r.Mark:Hide()
	end
end

local function aimLabel(stop)
	local g = stop.goals and stop.goals[1]
	local who = g and (g.npcName or g.objName or g.target)
	if not who and type(stop.detail) == "string" and stop.detail ~= stop.title and not stop.dungeon then
		who = stop.detail
	end
	return who or stop.title or "Off Road"
end

local function paintAimedRows()
	for _, id in ipairs(ORDER) do
		local c = cards[id]
		for _, r in ipairs(c and c.rows or {}) do
			if r:IsShown() then paintAimMark(r, r.stop == aimedStop) end
		end
	end
	local G = gf()
	if G and G.UpdateTargets then pcall(G.UpdateTargets) end
end

-- Same idea as While-here: sticky aim (not a StartTrip — that ends on arrival
-- and snaps the arrow straight back to the live step when you're already near).
local function aimStop(stop)
	if not stop then return end
	local E = Polestar and Polestar.Engine
	local Nav = Polestar and Polestar.Nav
	local q = questIdOf(stop)

	-- 1) Quest already on While-here → Engine.AimWhileHere (proven path).
	if E and E.AimWhileHere and E.GetWhileHereList and q then
		local ok, list = pcall(E.GetWhileHereList)
		if ok and type(list) == "table" then
			for i, v in ipairs(list) do
				if tonumber(v.quest) == q then
					if E.AimWhileHere(i) then
						if Nav and Nav.ReleaseTarget then Nav.ReleaseTarget() end
						aimedStop = stop
						paintAimedRows()
						return
					end
					break
				end
			end
		end
	end

	-- 2) Sticky Nav override (Layers while-here when paused — no StartTrip).
	if not (Nav and Nav.SetTarget) then return end
	local map, x, y, f = stopAimPoint(stop)
	if not map then
		-- Last resort: world yards → player map.
		local Compat = Polestar and Polestar.Compat
		if Compat and Compat.WorldToMap and stop.c and stop.x and stop.y then
			local pmap = Compat.GetPlayerMapPosition and select(1, Compat.GetPlayerMapPosition())
			map = stop.map or pmap
			if map then
				x, y = Compat.WorldToMap(stop.c, stop.x, stop.y, map)
				f = stop.f
			end
		end
	end
	if not (map and x and y) then
		if UIErrorsFrame and UIErrorsFrame.AddMessage then
			UIErrorsFrame:AddMessage("Off Road: no map position for this stop", 1, 0.35, 0.35)
		end
		return
	end
	if x <= 1 and y <= 1 then x, y = x * 100, y * 100 end

	-- Drop any leftover trip so EndTrip can't yank us back next frame.
	if Nav.EndTrip then pcall(Nav.EndTrip) end
	local name = aimLabel(stop)
	local t = Nav.SetTarget(map, x, y, name, f)
	if not t then
		-- Retry without floor flag (some maps reject "e").
		t = Nav.SetTarget(map, x, y, name, nil)
	end
	if not t then
		if UIErrorsFrame and UIErrorsFrame.AddMessage then
			UIErrorsFrame:AddMessage("Off Road: could not point the arrow here", 1, 0.35, 0.35)
		end
		return
	end
	if Nav.SayGuideHidden then Nav.SayGuideHidden() end
	aimedStop = stop
	paintAimedRows()
end

-- XP you'd get for this quest at your level (Codex × Levels.Share), or nil.
local function questXpNow(stop)
	local q = questIdOf(stop)
	if not q then return nil end
	local Codex = Polestar and Polestar.Codex
	local Levels = Polestar and Polestar.Levels
	local Compat = Polestar and Polestar.Compat
	local rec = Codex and Codex.Quest and Codex.Quest(q)
	local base = rec and tonumber(rec.xp)
	if not base or base <= 0 then return nil end
	local level = (UnitLevel and UnitLevel("player")) or 1
	local qlvl = (Compat and Compat.GetQuestLevel and Compat.GetQuestLevel(q))
		or tonumber(rec.level) or level
	local share = Levels and Levels.Share and Levels.Share(level, qlvl) or 1
	return math.floor(base * share + 0.5)
end

local function fmtXp(xp)
	if type(xp) ~= "number" or xp <= 0 then return "" end
	local n = Polestar and Polestar.Thousands and Polestar.Thousands(xp) or tostring(xp)
	return n .. " XP"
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

local function questsOfStop(stop)
	local qs = {}
	for q in pairs((stop and stop.quests) or {}) do qs[q] = true end
	if stop and stop.quest then qs[stop.quest] = true end
	return qs
end

local function dismissStop(cardId, stop)
	ns.SetQuestsOnRoute(questsOfStop(stop), false, {
		title = stop.title,
		level = stop.level,
		card = cardId,
	})
end

local function restoreStop(stop)
	ns.SetQuestsOnRoute(questsOfStop(stop), true)
end

local function cardLimit()
	local h = 220
	if ns.Settings then h = tonumber(ns.Settings.Get("cardHeight")) or h end
	if h < 120 then h = 120 end
	if h > 480 then h = 480 end
	return h
end

local function isFolded(id)
	local key = FOLD_KEY[id]
	return key and ns.Settings and ns.Settings.Get(key) and true or false
end

local function taskLine(n)
	n = tonumber(n) or 0
	if n == 1 then return "1 task" end
	return string.format("%d tasks", n)
end

local function syncBar(c)
	local sf = c.scroll
	local bar = sf and sf.Bar
	if not bar then return end
	local view = sf.psView or sf:GetHeight() or 0
	local content = sf.psContent or 0
	if (c.hover or c.dragging) and content > view + 1 and view > 0 then
		bar:Show()
	else
		bar:Hide()
	end
end

local function bindHover(c, f)
	if not f or f.psOffRoadHover then return end
	f.psOffRoadHover = true
	f:HookScript("OnEnter", function()
		c.hover = true
		syncBar(c)
	end)
	f:HookScript("OnLeave", function()
		ns.After(0, function()
			if c.dragging then return end
			if c.frame and c.frame:IsShown() and c.frame.IsMouseOver and c.frame:IsMouseOver() then
				return
			end
			c.hover = false
			syncBar(c)
		end)
	end)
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
	if c and c.frame and c.scroll and c.Hidden and c.frame:GetParent() == parent then return c end
	local Theme, W = theme(), widgets()
	if not (Theme and W and W.Scroll and parent) then return nil end
	local style = STYLES[id] or STYLES.side

	c = c or { id = id, stops = {}, title = "Off Road", rows = {} }
	c.style = style
	c.id = id

	if c.frame then c.frame:Hide() end
	c.frame = CreateFrame("Frame", "PolestarOffRoadCard_" .. id, parent)
	c.frame:Hide()
	c.frame:EnableMouse(true)
	c.frame:EnableMouseWheel(true)

	c.panel = c.frame:CreateTexture(nil, "BACKGROUND", nil, -6)
	c.panel:SetTexture(Theme.Media("white"))
	c.panel:SetPoint("TOPLEFT", c.frame, "TOPLEFT", PAD - 6, -3)
	c.panel:SetPoint("BOTTOMRIGHT", c.frame, "BOTTOMRIGHT", -(PAD - 6), 3)

	c.edge = c.frame:CreateTexture(nil, "ARTWORK")
	c.edge:SetTexture(Theme.Media("white"))
	c.edge:SetPoint("TOPLEFT", c.panel, "TOPLEFT", 0, 0)
	c.edge:SetPoint("BOTTOMLEFT", c.panel, "BOTTOMLEFT", 0, 0)
	c.edge:SetWidth(2)

	if W.Painter then
		W.Painter(c.panel, function() paintPanel(c) end)
	else
		paintPanel(c)
	end

	c.scroll = W.Scroll(c.frame)
	c.scroll:EnableMouse(true)
	c.body = c.scroll.Child
	local bar = c.scroll.Bar
	if bar then
		-- W.Scroll shows the bar whenever the list overflows. Keep it hidden
		-- until the pointer is on the card (or the thumb is being dragged).
		bar:HookScript("OnShow", function(self)
			if c.hover or c.dragging then return end
			self:Hide()
		end)
		bar:HookScript("OnMouseDown", function() c.dragging = true end)
		bar:HookScript("OnMouseUp", function()
			c.dragging = false
			if not (c.frame.IsMouseOver and c.frame:IsMouseOver()) then c.hover = false end
			syncBar(c)
		end)
	end

	c.label = W.Text(c.frame, "small", "accent")
	c.sub = W.Text(c.frame, "caption", "textMuted")
	c.count = W.Text(c.frame, "caption", "textMuted")
	c.label:SetJustifyH("LEFT")
	c.label:SetWordWrap(false)
	c.sub:SetJustifyH("LEFT")
	c.sub:SetWordWrap(true)
	c.count:SetJustifyH("RIGHT")
	c.count:SetWordWrap(false)
	local e = style.edge
	c.label:SetTextColor(e.r, e.g, e.b, 1)

	c.head = CreateFrame("Button", nil, c.frame)
	c.head:RegisterForClicks("LeftButtonUp")
	c.head:SetScript("OnClick", function()
		local key = FOLD_KEY[c.id]
		if not (key and ns.Settings) then return end
		ns.Settings.Set(key, not isFolded(c.id))
	end)
	c.head:SetScript("OnEnter", function(self)
		local W2 = widgets()
		if not (W2 and W2.Tooltip) then return end
		local n = #(c.stops or {})
		if isFolded(c.id) then
			W2.Tooltip(self, "ANCHOR_TOP", taskLine(n), { "Click to expand." })
		else
			W2.Tooltip(self, "ANCHOR_TOP", c.title or "Off Road", { "Click to fold." })
		end
	end)
	c.head:SetScript("OnLeave", function(self)
		local W2 = widgets()
		if W2 and W2.HideTooltip then W2.HideTooltip(self) end
	end)

	-- Top-right chevron → Off Road guide tab. Opens one when it isn't already.
	c.Go = CreateFrame("Button", nil, c.frame)
	c.Go:SetSize(22, 22)
	c.Go.tex = c.Go:CreateTexture(nil, "ARTWORK")
	c.Go.tex:SetAllPoints()
	local chev = Theme.Media and Theme.Media("chevron-right")
	if chev then c.Go.tex:SetTexture(chev) end
	c.Go.tex:SetVertexColor(e.r, e.g, e.b, 1)
	c.Go:SetFrameLevel(c.head:GetFrameLevel() + 2)
	c.Go:SetScript("OnClick", switchToOffRoad)
	c.Go:SetScript("OnEnter", function(self)
		local W2 = widgets()
		if W2 and W2.Tooltip then
			W2.Tooltip(self, "ANCHOR_TOP", "Off Road", { "Open the Off Road guide tab." })
		end
	end)
	c.Go:SetScript("OnLeave", function(self)
		local W2 = widgets()
		if W2 and W2.HideTooltip then W2.HideTooltip(self) end
	end)

	-- Left of chevron: show / hide ignored tasks (same list as card X).
	c.Hidden = CreateFrame("Button", nil, c.frame)
	c.Hidden:SetSize(22, 22)
	c.Hidden.tex = c.Hidden:CreateTexture(nil, "ARTWORK")
	c.Hidden.tex:SetAllPoints()
	local skipTex = Theme.Media and Theme.Media("skip")
	if skipTex then c.Hidden.tex:SetTexture(skipTex) end
	c.Hidden.tex:SetVertexColor(e.r, e.g, e.b, 1)
	c.Hidden:SetFrameLevel(c.head:GetFrameLevel() + 2)
	c.Hidden:SetScript("OnClick", function()
		c.showHidden = not c.showHidden
		if c.showHidden and isFolded(c.id) and ns.Settings then
			local key = FOLD_KEY[c.id]
			if key then ns.Settings.Set(key, false) end
		end
		if GP.Refresh then GP.Refresh() end
	end)
	c.Hidden:SetScript("OnEnter", function(self)
		local W2 = widgets()
		if not (W2 and W2.Tooltip) then return end
		local n = hiddenCount(c.id)
		if c.showHidden then
			W2.Tooltip(self, "ANCHOR_TOP", "Hidden tasks", {
				string.format("%d hidden — click to hide this list.", n),
			})
		else
			W2.Tooltip(self, "ANCHOR_TOP", "Hidden tasks", {
				string.format("%d hidden — click to show and restore.", n),
			})
		end
	end)
	c.Hidden:SetScript("OnLeave", function(self)
		local W2 = widgets()
		if W2 and W2.HideTooltip then W2.HideTooltip(self) end
	end)

	c.frame:SetScript("OnMouseWheel", function(_, delta)
		local sf = c.scroll
		if not (sf and sf:IsShown()) then return end
		local wheel = sf:GetScript("OnMouseWheel")
		if wheel then wheel(sf, delta) end
		syncBar(c)
	end)

	bindHover(c, c.frame)
	bindHover(c, c.head)
	bindHover(c, c.Go)
	bindHover(c, c.Hidden)
	bindHover(c, c.scroll)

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
		r.Xp = W.Text(r, "small", "textMuted")
		r.Dist = W.Text(r, "small", "textMuted")
		r.Quest = W.Text(r, "goal", "text")
		r.Task = W.Text(r, "body", "text")
		r.Note = W.Text(r, "caption", "textMuted")
	else
		r.Xp = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		r.Dist = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
		r.Quest = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
		r.Task = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
		r.Note = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	end
	for _, fs in ipairs({ r.Quest, r.Task, r.Note }) do
		fs:SetJustifyH("LEFT")
		fs:SetJustifyV("TOP")
		fs:SetWordWrap(true)
	end
	r.Xp:SetJustifyH("LEFT")
	r.Dist:SetJustifyH("RIGHT")

	if W and W.IconButton then
		r.Close = W.IconButton(r, "close", 18, "Hide from Off Road", function()
			if r.stop and not r.stop.hidden then dismissStop(c.id, r.stop) end
		end)
	else
		r.Close = CreateFrame("Button", nil, r)
		r.Close:SetSize(18, 18)
		r.Close:SetScript("OnClick", function()
			if r.stop and not r.stop.hidden then dismissStop(c.id, r.stop) end
		end)
	end

	-- Same affordance as Polestar StepList's "Unskip it".
	r.Unskip = CreateFrame("Button", nil, r)
	r.Unskip:RegisterForClicks("LeftButtonUp")
	if W and W.Text then
		r.Unskip.Label = W.Text(r.Unskip, "caption", "accent")
	else
		r.Unskip.Label = r.Unskip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	end
	r.Unskip.Label:SetText("Bring it back")
	r.Unskip.Label:SetPoint("RIGHT", r.Unskip, "RIGHT", 0, 0)
	r.Unskip:SetSize(math.ceil((r.Unskip.Label:GetStringWidth() or 70) + 4), 16)
	r.Unskip:SetScript("OnClick", function()
		if r.stop and r.stop.hidden then restoreStop(r.stop) end
	end)
	r.Unskip:SetScript("OnEnter", function(self)
		local W2 = widgets()
		if W2 and W2.Color then W2.Color(self.Label, "text") end
		if W2 and W2.Tooltip then
			W2.Tooltip(self, "ANCHOR_TOP", "Bring it back", { "Show this quest on Off Road again." })
		end
	end)
	r.Unskip:SetScript("OnLeave", function(self)
		local W2 = widgets()
		if W2 and W2.Color then W2.Color(self.Label, "accent") end
		if W2 and W2.HideTooltip then W2.HideTooltip(self) end
	end)
	r.Unskip:Hide()

	r:EnableMouse(true)
	r:SetScript("OnMouseWheel", function(_, delta)
		local sf = c.scroll
		if not (sf and sf:IsShown()) then return end
		local wheel = sf:GetScript("OnMouseWheel")
		if wheel then wheel(sf, delta) end
		syncBar(c)
	end)
	r:SetScript("OnClick", function(_, button)
		if not r.stop then return end
		if r.stop.hidden then
			if button == "LeftButton" then restoreStop(r.stop) end
			return
		end
		if button == "RightButton" then
			dismissStop(c.id, r.stop)
			return
		end
		local q = questIdOf(r.stop)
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
		local lines
		if self.stop.hidden then
			lines = {
				rowPlain(self.stop),
				{ "Hidden from Off Road.", 0.7, 0.74, 0.92 },
				{ "Click or use Bring it back to restore.", e.r, e.g, e.b },
			}
		else
			lines = {
				rowPlain(self.stop),
				{ "Off Road — side quest in this zone, not on this leveling step.", 0.7, 0.74, 0.92 },
				{ "Click to point the arrow here", e.r, e.g, e.b },
				{ "Shift-click or middle-click: open in quest log", 0.65, 0.70, 0.85 },
				{ "Right-click / X: hide (skip button restores)", 0.65, 0.70, 0.85 },
			}
		end
		W2.Tooltip(self, "ANCHOR_RIGHT", c.title or "Off Road", lines)
	end)
	r:SetScript("OnLeave", function(self)
		local W2 = widgets()
		if W2 and W2.HideTooltip then W2.HideTooltip(self) end
	end)

	bindHover(c, r)
	c.rows[i] = r
	return r
end

local function placeHead(c, width, folded, n, nHidden)
	local style = c.style or STYLES.side
	local e = style.edge
	c.label:SetText(c.title or "Off Road")
	nHidden = nHidden or 0

	if c.Go then
		c.Go:ClearAllPoints()
		c.Go:SetPoint("TOPRIGHT", c.frame, "TOPRIGHT", -(PAD - 2), folded and -4 or -6)
		c.Go:Show()
		c.Go.tex:SetVertexColor(e.r, e.g, e.b, 1)
	end

	local rightAnchor = c.Go
	local rightReserve = 22
	if c.Hidden then
		if nHidden > 0 then
			c.Hidden:ClearAllPoints()
			c.Hidden:SetPoint("TOPRIGHT", c.Go, "TOPLEFT", -2, 0)
			c.Hidden:Show()
			local a = c.showHidden and 1 or 0.75
			c.Hidden.tex:SetVertexColor(e.r, e.g, e.b, a)
			rightAnchor = c.Hidden
			rightReserve = 22 + 2 + 22
		else
			c.Hidden:Hide()
			c.showHidden = false
		end
	end

	c.label:ClearAllPoints()
	c.label:SetPoint("TOPLEFT", c.frame, "TOPLEFT", PAD, folded and -8 or -9)
	local headH
	if folded then
		c.sub:Hide()
		local countBits = { taskLine(n) }
		if nHidden > 0 then
			countBits[#countBits + 1] = string.format("%d hidden", nHidden)
		end
		c.count:SetText(table.concat(countBits, " · "))
		c.count:Show()
		local countW = math.ceil((c.count:GetStringWidth() or 36) + 8)
		c.label:SetWidth(math.max(40, width - PAD - (PAD - 2) - rightReserve - 6 - countW))
		c.count:ClearAllPoints()
		c.count:SetPoint("RIGHT", rightAnchor, "LEFT", -4, 0)
		headH = 8 + (c.label:GetStringHeight() or 12) + 8
	else
		c.count:Hide()
		local sub = c.subtitle or style.sub
		if c.showHidden and nHidden > 0 then
			sub = string.format("Hidden · %d — click a row to restore", nHidden)
		end
		c.sub:SetText(sub)
		c.sub:Show()
		local textW = math.max(40, width - PAD - (PAD - 2) - rightReserve - 6)
		c.label:SetWidth(textW)
		c.sub:ClearAllPoints()
		c.sub:SetPoint("TOPLEFT", c.label, "BOTTOMLEFT", 0, -2)
		c.sub:SetWidth(textW)
		headH = 9 + (c.label:GetStringHeight() or 12) + 2 + (c.sub:GetStringHeight() or 11) + 6
	end
	if c.head and rightAnchor then
		c.head:ClearAllPoints()
		c.head:SetPoint("TOPLEFT", c.frame, "TOPLEFT", 0, 0)
		c.head:SetPoint("TOPRIGHT", rightAnchor, "TOPLEFT", -2, 0)
		c.head:SetHeight(headH)
	end
	return headH
end

local function hideRows(c)
	for _, r in ipairs(c.rows or {}) do
		r:Hide()
		r.stop = nil
	end
end

local function paintStopRow(c, r, stop, width, iy)
	r.stop = stop
	r:Show()
	local W = widgets()
	local Theme = theme()
	local hidden = stop.hidden and true or false

	if hidden then
		local skipTex = Theme and Theme.Media and Theme.Media("skip")
		if skipTex then r.Icon:SetTexture(skipTex) end
		if W and W.Color then W.Color(r.Icon, "textMuted") end
		r.Xp:SetText("")
		r.Xp:Hide()
		r.Dist:SetText("")
		r.Dist:Hide()
		r.Quest:SetText(paint("textMuted", quoted(stop.title) or stop.title or "Quest"))
		r.Task:SetText("")
		r.Task:Hide()
		r.Note:SetText("")
		r.Note:Hide()
		paintAimMark(r, false)
	else
		local tex, verb, _, color = ns.Icons and ns.Icons.ForStop(stop)
		if tex then r.Icon:SetTexture(tex) end
		if W and W.Color then
			W.Color(r.Icon, color or (ns.Icons and ns.Icons.Color and ns.Icons.Color(verb)) or "quest")
		end
		local xpText = fmtXp(questXpNow(stop))
		local distText = fmtDist(playerYardsTo(stop))
		if xpText ~= "" then
			r.Xp:SetText(xpText)
			r.Xp:Show()
		else
			r.Xp:SetText("")
			r.Xp:Hide()
		end
		r.Dist:SetText(distText)
		r.Dist:Show()
		local main, detail, note = rowCopy(stop)
		-- Quest name on top; task (Collect / Accept from / …) under it.
		r.Quest:SetText(main or paint("quest", quoted(stop.title) or stop.title or "Quest"))
		if detail then
			r.Task:SetText(detail)
			r.Task:Show()
		else
			r.Task:SetText("")
			r.Task:Hide()
		end
		if note then
			r.Note:SetText(note)
			r.Note:Show()
		else
			r.Note:SetText("")
			r.Note:Hide()
		end
		paintAimMark(r, aimedStop == stop)
	end

	local closeR = PAD - 4 + 9
	r.Close:ClearAllPoints()
	r.Close:SetPoint("CENTER", r, "TOPRIGHT", -closeR, -10)
	r.Close:SetShown(not hidden)
	if r.Unskip then
		r.Unskip:ClearAllPoints()
		r.Unskip:SetPoint("TOPRIGHT", r, "TOPRIGHT", -(PAD - 4), -8)
		r.Unskip:SetShown(hidden)
	end
	r.Dist:ClearAllPoints()
	if not hidden then
		r.Dist:SetPoint("RIGHT", r.Close, "LEFT", -4, 0)
	end
	r.Icon:ClearAllPoints()
	r.Icon:SetPoint("CENTER", r, "TOPLEFT", PAD + ICON / 2, -10)
	r.Xp:ClearAllPoints()
	r.Xp:SetPoint("LEFT", r, "TOPLEFT", TEXT_X, -10)

	local rightPad = hidden and ((r.Unskip and r.Unskip:GetWidth() or 70) + 12) or (PAD - 4)
	local textW = math.max(40, width - TEXT_X - rightPad)
	local metaH = hidden and 0 or 12
	local y = 4 + metaH + (hidden and 0 or 2)

	r.Quest:ClearAllPoints()
	r.Quest:SetPoint("TOPLEFT", r, "TOPLEFT", TEXT_X, -y)
	r.Quest:SetWidth(textW)
	local qh = math.max(14, r.Quest:GetStringHeight() or 14)
	y = y + qh

	if r.Task:IsShown() then
		r.Task:ClearAllPoints()
		r.Task:SetPoint("TOPLEFT", r, "TOPLEFT", TEXT_X, -y - 2)
		r.Task:SetWidth(textW)
		y = y + 2 + math.max(12, r.Task:GetStringHeight() or 12)
	end
	if r.Note:IsShown() then
		r.Note:ClearAllPoints()
		r.Note:SetPoint("TOPLEFT", r, "TOPLEFT", TEXT_X, -y - 1)
		r.Note:SetWidth(textW)
		y = y + 1 + math.max(11, r.Note:GetStringHeight() or 11)
	end

	local rh = y + 6
	r:ClearAllPoints()
	r:SetPoint("TOPLEFT", c.body, "TOPLEFT", 0, -iy)
	r:SetSize(width, rh)
	return rh
end

local function measureCard(c, width)
	paintPanel(c)
	local nStops = #(c.stops or {})
	local hiddenList = hiddenEntries(c.id)
	local nHidden = #hiddenList
	local folded = isFolded(c.id)
	local headH = placeHead(c, width, folded, nStops, nHidden)
	if folded then
		hideRows(c)
		if c.scroll then c.scroll:Hide() end
		c.frame:SetHeight(headH)
		return headH
	end

	local iy = 0
	local n = 0
	for _, stop in ipairs(c.stops or {}) do
		n = n + 1
		iy = iy + paintStopRow(c, row(c, n), stop, width, iy)
	end
	if c.showHidden then
		for _, entry in ipairs(hiddenList) do
			n = n + 1
			iy = iy + paintStopRow(c, row(c, n), hiddenStopFromEntry(entry), width, iy)
		end
	end
	for i = n + 1, #(c.rows or {}) do
		c.rows[i]:Hide()
		c.rows[i].stop = nil
	end

	-- Active empty + hidden collapsed: short body so the skip button stays usable.
	local contentH = math.max(n > 0 and (iy + 4) or 1, 1)
	local room = cardLimit() - headH
	if room < 28 then room = 28 end
	local viewH = math.min(contentH, room)
	local h = headH + (n > 0 and viewH or 0)
	c.frame:SetHeight(math.max(h, headH))
	if c.scroll then
		if n > 0 then
			c.scroll:Show()
			c.scroll:ClearAllPoints()
			c.scroll:SetPoint("TOPLEFT", c.frame, "TOPLEFT", 0, -headH)
			c.scroll:SetPoint("TOPRIGHT", c.frame, "TOPRIGHT", 0, -headH)
			c.scroll:SetHeight(viewH)
			c.body:SetWidth(width)
			local W = widgets()
			if W and W.SetScrollContent then W.SetScrollContent(c.scroll, contentH, viewH) end
			syncBar(c)
		else
			c.scroll:Hide()
		end
	end
	return c.frame:GetHeight()
end

local function hideAllCards()
	for _, id in ipairs(ORDER) do
		if cards[id] and cards[id].frame then cards[id].frame:Hide() end
	end
end

local function floating()
	return ns.CardWindow and ns.CardWindow.Floating and ns.CardWindow.Floating()
end

local function shellData(id)
	local data = cards[id]
	if data then return data end
	data = {
		id = id,
		title = (STYLES[id] and id == "dungeon") and "Off Road · Dungeon prep" or "Off Road · Zone",
		subtitle = STYLES[id] and STYLES[id].sub,
		stops = {},
		rows = {},
	}
	cards[id] = data
	return data
end

local function trackFonts(host, c)
	if not (host and c) then return end
	local titles, bodies = host.psTitles, host.psBodies
	if titles then
		if c.label then titles[#titles + 1] = c.label end
		if c.count then titles[#titles + 1] = c.count end
	end
	if bodies then
		if c.sub then bodies[#bodies + 1] = c.sub end
		for _, r in ipairs(c.rows or {}) do
			if r.Quest then bodies[#bodies + 1] = r.Quest end
			if r.Task then bodies[#bodies + 1] = r.Task end
			if r.Note then bodies[#bodies + 1] = r.Note end
			if r.Xp then bodies[#bodies + 1] = r.Xp end
			if r.Dist then bodies[#bodies + 1] = r.Dist end
		end
	end
end

-- Stack cards under anchorFrame (a guide part or a floating host body).
-- ids: which cards; claimStack: re-hang claimed after/along/… (guide only).
-- host: optional floating window (font tracking). -> height added
local function stackCards(parent, width, anchorFrame, ids, claimStack, host)
	local prev = anchorFrame or parent
	local added = 0
	local gap = anchorFrame and 4 or 0

	for _, id in ipairs(ids or ORDER) do
		local stops = visibleStops(id)
		local nHidden = hiddenCount(id)
		if stops or nHidden > 0 then
			local data = shellData(id)
			local c = ensureCard(id, parent)
			if c then
				c.title = data.title or c.title
				c.subtitle = data.subtitle or (STYLES[id] and STYLES[id].sub)
				c.stops = stops or {}
				local h = measureCard(c, width)
				c.frame:ClearAllPoints()
				if added == 0 and not anchorFrame then
					c.frame:SetPoint("TOPLEFT", parent, "TOPLEFT", 0, 0)
					c.frame:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
				else
					c.frame:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -gap)
					c.frame:SetPoint("TOPRIGHT", prev, "BOTTOMRIGHT", 0, -gap)
				end
				c.frame:Show()
				c.body:Show()
				trackFonts(host, c)
				prev = c.frame
				added = added + gap + h
				gap = 6
			end
		end
	end

	if claimStack then
		for _, name in ipairs(STACK) do
			local it = held[name]
			local f = it and it.frame
			if f and f:IsShown() then
				local h = it.h or f:GetHeight() or 0
				f:ClearAllPoints()
				f:SetParent(parent)
				f:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", f.psInset or 0, -gap)
				f:SetPoint("TOPRIGHT", prev, "BOTTOMRIGHT", 0, -gap)
				prev = f
				added = added + gap + h
				gap = 0
			end
		end
	end
	wipe(held)
	return added
end

-- Floating window body: cards only, no guide-part claims. -> height
function GP.LayoutHost(parent, width, ids, host)
	if not parent then return 0 end
	-- Hide cards that are not in this host so a switch one↔two does not leave strays.
	local want = {}
	for _, id in ipairs(ids or {}) do want[id] = true end
	for _, id in ipairs(ORDER) do
		if not want[id] and cards[id] and cards[id].frame and cards[id].frame:GetParent() == parent then
			cards[id].frame:Hide()
		end
	end
	if not anyVisible() then return 0 end
	local has
	for _, id in ipairs(ids or {}) do
		if visibleStops(id) or hiddenCount(id) > 0 then has = true break end
	end
	if not has then return 0 end
	return stackCards(parent, width, nil, ids, false, host)
end

-- Chain: anchor → cards → claimed stack. Anchored to here (or Journey, or
-- the step card) so fitGoals moving "here" keeps us glued. In non-compact,
-- Journey sits under the step; without "here" we must hang under Journey
-- or we paint on top of it and eat its clicks.
-- -> height added under the anchor.
local function layoutChain(parts, width)
	hideAllCards()
	if floating() then
		wipe(held)
		if ns.CardWindow and ns.CardWindow.Sync then ns.CardWindow.Sync() end
		return 0
	end
	if not (parts and parts.body) or not anyVisible() then
		wipe(held)
		return 0
	end

	local body = parts.body
	local here = parts.here
	local journey = parts.journey
	local card = parts.card
	local anchor = (here and here:IsShown()) and here
		or (journey and journey:IsShown()) and journey
		or (card and card:IsShown()) and card
		or body

	return stackCards(body, width, anchor, ORDER, true, nil)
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
		-- Floating cards leave after/along/party/xp in the guide.
		if floating() then return orig(surface, ...) end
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

local layoutQueued

local function requestLayout()
	installHook()
	local G = gf()
	if not (G and G.Layout) then return end
	if layoutQueued then return end
	layoutQueued = true
	ns.After(0, function()
		layoutQueued = false
		if G.Layout then G.Layout() end
	end)
end

if ns.Settings and ns.Settings.OnChange then
	ns.Settings.OnChange(function(key)
		if key == "cardHeight" or key == "cardFoldedSide" or key == "cardFoldedDungeon"
			or key == "cardPlacement" or key == "cardWindows" then
			requestLayout()
			if ns.CardWindow and ns.CardWindow.Sync then ns.After(0, ns.CardWindow.Sync) end
		end
	end)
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
	if floating() and ns.CardWindow and ns.CardWindow.Sync then
		ns.After(0, ns.CardWindow.Sync)
	end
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

local function clearAimHighlight()
	if not aimedStop then return end
	aimedStop = nil
	for _, id in ipairs(ORDER) do
		local c = cards[id]
		for _, r in ipairs(c and c.rows or {}) do
			if r.Mark then r.Mark:Hide() end
		end
	end
end

ns.After(0, installHook)
ns.After(0.5, installHook)
ns.After(2, installHook)
if Polestar and Polestar.On then
	Polestar.On("GUIDE_CHANGED", function()
		clearAimHighlight()
		ns.After(0, function()
			installHook()
			if anyStored() then requestLayout() end
		end)
	end)
	-- Trip ended / back to guide → drop our accent bar.
	Polestar.On("NAV_TRIP", function(trip)
		if not trip then clearAimHighlight() end
	end)
	Polestar.On("STEP_CHANGED", clearAimHighlight)
end
