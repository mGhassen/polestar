--[[
	Floating host(s) for Off Road · Zone and Dungeon prep when
	cardPlacement == "window". Same idea as the party panel: CompactFrame-
	style drag, position in Off Road settings, stick via Polestar's HUD lock
	(Shift-drag still moves). One stacked window or two separate ones.
]]

local ADDON, ns = ...

ns.CardWindow = ns.CardWindow or {}
local CW = ns.CardWindow

local PAD = 8
local FADED = 0.35
local hosts = {} -- key -> frame

local function S(key)
	return ns.Settings and ns.Settings.Get(key)
end

function CW.Floating()
	return S("cardPlacement") == "window"
end

local function guideShown()
	local P = Polestar
	if P and P.GuideShown then return P.GuideShown() and true or false end
	local G = P and P.UI and P.UI.GuideFrame
	local F = G and G.Frame and G.Frame()
	return F and F:IsShown() and true or false
end

local function inCombat()
	local C = Polestar and Polestar.Compat
	if C and C.InCombat then return C.InCombat() and true or false end
	return InCombatLockdown and InCombatLockdown() and true or false
end

local function inInstance()
	local C = Polestar and Polestar.Compat
	return C and C.IsInInstance and C.IsInInstance() and true or false
end

-- -> true | "fade" | false
local function allowed()
	if not CW.Floating() then return false end
	if S("windowWithGuide") and not guideShown() then return false end
	if S("windowInstance") == "hide" and inInstance() then return false end
	local rule = S("windowCombat") or "guide"
	if inCombat() then
		if rule == "hide" then return false end
		if rule == "guide" then
			local hide = Polestar and Polestar.Get and Polestar.Get("ui.combat") == "hide"
			if hide then return false end
		end
		if rule == "fade" or (rule == "guide" and Polestar and Polestar.Get and Polestar.Get("ui.combat") == "fade") then
			return "fade"
		end
	end
	return true
end

local function num(key, lo, hi, fallback)
	local v = tonumber(S(key)) or fallback or lo
	if v < lo then v = lo end
	if v > hi then v = hi end
	return v
end

local function place(f, posKey, defaultPoint, dx, dy)
	f:ClearAllPoints()
	local p = S(posKey)
	if type(p) == "table" and type(p[1]) == "string" then
		f:SetPoint(p[1], UIParent, p[1], p[2] or 0, p[3] or 0)
	else
		f:SetPoint(defaultPoint, UIParent, defaultPoint, dx, dy)
	end
end

local function applyLook(f)
	local Theme = Polestar and Polestar.Theme
	local TS = Polestar and Polestar.UI and Polestar.UI.Toasts
	local style = S("windowStyle") or "theme"
	local clear = style == "transparent" or nil
	f.psClear, f.psSolid = clear, style == "solid" or nil
	f.psBare = clear or nil
	f:SetScale(num("windowScale", 0.5, 2, 1))
	local width = math.floor(num("windowWidth", 180, 480, 280) + 0.5)
	f.psWidth = width
	f:SetWidth(width)
	local a = num("windowAlpha", 0.15, 1, 1)
	if allowed() == "fade" then a = a * FADED end
	f:SetAlpha(a)
	if TS and TS.PaintGround then
		TS.PaintGround(f, function(prop)
			if prop == "bgAlpha" then return S("windowBgAlpha") end
			if prop == "bg" or prop == "border" then return false end
			if prop == "borderSize" then return 0 end
			return nil
		end)
	elseif Theme and Theme.Repaint then
		Theme.Repaint(f)
	end
	local outline = (clear or S("windowOutline")) and true or false
	f.psOutline = outline
	local tk = num("windowTitleSize", 0.6, 2, 1)
	local bk = num("windowBodySize", 0.6, 2, 1)
	if Theme and Theme.SetFontScale then
		for _, fs in ipairs(f.psTitles or {}) do
			Theme.SetFontScale(fs, tk)
			if Theme.SetOutline then Theme.SetOutline(fs, outline) end
		end
		for _, fs in ipairs(f.psBodies or {}) do
			Theme.SetFontScale(fs, bk)
			if Theme.SetOutline then Theme.SetOutline(fs, outline) end
		end
	end
	return width
end

local function closeHost(key)
	if key == "combined" then
		ns.Settings.Set("cardWindowOpen", false)
	elseif key == "side" then
		ns.Settings.Set("cardWindowOpenSide", false)
	elseif key == "dungeon" then
		ns.Settings.Set("cardWindowOpenDungeon", false)
	end
	CW.Sync()
end

