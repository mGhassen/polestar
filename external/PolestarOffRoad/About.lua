--[[
	Off Road hub "About" page — how it works, what you gain, when to use it.
	Same shape as Free mode's About: lead, four numbered beats, then two
	simple sections. No FreeMode Hero kit (Off Road stays self-contained).
]]

local ADDON, ns = ...

ns.About = ns.About or {}
local A = ns.About

local PAD = 24
local GAP = 16
local BEAT_H = 118

local W = Polestar and Polestar.Widgets
local Theme = Polestar and Polestar.Theme

local hub, root, scroll, body
local parts = {}
local built

local BEATS = {
	{
		icon = "icon-accept",
		title = "See what's left",
		text = "Side quests you hold, and dungeon pickups in this zone, that sit off your leveling guide.",
	},
	{
		icon = "icon-explore",
		title = "Off Road plans a route",
		text = "Accepts, objectives, and hand-ins ordered for a short walk — replan any time.",
	},
	{
		icon = "icon-goto",
		title = "Start the guide",
		text = "One click: Polestar's arrow follows that route, same as any other guide.",
	},
	{
		icon = "guides",
		title = "Stay on the leveling tab",
		text = "Blue and violet cards under your step so you don't miss them while you level.",
	},
}

local GAIN = {
	{
		icon = "icon-level",
		title = "More XP and loot",
		text = "Side quests and their rewards, without leaving the zone you're in.",
	},
	{
		icon = "icon-turnin",
		title = "A cleaner log",
		text = "Finished quests become stops: you hand them in as you pass.",
	},
	{
		icon = "icon-dungeon",
		title = "Dungeon prep ready",
		text = "Pickups and hand-ins for the instance, when you're the right level.",
	},
}

local WHEN = {
	{
		icon = "guides",
		title = "Off your guide's path",
		text = "Quests your leveling guide skips, or a zone it races through.",
	},
	{
		icon = "icon-dungeon",
		title = "Before a dungeon",
		text = "Grab the series in town, then walk in prepared.",
	},
	{
		icon = "icon-explore",
		title = "Cleaning up a zone",
		text = "Empty the log and bank the XP before you move on.",
	},
}

local function mainWidth()
	local SH = W and W.SHELL
	local sidebar = (hub and hub.psSidebar) or (SH and SH.sidebar) or 0
	local rail = (hub and hub.psRail) or 0
	local w = hub and (hub:GetWidth() - rail - sidebar - 2) or 0
	if w <= 0 then w = 878 end
	return w
end

local function at(f, x, y)
	f:ClearAllPoints()
	f:SetPoint("TOPLEFT", body, "TOPLEFT", x, -y)
	f:Show()
end

local function colCards(list, specs, x, y, width)
	local n = #specs
	local colW = math.floor((width - GAP * (n - 1)) / n)
	local bottom = y
	for i, spec in ipairs(specs) do
		local f = list[i]
		local cx = x + (i - 1) * (colW + GAP)
		f:SetWidth(colW)
		f.Title:SetWidth(colW - 26)
		f.Text:SetWidth(colW - 26)
		at(f, cx, y)
		local h = 18 + 6 + (f.Title:GetStringHeight() or 14) + 5 + (f.Text:GetStringHeight() or 12)
		f:SetHeight(h)
		if y + h > bottom then bottom = y + h end
	end
	return bottom
end

