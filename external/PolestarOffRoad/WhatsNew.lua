--[[
	What's new: Polestar Welcome.Kit hero + Off Road note list.
	Once per notes version after login; Settings / /or whatsnew reopen it.

	Per account: PolestarOffRoadDB.whatsNewSeen
	Login waits for Polestar Welcome / What's new, combat, cinematics, instances.
	A manual Show only waits out of combat.
]]

local ADDON, ns = ...

ns.WhatsNew = ns.WhatsNew or {}
local WN = ns.WhatsNew

local NOTES = {
	{
		version = "0.4.5",
		notes = {
			{
				glyph = "window",
				color = "accent",
				head = "Own window",
				text = "Off Road settings → Card placement: put Zone and Dungeon prep in a movable window (one stacked, or two). Stick with Polestar’s Lock HUD; Shift-drag still moves. Scale, width, style and combat rules are there too.",
			},
			{
				glyph = "guides",
				color = "accent",
				head = "Journey stays clickable",
				text = "In non-compact mode the cards no longer sit on top of Journey when While you’re here is hidden — they hang under Journey instead.",
			},
		},
	},
	{
		version = "0.4.0",
		notes = {
			{
				glyph = "icon-dungeon",
				color = "accent",
				head = "Dungeon prep",
				text = "Violet Off Road · Dungeon prep card on your leveling tab: accept, hand in, or start a dungeon series in this zone once you’re the right level.",
			},
			{
				glyph = "guides",
				color = "accent",
				head = "Side quests, same tab",
				text = "Integrate side quests: a blue Off Road · Zone card under your step for the whole region — never a second tab, never woven into guide steps.",
			},
			{
				glyph = "icon-talk",
				color = "accent",
				head = "Quieter, clearer",
				text = "Chat is off by default (Write to chat to enable). Map pins show quest tooltips; steps lead with Accept / Turn in / Kill.",
			},
		},
	},
}

WN.LATEST = NOTES[1].version
WN.NOTES = NOTES

local DELAY = 6
local MAX_H = 440
local NOTE_X = 28

local F
local pending -- nil | "login" | "asked"
local ready

local function accountDB()
	_G.PolestarOffRoadDB = _G.PolestarOffRoadDB or {}
	return _G.PolestarOffRoadDB
end

local function migrateSeen()
	local acc = accountDB()
	local char = _G.PolestarOffRoadCharDB
	if type(char) == "table" and char.whatsNewSeen and not acc.whatsNewSeen then
		acc.whatsNewSeen = char.whatsNewSeen
		char.whatsNewSeen = nil
	end
end

local function seen()
	migrateSeen()
	return accountDB().whatsNewSeen == WN.LATEST
end

local function markSeen()
	accountDB().whatsNewSeen = WN.LATEST
	local char = _G.PolestarOffRoadCharDB
	if type(char) == "table" then char.whatsNewSeen = nil end
end

local function kit()
	local Wel = Polestar and Polestar.UI and Polestar.UI.Welcome
	return Wel and Wel.Kit
end

local function W()
	return Polestar.Widgets
end

local function Theme()
	return Polestar.Theme
end

local function Anim()
	return Polestar.Anim
end

local function inCombat()
	local Compat = Polestar.Compat
	return Compat and Compat.InCombat and Compat.InCombat() or false
end

local function inInstance()
	local Compat = Polestar.Compat
	return Compat and Compat.IsInInstance and Compat.IsInInstance() or false
end

local function inCinematic()
	return (InCinematic and InCinematic()) or (IsInCinematicScene and IsInCinematicScene()) or false
end

local function welcomeBusy()
	local Wel = Polestar.UI and Polestar.UI.Welcome
	return Wel and Wel.Busy and Wel.Busy() or false
end

local function polestarWhatsNewUp()
	local PWN = Polestar.UI and Polestar.UI.WhatsNew
	return PWN and PWN.IsShown and PWN.IsShown() or false
end

local function close()
	if F then F:Hide() end
end

local function ensureNote(p, i, glyph, color, head)
	local n = p.Notes[i]
	if n then return n end
	local widgets = W()
	n = {}
	n.Rule = widgets.Divider(p)
	n.Glyph = widgets.Tex(p, "ARTWORK", glyph, color)
	n.Glyph:SetSize(14, 14)
	n.Head = widgets.Text(p, "heading", "text")
	n.Head:SetText(head)
	n.Text = widgets.Text(p, "note", "textMuted")
	n.Text:SetWordWrap(true)
	n.Text:SetJustifyV("TOP")
	n.Text:SetSpacing(3)
	p.Notes[i] = n
	return n
end

