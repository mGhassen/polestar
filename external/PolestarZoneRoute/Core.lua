local ADDON, ns = ...
_G.PolestarZoneRoute = ns

ns.ADDON = ADDON
ns.PACK_ID = "zone-route"
ns.GUIDE_ID = "zone-route/current"
ns.VERSION = "0.1.0"

function ns.Print(msg)
	local text = "|cff7ec8e3Zone Route|r: " .. tostring(msg)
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