local function build()
	if built or not W then return end
	built = true

	parts.Title = W.Text(body, "hero", "text")
	parts.Title:SetJustifyH("CENTER")
	parts.Title:SetText("How Off Road works")

	parts.Lead = W.Text(body, "note", "textDim")
	parts.Lead:SetJustifyH("CENTER")
	parts.Lead:SetWordWrap(true)
	parts.Lead:SetSpacing(3)
	parts.Lead:SetText("Side quests and dungeon prep your leveling guide skips. Off Road plans them for this zone — Polestar's arrow takes you through.")

	parts.Beats = {}
	for i, beat in ipairs(BEATS) do
		local f = CreateFrame("Frame", nil, body)
		-- Number only — no disc texture (Forever SetVertexColor is color-object-only
		-- and CreateColor/r,g,b both blew up here).
		f.Num = W.Text(f, "label", "accent")
		f.Num:SetJustifyH("CENTER")
		f.Num:SetText(tostring(i))
		f.Num:SetPoint("TOP", f, "TOP", 0, 0)
		f.Icon = W.Tex(f, "ARTWORK", beat.icon, "textDim")
		f.Icon:SetSize(16, 16)
		f.Icon:SetPoint("TOP", f.Num, "BOTTOM", 0, -8)
		f.Title = W.Text(f, "body", "text")
		f.Title:SetJustifyH("CENTER")
		f.Title:SetWordWrap(true)
		f.Title:SetPoint("TOP", f.Icon, "BOTTOM", 0, -8)
		f.Title:SetText(beat.title)
		f.Text = W.Text(f, "small", "textDim")
		f.Text:SetJustifyH("CENTER")
		f.Text:SetWordWrap(true)
		f.Text:SetSpacing(2)
		f.Text:SetText(beat.text)
		f.Text:ClearAllPoints()
		f.Text:SetPoint("TOP", f.Title, "BOTTOM", 0, -5)
		parts.Beats[i] = f
	end

	parts.GainH = W.SectionHeader(body)
	parts.Gain = {}
	for _, c in ipairs(GAIN) do
		local f = CreateFrame("Frame", nil, body)
		f.Icon = W.Tex(f, "ARTWORK", c.icon, "textDim")
		f.Icon:SetSize(16, 16)
		f.Icon:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -1)
		f.Title = W.Text(f, "body", "text")
		f.Title:SetJustifyH("LEFT")
		f.Title:SetWordWrap(true)
		f.Title:SetPoint("TOPLEFT", f, "TOPLEFT", 26, 0)
		f.Title:SetText(c.title)
		f.Text = W.Text(f, "small", "textDim")
		f.Text:SetJustifyH("LEFT")
		f.Text:SetWordWrap(true)
		f.Text:SetSpacing(2)
		f.Text:SetPoint("TOPLEFT", f.Title, "BOTTOMLEFT", 0, -5)
		f.Text:SetText(c.text)
		parts.Gain[#parts.Gain + 1] = f
	end

	parts.WhenH = W.SectionHeader(body)
	parts.When = {}
	for _, c in ipairs(WHEN) do
		local f = CreateFrame("Frame", nil, body)
		f.Icon = W.Tex(f, "ARTWORK", c.icon, "textDim")
		f.Icon:SetSize(16, 16)
		f.Icon:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -1)
		f.Title = W.Text(f, "body", "text")
		f.Title:SetJustifyH("LEFT")
		f.Title:SetWordWrap(true)
		f.Title:SetPoint("TOPLEFT", f, "TOPLEFT", 26, 0)
		f.Title:SetText(c.title)
		f.Text = W.Text(f, "small", "textDim")
		f.Text:SetJustifyH("LEFT")
		f.Text:SetWordWrap(true)
		f.Text:SetSpacing(2)
		f.Text:SetPoint("TOPLEFT", f.Title, "BOTTOMLEFT", 0, -5)
		f.Text:SetText(c.text)
		parts.When[#parts.When + 1] = f
	end

	parts.Go = W.Button(body, "Open Route", function()
		if ns.Page and ns.Page.SetTab then ns.Page.SetTab("route") end
	end, { primary = true })
end

function A.Build(parent, shell)
	if root then return root end
	if not W then return parent end
	hub = shell
	root = CreateFrame("Frame", nil, parent)
	root:SetAllPoints(parent)
	scroll = W.Scroll(root)
	scroll:SetPoint("TOPLEFT", root, "TOPLEFT", 0, 0)
	scroll:SetPoint("BOTTOMRIGHT", root, "BOTTOMRIGHT", -4, 4)
	body = scroll.Child
	build()
	return root
end

function A.Show()
	if root then root:Show() end
end

function A.Hide()
	if root then root:Hide() end
end

function A.Render()
	if not root or not W then return end
	build()
	W.ShellTitle(hub, "Off Road", string.format(
		"Side quests off your guide, planned for this zone.\nv%s · by Schmenka",
		ns.VERSION or "?"
	))

	local MW = mainWidth()
	body:SetWidth(MW)
	local contentW = MW - PAD * 2
	local x = PAD
	local y = 16
	local cx = MW / 2

	parts.Title:ClearAllPoints()
	parts.Title:SetPoint("TOP", body, "TOP", 0, -y)
	parts.Title:SetWidth(contentW)
	parts.Title:Show()
	y = y + (parts.Title:GetStringHeight() or 28) + 10

	parts.Lead:ClearAllPoints()
	parts.Lead:SetPoint("TOP", body, "TOP", 0, -y)
	parts.Lead:SetWidth(math.min(contentW, 560))
	parts.Lead:Show()
	y = y + (parts.Lead:GetStringHeight() or 36) + 28

	-- Four beats across.
	local n = #parts.Beats
	local colW = math.floor(contentW / n)
	local beatBottom = y
	for i, f in ipairs(parts.Beats) do
		local bx = x + (i - 1) * colW
		f:SetWidth(colW - 12)
		f.Title:SetWidth(colW - 20)
		f.Text:SetWidth(colW - 24)
		at(f, bx + 6, y)
		local h = 14 + 8 + 16 + 8 + (f.Title:GetStringHeight() or 14) + 5 + (f.Text:GetStringHeight() or 28)
		f:SetHeight(math.max(BEAT_H, h))
		if y + f:GetHeight() > beatBottom then beatBottom = y + f:GetHeight() end
	end
	y = beatBottom + 36

	W.SetSection(parts.GainH, "What you gain")
	parts.GainH:SetWidth(contentW)
	at(parts.GainH, x, y)
	y = y + (parts.GainH:GetHeight() or 22) + 14
	y = colCards(parts.Gain, GAIN, x, y, contentW) + 36

	W.SetSection(parts.WhenH, "When to use it")
	parts.WhenH:SetWidth(contentW)
	at(parts.WhenH, x, y)
	y = y + (parts.WhenH:GetHeight() or 22) + 14
	y = colCards(parts.When, WHEN, x, y, contentW) + 28

	parts.Go:ClearAllPoints()
	parts.Go:SetPoint("TOP", body, "TOP", 0, -y)
	parts.Go:Show()
	y = y + (parts.Go:GetHeight() or 32) + 32

	W.SetScrollContent(scroll, y)
end