local function layNote(p, n, y, contentW)
	n.Rule:ClearAllPoints()
	n.Rule:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -y)
	n.Rule:SetPoint("TOPRIGHT", p, "TOPRIGHT", 0, -y)
	n.Rule:Show()
	local top = y + 10
	n.Glyph:ClearAllPoints()
	n.Glyph:SetPoint("TOPLEFT", p, "TOPLEFT", 0, -(top + 2))
	n.Glyph:Show()
	n.Head:ClearAllPoints()
	n.Head:SetPoint("TOPLEFT", p, "TOPLEFT", NOTE_X, -top)
	n.Head:SetWidth(contentW - NOTE_X)
	n.Head:Show()
	local headH = n.Head:GetStringHeight() or 14
	n.Text:ClearAllPoints()
	n.Text:SetPoint("TOPLEFT", p, "TOPLEFT", NOTE_X, -(top + headH + 3))
	n.Text:SetWidth(contentW - NOTE_X)
	n.Text:Show()
	local textH = n.Text:GetStringHeight() or 28
	return top + headH + 3 + textH + 10
end

local function hideNote(n)
	if not n then return end
	if n.Rule then n.Rule:Hide() end
	if n.Glyph then n.Glyph:Hide() end
	if n.Head then n.Head:Hide() end
	if n.Text then n.Text:Hide() end
end

local function build()
	if F then return end
	local K = kit()
	local widgets = W()
	local theme = Theme()
	local anim = Anim()
	assert(K and widgets and theme and anim and Polestar.DragWindow and Polestar.CloseOnEscape
		and Polestar.UIParent, "Off Road What's new needs Polestar UI")

	F = CreateFrame("Frame", "PolestarOffRoadWhatsNew", Polestar.UIParent)
	F:SetFrameStrata("DIALOG")
	F:SetToplevel(true)
	F:SetClampedToScreen(true)
	F:EnableMouse(true)
	F:SetMovable(true)
	F:SetWidth(K.WIDTH)
	F:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
	F:Hide()
	theme.Skin(F, "window")

	local function drag(frame)
		Polestar.DragWindow(frame, F)
	end
	drag(F)

	local h = CreateFrame("Frame", nil, F)
	h:SetWidth(K.INNER)
	anim.Anchor(h, "TOPLEFT", F, "TOPLEFT", 1, -1)
	if h.SetClipsChildren then h:SetClipsChildren(true) end
	drag(h)
	h.Sky = CreateFrame("Frame", nil, h)
	h.Sky:SetAllPoints(h)
	h.Night = K.night(h, h.Sky, 160, { haze = 0.8, band = 0.6, bottom = "bg" })
	K.dipper(h.Sky, 400, 52, 0.62, -8)
	K.emblem(h.Sky, 40, K.SIDE_X, K.SIDE_Y, 120, 44)
	h.Title = K.para(h.Sky, "hero", "text", K.CHERO_TEXT_W, 2)
	h.Sub = K.para(h.Sky, "body", "textDim", K.CHERO_TEXT_W, 3)
	F.Hero = h

	local sf = widgets.Scroll(F)
	F.Scroll = sf
	local p = sf.Child
	p:SetWidth(K.CW)
	F.Body = p
	p.Notes = {}

	F.Close = widgets.IconButton(F, "close", 28, "Close", close, 12)
	F.Close:SetPoint("TOPRIGHT", F, "TOPRIGHT", -12, -12)
	F.Close:SetFrameLevel(F:GetFrameLevel() + 40)
	widgets.FrameClose(F, F.Close)

	local foot = CreateFrame("Frame", nil, F)
	foot:SetPoint("BOTTOMLEFT", F, "BOTTOMLEFT", 1, 1)
	foot:SetPoint("BOTTOMRIGHT", F, "BOTTOMRIGHT", -1, 1)
	foot:SetHeight(K.FOOT_H)
	foot:SetFrameLevel(F:GetFrameLevel() + 30)
	widgets.Fill(foot, "footer")
	local rule = widgets.Divider(foot)
	rule:SetPoint("TOPLEFT", foot, "TOPLEFT", 0, 0)
	rule:SetPoint("TOPRIGHT", foot, "TOPRIGHT", 0, 0)
	F.Foot = foot

	F.Brand = widgets.Text(foot, "note", "textMuted")
	F.Brand:SetPoint("LEFT", foot, "LEFT", K.FOOT_PAD, 0)
	F.Brand:SetText("Polestar Off Road")

	F.GotIt = widgets.Button(foot, "Got it", close, { primary = true })
	F.GotIt:SetPoint("RIGHT", foot, "RIGHT", -K.FOOT_PAD, 0)

	F.OpenSettings = widgets.Button(foot, "Open settings", function()
		close()
		if ns.Page and ns.Page.Show then ns.Page.Show("settings") end
	end)
	F.OpenSettings:SetPoint("RIGHT", F.GotIt, "LEFT", -8, 0)

	if widgets.Rim then F.Rim = widgets.Rim(F) end

	-- Offset-only enter: don't alpha the window to 0 (a stalled tween = blank hole).
	F:SetScript("OnShow", function(self)
		self:SetAlpha(1)
		h:SetAlpha(1)
		anim.Anchor(h, "TOPLEFT", F, "TOPLEFT", 1, -1)
		anim.To(h, "offset", -8, 0, anim.BASE, "out")
	end)

	Polestar.CloseOnEscape("PolestarOffRoadWhatsNew")