local function ensureHost(key, title, posKey, defaultPoint, dx, dy)
	local f = hosts[key]
	if f then return f end
	local Theme = Polestar and Polestar.Theme
	local W = Polestar and Polestar.Widgets
	local parent = Polestar and Polestar.UIParent or UIParent
	f = CreateFrame("Frame", "PolestarOffRoadCardWindow_" .. key, parent)
	f:SetFrameStrata("MEDIUM")
	f:SetClampedToScreen(true)
	f:SetMovable(true)
	f:EnableMouse(true)
	f.psLight = true
	f.psHostKey = key
	f.psTitles, f.psBodies = {}, {}
	if Theme and Theme.Skin then Theme.Skin(f, "window") end

	f.Title = W and W.Text(f, "small", "textMuted") or f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
	f.Title:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -6)
	f.Title:SetText(title)
	f.psTitles[1] = f.Title

	if W and W.IconButton then
		f.Close = W.IconButton(f, "close", 18, "Close", function() closeHost(key) end, 10)
	else
		f.Close = CreateFrame("Button", nil, f)
		f.Close:SetSize(18, 18)
		f.Close:SetScript("OnClick", function() closeHost(key) end)
	end
	f.Close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)

	f.Body = CreateFrame("Frame", nil, f)
	f.Body:SetPoint("TOPLEFT", f, "TOPLEFT", 0, -(PAD + 14))
	f.Body:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, -(PAD + 14))

	f.psDrag = {
		locked = function()
			return Polestar and Polestar.DragLocked and Polestar.DragLocked() or false
		end,
		onStop = function(self)
			local cx, cy = self:GetCenter()
			local ux, uy = UIParent:GetCenter()
			if not (cx and cy and ux and uy) then return end
			local s = self:GetEffectiveScale() / UIParent:GetEffectiveScale()
			ns.Settings.Set(posKey, {
				"CENTER",
				math.floor(cx * s - ux + 0.5),
				math.floor(cy * s - uy + 0.5),
			})
		end,
	}
	if Polestar and Polestar.DragWindow then
		Polestar.DragWindow(f, f, f.psDrag)
	end

	f.Place = function() place(f, posKey, defaultPoint, dx, dy) end
	f.Place()
	f:Hide()
	hosts[key] = f
	return f
end

local function hideHost(key)
	local f = hosts[key]
	if f then f:Hide() end
end

local function hideAll()
	for k in pairs(hosts) do hideHost(k) end
end

local function fill(f, ids)
	local GP = ns.GuidePanel
	if not (GP and GP.LayoutHost) then return 0 end
	local width = f.psWidth or 280
	wipe(f.psTitles)
	wipe(f.psBodies)
	f.psTitles[1] = f.Title
	local h = GP.LayoutHost(f.Body, width, ids, f)
	local total = PAD + 14 + h + PAD
	f:SetHeight(math.max(36, total))
	f.Body:SetHeight(math.max(1, h))
	return h
end

local function showHost(key, title, posKey, dx, dy, ids, openKey)
	if openKey and S(openKey) == false then
		hideHost(key)
		return
	end
	local f = ensureHost(key, title, posKey, "TOPLEFT", dx, dy)
	f.Title:SetText(title)
	local width = applyLook(f)
	local h = fill(f, ids)
	if h <= 0 then
		f:Hide()
		return
	end
	f:Show()
end

function CW.Sync()
	if not CW.Floating() then
		hideAll()
		return
	end
	local ok = allowed()
	if not ok then
		hideAll()
		return
	end

	local mode = S("cardWindows") or "one"
	if mode == "two" then
		hideHost("combined")
		showHost("side", "Off Road · Zone", "cardWindowPosSide", 40, -180, { "side" }, "cardWindowOpenSide")
		showHost("dungeon", "Off Road · Dungeon prep", "cardWindowPosDungeon", 40, -420, { "dungeon" }, "cardWindowOpenDungeon")
	else
		hideHost("side")
		hideHost("dungeon")
		showHost("combined", "Off Road", "cardWindowPos", 40, -180, { "side", "dungeon" }, "cardWindowOpen")
	end
end

function CW.Hide()
	hideAll()
end

function CW.Reopen()
	if not CW.Floating() then return end
	local mode = S("cardWindows") or "one"
	if mode == "two" then
		ns.Settings.Set("cardWindowOpenSide", true)
		ns.Settings.Set("cardWindowOpenDungeon", true)
	else
		ns.Settings.Set("cardWindowOpen", true)
	end
	CW.Sync()
end

local WINDOW_KEYS = {
	cardPlacement = true,
	cardWindows = true,
	cardWindowOpen = true,
	cardWindowOpenSide = true,
	cardWindowOpenDungeon = true,
	cardHeight = true,
	cardFoldedSide = true,
	cardFoldedDungeon = true,
	windowScale = true,
	windowWidth = true,
	windowAlpha = true,
	windowBgAlpha = true,
	windowOutline = true,
	windowStyle = true,
	windowTitleSize = true,
	windowBodySize = true,
	windowWithGuide = true,
	windowCombat = true,
	windowInstance = true,
}

if ns.Settings and ns.Settings.OnChange then
	ns.Settings.OnChange(function(key)
		if key == "cardPlacement" and S("cardPlacement") == "window" then
			if S("cardWindowOpen") == false then ns.Settings.Set("cardWindowOpen", true) end
			if S("cardWindowOpenSide") == false then ns.Settings.Set("cardWindowOpenSide", true) end
			if S("cardWindowOpenDungeon") == false then ns.Settings.Set("cardWindowOpenDungeon", true) end
		end
		if WINDOW_KEYS[key] then
			ns.After(0, function()
				CW.Sync()
				-- Guide layout only when placement changes (avoid Sync↔Refresh loops).
				if key == "cardPlacement" or key == "cardWindows" then
					if ns.GuidePanel and ns.GuidePanel.Refresh then ns.GuidePanel.Refresh() end
				end
			end)
		end
	end)
end

local boot = CreateFrame("Frame")
boot:RegisterEvent("PLAYER_REGEN_DISABLED")
boot:RegisterEvent("PLAYER_REGEN_ENABLED")
boot:RegisterEvent("PLAYER_ENTERING_WORLD")
boot:SetScript("OnEvent", function()
	ns.After(0, CW.Sync)
end)

if Polestar and Polestar.On then
	Polestar.On("GUIDE_SHOWN", function() ns.After(0, CW.Sync) end)
	Polestar.On("GUIDE_CHANGED", function() ns.After(0, CW.Sync) end)
end

ns.After(0.5, CW.Sync)
ns.After(2, CW.Sync)
