--[[
	Hub section "Off Road": sidebar pages About + Route + Settings.
]]

local ADDON, ns = ...

ns.Page = ns.Page or {}
local Page = ns.Page

local KEY = "OffRoad"
local PAD = 24
local ROW_H = 72 -- title + detail + rewards

local UI = Polestar and Polestar.UI
local Theme = Polestar and Polestar.Theme
local W = Polestar and Polestar.Widgets

local hub, root, routePane, scroll, body
local status, emptyTitle, emptyNote, foot
local btnStart, btnStop, btnReplan, btnClearHidden
local zoneRow
local rows, hiddenRows = {}, {}
local sectionRegistered
local tab = "about" -- "about" | "route" | "settings"
local TABS = { about = true, route = true, settings = true }

local function hexOf(kind)
	if Theme and Theme.Hex then return Theme.Hex(kind) end
	return "ffffffff"
end

local function paint(kind, text)
	if type(text) ~= "string" or text == "" then return text end
	return "|c" .. hexOf(kind) .. text .. "|r"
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

local function questRec(stop)
	local q = questIdOf(stop)
	if not q then return nil, nil end
	local Codex = Polestar and Polestar.Codex
	return Codex and Codex.Quest and Codex.Quest(q), q
end

local function questXpNow(stop)
	local rec = questRec(stop)
	local base = rec and tonumber(rec.xp)
	if not base or base <= 0 then return nil end
	local Levels = Polestar and Polestar.Levels
	local Compat = Polestar and Polestar.Compat
	local level = (UnitLevel and UnitLevel("player")) or 1
	local qlvl = (Compat and Compat.GetQuestLevel and Compat.GetQuestLevel(questIdOf(stop)))
		or tonumber(rec.level) or level
	local share = Levels and Levels.Share and Levels.Share(level, qlvl) or 1
	return math.floor(base * share + 0.5)
end

local function fmtXp(xp)
	if type(xp) ~= "number" or xp <= 0 then return nil end
	local n = Polestar and Polestar.Thousands and Polestar.Thousands(xp) or tostring(xp)
	return paint("quest", n .. " XP")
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

local function fmtDist(yards)
	if type(yards) ~= "number" then return nil end
	local text
	if Polestar and Polestar.FormatDistance then
		text = Polestar.FormatDistance(yards, { compact = true })
	else
		text = string.format("%.0f yd", yards)
	end
	-- Near = green, mid = warning, far = muted.
	local kind = yards < 80 and "success" or (yards < 250 and "warning" or "textMuted")
	return paint(kind, text)
end

local function fmtMoney(copper)
	copper = tonumber(copper)
	if not copper or copper <= 0 then return nil end
	local text = Polestar and Polestar.MoneyText and Polestar.MoneyText(copper)
	if not text or text == "" then return nil end
	return paint("place", text)
end

-- Copper reward from a goal's authored rewards, if any.
local function goalMoney(stop)
	for _, g in ipairs((stop and stop.goals) or {}) do
		local r = g.rewards
		local m = r and tonumber(r.money)
		if m and m > 0 then return m end
	end
	return nil
end

