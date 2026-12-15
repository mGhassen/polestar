-- Standalone test for ns.RelatedMaps + ns.PlayerRegion (luajit / lua5.1).
-- Run: luajit test_related_maps.lua

local KALIMDOR, DARKSHORE, TELDRASSIL, DESOLACE, AUBERDINE = 1414, 1439, 1438, 1443, 14391
local CAVE = 14392 -- micro under Darkshore

local maps = {
	[KALIMDOR] = { mapID = KALIMDOR, name = "Kalimdor", mapType = 2, parentMapID = 947 },
	[DARKSHORE] = { mapID = DARKSHORE, name = "Darkshore", mapType = 3, parentMapID = KALIMDOR },
	[TELDRASSIL] = { mapID = TELDRASSIL, name = "Teldrassil", mapType = 3, parentMapID = KALIMDOR },
	[DESOLACE] = { mapID = DESOLACE, name = "Desolace", mapType = 3, parentMapID = KALIMDOR },
	[AUBERDINE] = { mapID = AUBERDINE, name = "Auberdine", mapType = 5, parentMapID = DARKSHORE },
	[CAVE] = { mapID = CAVE, name = "Cliffspring Falls Cave", mapType = 5, parentMapID = DARKSHORE },
	[947] = { mapID = 947, name = "Azeroth", mapType = 1, parentMapID = 0 },
}

-- Continent hit-test: only some positions resolve to a zone (caves often miss).
local atPos = {
	[KALIMDOR] = {
		-- 40,50 → Darkshore; elsewhere nil (indoor cave)
		["40.0,50.0"] = maps[DARKSHORE],
	},
}

local function key(x, y)
	return string.format("%.1f,%.1f", x * 100, y * 100)
end

_G.C_Map = {
	GetMapInfo = function(id) return maps[id] end,
	GetMapInfoAtPosition = function(map, x, y)
		local row = atPos[map]
		return row and row[key(x, y)] or nil
	end,
}

_G.Polestar = {
	Compat = {
		IsWideMap = function(id)
			local info = maps[id]
			return info and info.mapType and info.mapType < 3
		end,
	},
	PlayerPoint = function()
		return _G.__playerPoint
	end,
}

local ns = {}
do
	local path = arg and arg[0] and arg[0]:match("(.+)[/\\]") or "."
	local f = assert(io.open(path .. "/Core.lua", "r"))
	local src = f:read("*a")
	f:close()
	local fn = assert(loadstring(src, "Core.lua"))
	fn("PolestarOffRoad", ns)
end

local function assertEq(a, b, msg)
	if a ~= b then error(msg .. ": got " .. tostring(a) .. " want " .. tostring(b), 2) end
end

assertEq(ns.RelatedMaps(DARKSHORE, DARKSHORE), true, "same zone")
assertEq(ns.RelatedMaps(AUBERDINE, DARKSHORE), true, "subzone under zone")
assertEq(ns.RelatedMaps(DARKSHORE, AUBERDINE), true, "zone over subzone")
assertEq(ns.RelatedMaps(DESOLACE, DARKSHORE), false, "sibling zones")
assertEq(ns.RelatedMaps(DESOLACE, TELDRASSIL), false, "sibling zones 2")
assertEq(ns.RelatedMaps(KALIMDOR, DARKSHORE), false, "continent giver vs zone")
assertEq(ns.RelatedMaps(DARKSHORE, KALIMDOR), false, "zone vs continent")
assertEq(ns.RelatedMaps(KALIMDOR, KALIMDOR), false, "continent vs itself")
assertEq(ns.RelatedMaps(nil, DARKSHORE), false, "nil map")
assertEq(ns.RelatedMaps(DESOLACE, nil), false, "nil zone")

-- PlayerRegion: standing in Darkshore
_G.__playerPoint = { map = DARKSHORE, x = 40, y = 50 }
assertEq(ns.PlayerRegion(), DARKSHORE, "in Darkshore")

-- Cave micro-map → containing zone
_G.__playerPoint = { map = CAVE, x = 50, y = 50 }
assertEq(ns.PlayerRegion(), DARKSHORE, "cave micro → Darkshore")

-- Continent with hit → zone under player
_G.__playerPoint = { map = KALIMDOR, x = 40, y = 50 }
assertEq(ns.PlayerRegion(), DARKSHORE, "continent hit → Darkshore")

-- Continent miss (indoor cave): keep last region
_G.__playerPoint = { map = DARKSHORE, x = 10, y = 10 }
assertEq(ns.PlayerRegion(), DARKSHORE, "seed last region")
_G.__playerPoint = { map = KALIMDOR, x = 12, y = 34 }
assertEq(ns.PlayerRegion(), DARKSHORE, "cave on continent keeps Darkshore")

print("ok related_maps")