end

local function render()
	local K = kit()
	local widgets = W()
	build()
	local entry = NOTES[1]
	local h, p = F.Hero, F.Body
	local contentW = K.CW

	h.Title:SetText(("What's new in Off Road %s"):format(entry.version))
	K.place(h.Title, K.EDGE, 36)
	h.Sub:SetText("Companion for Polestar — side quests & dungeon prep on your leveling tab.")
	local titleH = h.Title:GetStringHeight() or 22
	K.place(h.Sub, K.EDGE, 36 + titleH + 8)
	local subH = h.Sub:GetStringHeight() or 16
	local heroH = math.max(120, 36 + titleH + 8 + subH + 24)
	h:SetHeight(heroH)

	for _, n in pairs(p.Notes) do hideNote(n) end

	local y = 0
	for i, note in ipairs(entry.notes) do
		local n = ensureNote(p, i, note.glyph, note.color, note.head)
		if n.Glyph and note.glyph then
			n.Glyph:SetTexture(Theme().Media(note.glyph))
			W().Color(n.Glyph, note.color)
		end
		n.Head:SetText(note.head)
		n.Text:SetText(note.text)
		y = layNote(p, n, y, contentW)
	end

	local bodyH = math.max(40, y - 4)
	local fixed = 1 + heroH + K.BOTTOM + K.FOOT_H + 1
	local viewH = math.min(bodyH, math.max(80, MAX_H - fixed))
	local sf = F.Scroll
	sf:ClearAllPoints()
	sf:SetPoint("TOPLEFT", F, "TOPLEFT", 1 + K.EDGE, -(1 + heroH))
	sf:SetPoint("TOPRIGHT", F, "TOPRIGHT", -1, -(1 + heroH))
	sf:SetHeight(viewH)
	p:SetWidth(contentW)
	widgets.SetScrollContent(sf, bodyH, viewH)
	if widgets.ScrollTo then widgets.ScrollTo(sf, 0) end
	F:SetHeight(math.ceil(fixed + viewH))
	if F.Rim and widgets.LayoutRim then widgets.LayoutRim(F) end
end

local try -- forward

-- Login waits for Polestar chrome; a manual Show only waits for combat.
local function open(why)
	if inCombat() or inCinematic() then
		pending = pending == "asked" and "asked" or why
		return
	end
	if why == "login" then
		if inInstance() or welcomeBusy() or polestarWhatsNewUp() or not kit() then
			pending = "login"
			return
		end
	end
	pending = nil
	markSeen()
	render()
	F:SetAlpha(1)
	F:Show()
	F:Raise()
end

function try()
	if pending == "asked" or (pending == "login" and not seen()) then
		open(pending)
	end
end

function WN.Show()
	open("asked")
end

function WN.Hide()
	pending = nil
	close()
end

function WN.IsShown()
	return F ~= nil and F:IsShown()
end

function WN.MaybeShowLogin()
	if seen() then return end
	pending = "login"
	ns.After(DELAY, try)
end

function WN.OnReady()
	if ready then return end
	ready = true
	migrateSeen()

	local f = CreateFrame("Frame")
	f:RegisterEvent("PLAYER_REGEN_ENABLED")
	f:RegisterEvent("PLAYER_ENTERING_WORLD")
	f:RegisterEvent("CINEMATIC_STOP")
	f:SetScript("OnEvent", function(_, event)
		if not pending then return end
		if event == "PLAYER_ENTERING_WORLD" or event == "CINEMATIC_STOP" then
			ns.After(DELAY, try)
		else
			try()
		end
	end)

	Polestar.On("WHATSNEW_CLOSED", function()
		if pending then ns.After(0.5, try) end
	end)
	Polestar.On("WELCOME_CLOSED", function()
		if pending then ns.After(0.5, try) end
	end)

	Theme().OnChanged(function()
		if F and F:IsShown() then render() end
	end)
end