-- Item rewards only (XP/money sit in the meta strip). Codex ids, or
-- goal.rewards.choices / .items when the goal already carries them.
local function fmtRewards(stop)
	local N = Polestar and Polestar.Names
	local Compat = Polestar and Polestar.Compat
	local parts = {}
	local function colourName(id, fallback)
		id = tonumber(id)
		if not id then return fallback end
		local name = (N and N.Item and N.Item(id)) or fallback or ("#" .. id)
		local hex = hexOf("item")
		if Compat and Compat.ItemQualityHex and Compat.GetItemQuality then
			local q = Compat.GetItemQuality(id)
			if q then hex = Compat.ItemQualityHex(q) or hex end
		end
		return "|c" .. hex .. name .. "|r"
	end
	local function addItems(list, label)
		if type(list) ~= "table" or #list == 0 then return end
		local names = {}
		for _, it in ipairs(list) do
			local id = tonumber(it) or (type(it) == "table" and tonumber(it.item or it.id))
			local fallback = type(it) == "table" and (it.name or it.itemName) or nil
			if id or fallback then
				names[#names + 1] = colourName(id, fallback)
			end
		end
		if #names > 0 then
			parts[#parts + 1] = label .. " " .. table.concat(names, ", ")
		end
	end
	for _, g in ipairs((stop and stop.goals) or {}) do
		local r = g.rewards
		if type(r) == "table" then
			addItems(r.choices, "Choose:")
			addItems(r.items or r.rewards, "Get:")
			if #parts > 0 then return table.concat(parts, "  ·  ") end
		end
	end
	local rec = questRec(stop)
	if not rec then return nil end
	addItems(rec.choices, "Choose:")
	addItems(rec.rewards, "Get:")
	if #parts == 0 then return nil end
	return table.concat(parts, "  ·  ")
end

local function plannedZone()
	local locked = ns.Settings and tonumber(ns.Settings.Get("zoneMap"))
	if locked and locked > 0 then return locked end
	if ns.Nodes and ns.Nodes.lastZone then return ns.Nodes.lastZone end
	local from = Polestar and Polestar.PlayerPoint and Polestar.PlayerPoint()
	return from and from.map
end

local function zoneName()
	local mapID = plannedZone()
	if ns.Nodes and ns.Nodes.ZoneName then return ns.Nodes.ZoneName(mapID) end
	if not mapID then return "Unknown zone" end
	local mapUI = Polestar and Polestar.UI
	if mapUI and mapUI.MapName then return mapUI.MapName(mapID) or ("Map " .. mapID) end
	return "Map " .. tostring(mapID)
end

-- Full main column (details pane is hidden on custom sections). Do NOT use
-- hub.BodyWidth — that stays at the Guides mid-pane width.
local function mainWidth()
	local w = hub and (hub:GetWidth() - (hub.psRail or 0) - (hub.psSidebar or 240) - 2) or 0
	if w <= 0 then w = 878 end
	return w
end

local ICON = 18

local function toggleStopOnRoute(stop, on)
	local qs = {}
	for q in pairs((stop and stop.quests) or {}) do qs[q] = true end
	local q = questIdOf(stop)
	if q then qs[q] = true end
	if not next(qs) then return end
	-- Route list is the Off Road guide plan (zone / side), not dungeon prep.
	ns.SetQuestsOnRoute(qs, on, on and nil or {
		title = stop.title,
		level = stop.level,
		card = "side",
	})
	-- Repaint comes from Route.OnPlan / ReplaceStops notify.
end

local function row(i)
	local r = rows[i]
	if r then return r end
	r = CreateFrame("Frame", nil, body)
	r:SetHeight(ROW_H)
	if W.Checkbox then
		r.Check = W.Checkbox(r, function(self)
			local on = self:GetChecked() and true or false
			if r.stop then toggleStopOnRoute(r.stop, on) end
		end)
		r.Check:SetSize(18, 18)
	end
	r.Num = W.Text(r, "number", "textMuted")
	r.Num:SetWidth(28)
	r.Icon = r:CreateTexture(nil, "ARTWORK")
	r.Icon:SetSize(ICON, ICON)
	r.Level = W.Text(r, "caption", "textDim")
	r.Level:SetWidth(36)
	r.Title = W.Text(r, "label", "text")
	r.Title:SetJustifyH("LEFT")
	r.Title:SetWordWrap(false)
	r.Xp = W.Text(r, "caption", "quest")
	r.Xp:SetJustifyH("LEFT")
	r.Dist = W.Text(r, "caption", "textMuted")
	r.Dist:SetJustifyH("RIGHT")
	r.Detail = W.Text(r, "caption", "textDim")
	r.Detail:SetJustifyH("LEFT")
	r.Detail:SetWordWrap(false)
	r.Rewards = W.Text(r, "caption", "textMuted")
	r.Rewards:SetJustifyH("LEFT")
	r.Rewards:SetWordWrap(false)
	r.Rule = W.Divider(r)
	r.Rule:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
	r.Rule:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
	rows[i] = r
	return r
end

local function hiddenRow(i)
	local r = hiddenRows[i]
	if r then return r end
	r = CreateFrame("Frame", nil, body)
	r:SetHeight(36)
	if W.Checkbox then
		r.Check = W.Checkbox(r, function(self)
			local q = r.questId
			if not q then return end
			-- Checked = on route. Restore uses stored card tag in ignoredMeta.
			ns.SetQuestOnRoute(q, self:GetChecked() and true or false)
		end)
		r.Check:SetSize(18, 18)
	end
	r.Title = W.Text(r, "label", "textMuted")
	r.Title:SetJustifyH("LEFT")
	r.Title:SetWordWrap(false)
	r.Level = W.Text(r, "caption", "textDim")
	r.Level:SetWidth(36)
	r.Card = W.Text(r, "caption", "textDim")
	r.Card:SetJustifyH("RIGHT")
	hiddenRows[i] = r
	return r
end

local function paintRow(r, i, stop, width)
	r:SetWidth(width)
	r.stop = stop
	if r.Check then
		r.Check:ClearAllPoints()
		r.Check:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -8)
		r.Check:SetChecked(true)
		r.Check:Show()
	end
	r.Num:ClearAllPoints()
	r.Num:SetPoint("TOPLEFT", r, "TOPLEFT", r.Check and 24 or 0, -8)
	r.Num:SetText(tostring(i))

	local tex, verb, _, color = ns.Icons and ns.Icons.ForStop(stop)
	r.Icon:ClearAllPoints()
	r.Icon:SetPoint("TOPLEFT", r.Num, "TOPRIGHT", 6, 2)
	if tex then
		r.Icon:SetTexture(tex)
		if W and W.Color then
			W.Color(r.Icon, color or (ns.Icons.Color and ns.Icons.Color(verb)) or "quest")
		end
		r.Icon:Show()
	else
		r.Icon:Hide()
	end

	local level = stop.level
	if not level then
		local Compat = Polestar and Polestar.Compat
		local qid = questIdOf(stop)
		level = Compat and Compat.GetQuestLevel and Compat.GetQuestLevel(qid)
	end
	r.Level:ClearAllPoints()
	r.Level:SetPoint("TOPLEFT", r.Icon, "TOPRIGHT", 8, -2)
	r.Level:SetText(level and ("[" .. tostring(level) .. "]") or "")

	local xpText = fmtXp(questXpNow(stop))
	local moneyText = fmtMoney(goalMoney(stop))
	local distText = fmtDist(playerYardsTo(stop))
	-- Meta strip on the right: XP · money · distance (coloured).
	local meta = {}
	if xpText then meta[#meta + 1] = xpText end
	if moneyText then meta[#meta + 1] = moneyText end
	if distText then meta[#meta + 1] = distText end
	r.Dist:ClearAllPoints()
	r.Dist:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -8)
	r.Xp:ClearAllPoints()
	r.Xp:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -8)
	if #meta > 0 then
		r.Xp:SetText(table.concat(meta, "  ·  "))
		r.Xp:Show()
		r.Dist:SetText("")
		r.Dist:Hide()
	else
		r.Xp:SetText("")
		r.Xp:Hide()
		r.Dist:Hide()
	end

	local metaW = (#meta > 0) and ((r.Xp:GetStringWidth() or 0) + 8) or 0

	r.Title:ClearAllPoints()
	r.Title:SetPoint("TOPLEFT", r.Level, "TOPRIGHT", 6, 0)
	r.Title:SetPoint("TOPRIGHT", r, "TOPRIGHT", -(metaW + 8), -8)
	r.Title:SetText(stop.title or "?")

	local detail = stop.detail
	if not detail and stop.goals and ns.Route.GoalDetail then
		detail = ns.Route.GoalDetail(stop.goals[1])
	end
	-- Prefer Polestar "from/at NPC" wording when we have a goal.
	local g = stop.goals and stop.goals[1]
	if g then
		local who = g.npcName or g.objName
		if who then
			local t = g.t or stop.goalType or stop.kind
			if t == "accept" or t == "pickup" or t == "series" then
				detail = "from " .. who
			elseif t == "turnin" then
				detail = "at " .. who
			end
		end
	end
	r.Detail:ClearAllPoints()
	r.Detail:SetPoint("TOPLEFT", r.Title, "BOTTOMLEFT", 0, -2)
	r.Detail:SetPoint("RIGHT", r, "RIGHT", -8, 0)
	local hasDetail = type(detail) == "string" and detail ~= ""
	if hasDetail then
		r.Detail:SetText(detail)
		r.Detail:Show()
	else
		r.Detail:SetText("")
		r.Detail:Hide()
	end

	local rewards = fmtRewards(stop)
	r.Rewards:ClearAllPoints()
	r.Rewards:SetPoint("TOPLEFT", hasDetail and r.Detail or r.Title, "BOTTOMLEFT", 0, -2)
	r.Rewards:SetPoint("RIGHT", r, "RIGHT", -8, 0)
	if rewards then
		r.Rewards:SetText(rewards)
		r.Rewards:Show()
	else
		r.Rewards:SetText("")
		r.Rewards:Hide()
	end

	local diff = GetQuestDifficultyColor
	if level and diff then
		local c = diff(level)
		if c then
			r.Title:SetTextColor(c.r, c.g, c.b)
			r.Level:SetTextColor(c.r, c.g, c.b)
		end
	elseif W and W.Color then
		W.Color(r.Title, "text")
		W.Color(r.Level, "textDim")
	end
	if W and W.Color then
		W.Color(r.Detail, "textDim")
	end

	-- Grow row to fit detail + rewards.
	local h = 8 + 14 + 2
	if hasDetail then h = h + 12 + 2 end
	if rewards then h = h + 12 + 2 end
	h = h + 8
	r:SetHeight(math.max(ROW_H, h))
	r:Show()
	return r:GetHeight()
end

local function renderRoute()
	local zone = zoneName()
	W.ShellTitle(hub, "Off Road", string.format(
		"Off Road · %s\nv%s · by Schmenka",
		zone, ns.VERSION or "?"
	))

	local MW = mainWidth()
	body:SetWidth(MW)
	local contentW = MW - PAD * 2

	local on = ns.Route.IsOpen()
	local planning = ns.Route.IsPlanning()
	local list = ns.Route.Stops() or {}
	local err = ns.Route.LastError()

	local statusText
	if planning then
		statusText = "Planning…"
	elseif err == "missing" then
		statusText = "Codex missing or turned off — install Polestar_Codex and /reload."
	elseif err == "combat" then
		statusText = "Waiting until combat ends."
	elseif err then
		statusText = "Plan error: " .. tostring(err)
	elseif on then
		statusText = string.format("On · following %d stop%s in %s", #list, #list == 1 and "" or "s", zone)
	else
		statusText = string.format("Off · %d stop%s planned for %s", #list, #list == 1 and "" or "s", zone)
	end
	local integ = ns.Integrate and ns.Integrate.Status and ns.Integrate.Status()
	if integ and integ ~= "" then
		statusText = statusText .. "\n" .. integ
	end
	status:ClearAllPoints()
	status:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -16)
	status:SetWidth(contentW)
	status:SetText(statusText)
	status:Show()

	local y = 16 + status:GetStringHeight() + 14

	btnStart:ClearAllPoints()
	btnStart:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
	btnStop:ClearAllPoints()
	btnStop:SetPoint("LEFT", btnStart, "RIGHT", 10, 0)
	btnReplan:ClearAllPoints()
	btnReplan:SetPoint("LEFT", btnStop, "RIGHT", 10, 0)

	btnStart:SetShown(not on)
	btnStop:SetShown(on)
	if on then
		btnReplan:ClearAllPoints()
		btnReplan:SetPoint("LEFT", btnStop, "RIGHT", 10, 0)
	else
		btnReplan:ClearAllPoints()
		btnReplan:SetPoint("LEFT", btnStart, "RIGHT", 10, 0)
	end
	if planning or err == "missing" then btnStart:Disable() else btnStart:Enable() end
	if planning then btnReplan:Disable() else btnReplan:Enable() end

	y = y + (btnStart:GetHeight() or 28) + 12

	if zoneRow then
		zoneRow:ClearAllPoints()
		zoneRow:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
		local zh = W.LayoutRow and W.LayoutRow(zoneRow, contentW) or (zoneRow:GetHeight() or 36)
		if zoneRow.Refresh then zoneRow:Refresh() end
		zoneRow:Show()
		y = y + zh + 12
	end

	emptyTitle:Hide()
	emptyNote:Hide()
	local n = 0

	if err == "missing" or err == "combat" then
		emptyTitle:ClearAllPoints()
		emptyTitle:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
		emptyTitle:SetText(err == "combat" and "In combat" or "Codex needed")
		emptyNote:ClearAllPoints()
		emptyNote:SetPoint("TOPLEFT", emptyTitle, "BOTTOMLEFT", 0, -10)
		emptyNote:SetWidth(contentW)
		emptyNote:SetText(err == "combat"
			and "Off Road will plan when you leave combat."
			or "Enable Polestar_Codex in AddOns, then /reload. Quest coordinates come from the Codex.")
		emptyTitle:Show()
		emptyNote:Show()
		y = y + 24 + 10 + emptyNote:GetStringHeight() + 24
	elseif #list == 0 then
		emptyTitle:ClearAllPoints()
		emptyTitle:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
		emptyTitle:SetText("No quests in this zone")
		emptyNote:ClearAllPoints()
		emptyNote:SetPoint("TOPLEFT", emptyTitle, "BOTTOMLEFT", 0, -10)
		emptyNote:SetWidth(contentW)
		emptyNote:SetText("Pick up quests that have objectives or turn-ins in this zone. When the list fills, hit Start guide for Polestar's arrow.")
		emptyTitle:Show()
		emptyNote:Show()
		y = y + 24 + 10 + emptyNote:GetStringHeight() + 24
	else
		if not rawget(body, "psRouteHead") then
			body.psRouteHead = W.SectionHeader(body, { plain = true })
		end
		local h = body.psRouteHead
		h.Text:SetText("Your route")
		h.Count:SetText(#list .. (#list == 1 and " stop" or " stops"))
		h.Count:Show()
		h:ClearAllPoints()
		h:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
		h:SetWidth(contentW)
		h:Show()
		y = y + h:GetHeight() + 4

		for i, stop in ipairs(list) do
			local r = row(i)
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
			local rh = paintRow(r, i, stop, contentW) or r:GetHeight() or ROW_H
			y = y + rh
			n = i
		end
	end

	if rawget(body, "psRouteHead") and (#list == 0 or err) then
		body.psRouteHead:Hide()
	end

	for i = n + 1, #rows do
		rows[i]:Hide()
		rows[i].stop = nil
	end

	local hidden = (not err) and ns.Settings and ns.Settings.ListIgnoredQuests and ns.Settings.ListIgnoredQuests() or {}
	local hn = 0
	if #hidden > 0 then
		if not rawget(body, "psHiddenHead") then
			body.psHiddenHead = W.SectionHeader(body, { plain = true })
		end
		local hh = body.psHiddenHead
		hh.Text:SetText("Hidden from Off Road")
		hh.Count:SetText(#hidden .. (#hidden == 1 and " quest" or " quests"))
		hh.Count:Show()
		hh:ClearAllPoints()
		hh:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y - 8)
		hh:SetWidth(contentW)
		hh:Show()
		y = y + 8 + hh:GetHeight() + 4

		for i, entry in ipairs(hidden) do
			local r = hiddenRow(i)
			r.questId = entry.id
			r:ClearAllPoints()
			r:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
			r:SetWidth(contentW)
			if r.Check then
				r.Check:ClearAllPoints()
				r.Check:SetPoint("LEFT", r, "LEFT", 0, 0)
				r.Check:SetChecked(false)
				r.Check:Show()
			end
			r.Level:ClearAllPoints()
			r.Level:SetPoint("LEFT", r.Check or r, r.Check and "RIGHT" or "LEFT", r.Check and 8 or 0, 0)
			r.Level:SetText(entry.level and ("[" .. tostring(entry.level) .. "]") or "")
			local cardLabel = entry.card == "dungeon" and "Dungeon" or "Zone"
			r.Card:ClearAllPoints()
			r.Card:SetPoint("RIGHT", r, "RIGHT", -4, 0)
			r.Card:SetText(paint("textDim", cardLabel))
			local cardW = (r.Card:GetStringWidth() or 40) + 8
			r.Title:ClearAllPoints()
			r.Title:SetPoint("LEFT", r.Level, "RIGHT", 6, 0)
			r.Title:SetPoint("RIGHT", r, "RIGHT", -cardW, 0)
			r.Title:SetText(entry.title or ("#" .. tostring(entry.id)))
			r:Show()
			y = y + (r:GetHeight() or 36)
			hn = i
		end

		if btnClearHidden then
			btnClearHidden:ClearAllPoints()
			btnClearHidden:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y - 8)
			btnClearHidden:Show()
			y = y + 8 + (btnClearHidden:GetHeight() or 28)
		end
	else
		if rawget(body, "psHiddenHead") then body.psHiddenHead:Hide() end
		if btnClearHidden then btnClearHidden:Hide() end
	end
	for i = hn + 1, #hiddenRows do
		hiddenRows[i]:Hide()
		hiddenRows[i].questId = nil
	end

	foot:ClearAllPoints()
	foot:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y - 12)
	foot:SetWidth(contentW)
	foot:SetText("Untick hides a stop (same as card X). Restore here, or with the skip button on the Off Road card.")
	foot:Show()
	y = y + 12 + foot:GetStringHeight() + 24

	W.SetScrollContent(scroll, y)
end

function Page.Build(parent, shell)
	if root then return root end
	if not W then return parent end
	hub = shell
	root = CreateFrame("Frame", nil, parent)
	root:SetAllPoints(parent)

	routePane = CreateFrame("Frame", nil, root)
	routePane:SetAllPoints(root)

	scroll = W.Scroll(routePane)
	scroll:SetPoint("TOPLEFT", routePane, "TOPLEFT", 0, 0)
	scroll:SetPoint("BOTTOMRIGHT", routePane, "BOTTOMRIGHT", -4, 4)
	body = scroll.Child

	status = W.Text(body, "note", "textDim")
	status:SetJustifyH("LEFT")
	status:SetWordWrap(true)

	btnStart = W.Button(body, "Start guide", function()
		local ok, err = ns.Route.Start()
		if not ok then
			ns.Print("Could not start guide (" .. tostring(err) .. ").")
		end
		Page.Render()
	end, { primary = true })

	btnStop = W.Button(body, "Remove guide", function()
		ns.Route.Stop()
		Page.Render()
	end, { ghost = true })

	btnReplan = W.Button(body, "Replan", function()
		ns.Route.PlanPreview(true)
	end, { ghost = true })

	btnClearHidden = W.Button(body, "Show all hidden", function()
		ns.ClearIgnoredQuests()
	end, { ghost = true })
	btnClearHidden:Hide()

	emptyTitle = W.Text(body, "display", "text")
	emptyNote = W.Text(body, "note", "textDim")
	emptyNote:SetWordWrap(true)
	emptyNote:SetJustifyH("LEFT")

	foot = W.Text(body, "caption", "textMuted")
	foot:SetText("Pick a zone (or Current zone), then Start guide. Settings are on the sidebar.")
	foot:SetJustifyH("LEFT")

	if W.Dropdown then
		zoneRow = W.Dropdown(body, "Zone", nil, function()
			return ns.Nodes.ZoneChoices and ns.Nodes.ZoneChoices() or { { value = 0, text = "Current zone" } }
		end, "Which zone to plan. Current zone follows you.", nil, {
			get = function() return tonumber(ns.Settings.Get("zoneMap")) or 0 end,
			set = function(v)
				if v == nil then ns.Settings.Set("zoneMap", nil)
				else ns.Settings.Set("zoneMap", tonumber(v) or 0) end
			end,
			reset = true,
		})
	end

	if ns.About and ns.About.Build then ns.About.Build(root, shell) end
	ns.SettingsUI.Build(root, shell)
	return root
end

local function hidePanes()
	if routePane then routePane:Hide() end
	if ns.About and ns.About.Hide then ns.About.Hide() end
	if ns.SettingsUI and ns.SettingsUI.Hide then ns.SettingsUI.Hide() end
end

function Page.Render()
	if not root or not W then return end
	hidePanes()
	if tab == "about" then
		if ns.About then
			ns.About.Show()
			ns.About.Render()
		end
		return
	end
	if tab == "settings" then
		ns.SettingsUI.Show()
		ns.SettingsUI.Render()
		return
	end
	if routePane then routePane:Show() end
	renderRoute()
end

function Page.Nav()
	return {
		{ key = "about", label = "About", icon = "icon-explore" },
		{ key = "route", label = "Route", icon = "icon-goto" },
		{ key = "settings", label = "Settings", icon = "sliders" },
	}, tab
end

function Page.SetTab(key)
	if not TABS[key] then return end
	tab = key
	local P = UI and UI.Picker
	if P and P.Render and root and root:IsVisible() then
		P.Render()
	else
		Page.Render()
	end
end

local function refreshIfVisible()
	if tab ~= "route" then return end
	local P = UI and UI.Picker
	if P and P.Section and P.Section() == KEY and root and root:IsVisible() then
		Page.Render()
	elseif root and root:IsVisible() and tab == "route" then
		Page.Render()
	end
end

function Page.RefreshIfVisible()
	refreshIfVisible()
end

function Page.Register()
	if sectionRegistered or not (UI and UI.RegisterSection and W) then return false end
	local ok = UI.RegisterSection({
		key = KEY,
		label = "Off Road",
		icon = "icon-explore",
		order = 25,
		build = Page.Build,
		render = function()
			-- Paint only. Planning is event/signature driven (never force
			-- from every hub repaint — that was the CPU/memory loop).
			if tab == "route" and not ns.Route.IsPlanning() then
				ns.Route.PlanPreview(false)
			end
			Page.Render()
		end,
		nav = Page.Nav,
		onNav = Page.SetTab,
	})
	if not ok then return false end
	sectionRegistered = true
	ns.Route.OnPlan(function()
		refreshIfVisible()
	end)
	return true
end

function Page.RefreshSettings()
	if zoneRow and zoneRow.Refresh then zoneRow:Refresh() end
	if ns.SettingsUI and ns.SettingsUI.Refresh then ns.SettingsUI.Refresh() end
end

function Page.Show(which)
	if TABS[which] then tab = which
	elseif which == "settings" then tab = "settings"
	elseif which == "about" then tab = "about"
	else tab = "route" end
	local P = UI and UI.Picker
	if P and P.ShowSection then P.ShowSection(KEY) end
	if UI and UI.ShowPicker then UI.ShowPicker() end
end
