--[[
	Hub section "Off Road": sidebar pages Route + Settings.
]]

local ADDON, ns = ...

ns.Page = ns.Page or {}
local Page = ns.Page

local KEY = "OffRoad"
local PAD = 24
local ROW_H = 48

local UI = Polestar and Polestar.UI
local Theme = Polestar and Polestar.Theme
local W = Polestar and Polestar.Widgets

local hub, root, routePane, scroll, body
local status, emptyTitle, emptyNote, foot
local btnStart, btnStop, btnReplan
local zoneRow
local rows = {}
local sectionRegistered
local tab = "route" -- "route" | "settings"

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

local function row(i)
	local r = rows[i]
	if r then return r end
	r = CreateFrame("Frame", nil, body)
	r:SetHeight(ROW_H)
	r.Num = W.Text(r, "number", "textMuted")
	r.Num:SetPoint("TOPLEFT", r, "TOPLEFT", 0, -6)
	r.Num:SetWidth(28)
	r.Icon = r:CreateTexture(nil, "ARTWORK")
	r.Icon:SetSize(ICON, ICON)
	r.Icon:SetPoint("TOPLEFT", r.Num, "TOPRIGHT", 6, 2)
	r.Level = W.Text(r, "caption", "textDim")
	r.Level:SetPoint("TOPLEFT", r.Icon, "TOPRIGHT", 8, -2)
	r.Level:SetWidth(36)
	r.Title = W.Text(r, "label", "text")
	r.Title:SetPoint("TOPLEFT", r.Level, "TOPRIGHT", 6, 0)
	r.Title:SetPoint("TOPRIGHT", r, "TOPRIGHT", -8, -6)
	r.Title:SetJustifyH("LEFT")
	r.Detail = W.Text(r, "caption", "textDim")
	r.Detail:SetPoint("TOPLEFT", r.Title, "BOTTOMLEFT", 0, -2)
	r.Detail:SetPoint("RIGHT", r, "RIGHT", -8, 0)
	r.Detail:SetJustifyH("LEFT")
	r.Rule = W.Divider(r)
	r.Rule:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 0, 0)
	r.Rule:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", 0, 0)
	rows[i] = r
	return r
end

local function paintRow(r, i, stop, width)
	r:SetWidth(width)
	r.Num:SetText(tostring(i))
	local tex = ns.Icons.ForStop(stop)
	if tex then
		r.Icon:SetTexture(tex)
		if W.Color then W.Color(r.Icon, "textDim") end
		r.Icon:Show()
	else
		r.Icon:Hide()
	end
	local level = stop.level
	if not level then
		local Compat = Polestar and Polestar.Compat
		local qid = stop.quest
		if not qid then for q in pairs(stop.quests or {}) do qid = q; break end end
		level = Compat and Compat.GetQuestLevel and Compat.GetQuestLevel(qid)
	end
	r.Level:SetText(level and ("[" .. tostring(level) .. "]") or "")
	r.Title:SetText(stop.title or "?")
	local detail = stop.detail
	if not detail and stop.goals and ns.Route.GoalDetail then
		detail = ns.Route.GoalDetail(stop.goals[1])
	end
	r.Detail:SetText(detail or "")
	local diff = GetQuestDifficultyColor
	if level and diff then
		local c = diff(level)
		if c then
			r.Title:SetTextColor(c.r, c.g, c.b)
			r.Level:SetTextColor(c.r, c.g, c.b)
		end
	elseif Theme and W.Color then
		W.Color(r.Title, "text")
		W.Color(r.Level, "textDim")
	end
	r:Show()
end

local function renderRoute()
	local zone = zoneName()
	W.ShellTitle(hub, "Off Road", "Off Road · " .. zone)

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
			paintRow(r, i, stop, contentW)
			y = y + ROW_H
			n = i
		end
	end

	if rawget(body, "psRouteHead") and (#list == 0 or err) then
		body.psRouteHead:Hide()
	end

	for i = n + 1, #rows do rows[i]:Hide() end

	foot:ClearAllPoints()
	foot:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y - 12)
	foot:SetWidth(contentW)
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

	ns.SettingsUI.Build(root, shell)
	return root
end

function Page.Render()
	if not root or not W then return end
	if tab == "settings" then
		if routePane then routePane:Hide() end
		ns.SettingsUI.Show()
		ns.SettingsUI.Render()
		return
	end
	ns.SettingsUI.Hide()
	if routePane then routePane:Show() end
	renderRoute()
end

function Page.Nav()
	return {
		{ key = "route", label = "Route", icon = "icon-explore" },
		{ key = "settings", label = "Settings", icon = "sliders" },
	}, tab
end


function Page.SetTab(key)
	if key ~= "route" and key ~= "settings" then return end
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
	if which == "settings" then tab = "settings" else tab = "route" end
	local P = UI and UI.Picker
	if P and P.ShowSection then P.ShowSection(KEY) end
	if UI and UI.ShowPicker then UI.ShowPicker() end
end
