local ADDON, ns = ...
_G.PolestarOffRoad = ns

ns.ADDON = ADDON
ns.PACK_ID = "off-road"
ns.GUIDE_ID = "off-road/current"
ns.VERSION = "0.3.6"

function ns.Print(msg)
	-- Quiet until SavedVariables exist and writeToChat is on (default off).
	if type(_G.PolestarOffRoadCharDB) ~= "table" then return end
	local S = ns.Settings
	if not (S and S.Get and S.Get("writeToChat")) then return end
	local text = "|cff7ec8e3Off Road|r: " .. tostring(msg)
	if DEFAULT_CHAT_FRAME then
		DEFAULT_CHAT_FRAME:AddMessage(text)
	end
end

function ns.After(seconds, fn)
	if C_Timer and C_Timer.After then
		C_Timer.After(seconds, fn)
	else
		fn()
	end
end
