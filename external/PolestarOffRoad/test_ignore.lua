-- Standalone test for ignored-quest meta (luajit / lua5.1).
-- Run: luajit test_ignore.lua

wipe = wipe or function(t) for k in pairs(t) do t[k] = nil end end

local path = arg and arg[0] and arg[0]:match("(.+)[/\\]") or "."
local f = assert(io.open(path .. "/Settings.lua", "r"))
local src = f:read("*a")
f:close()

local ns = {}
_G.PolestarOffRoadCharDB = nil
_G.PolestarOffRoadDB = nil
-- Compat/Codex absent → snapshot falls back to meta / "#id".
_G.Polestar = nil

local fn = assert(loadstring(src, "Settings.lua"))
fn("PolestarOffRoad", ns)

local S = ns.Settings
assert(S, "Settings missing")
S.Init()

S.IgnoreQuest(100, true, { title = "Alpha", level = 12, card = "side" })
S.IgnoreQuest(200, true, { title = "Beta", level = 20, card = "dungeon" })
S.IgnoreQuest(300, true, { title = "Gamma" }) -- untagged → side

assert(S.IsQuestIgnored(100), "100 ignored")
assert(S.CountIgnored() == 3, "count all")
assert(S.CountIgnored("side") == 2, "count side (100 + untagged 300)")
assert(S.CountIgnored("dungeon") == 1, "count dungeon")

local side = S.ListIgnoredQuests("side")
assert(#side == 2, "list side")
assert(side[1].id == 100 and side[1].title == "Alpha", "side first")
assert(side[2].id == 300 and side[2].card == "side", "untagged as side")

local dung = S.ListIgnoredQuests("dungeon")
assert(#dung == 1 and dung[1].id == 200 and dung[1].title == "Beta", "list dungeon")

local meta = S.GetIgnoredMeta(200)
assert(meta and meta.card == "dungeon" and meta.level == 20, "get meta")

-- Preserve card when re-ignore without card tag.
S.IgnoreQuest(200, true, { title = "Beta II" })
meta = S.GetIgnoredMeta(200)
assert(meta.card == "dungeon" and meta.title == "Beta II", "preserve card")

S.IgnoreQuest(100, false)
assert(not S.IsQuestIgnored(100), "cleared")
assert(S.GetIgnoredMeta(100) == nil, "meta cleared")
assert(S.CountIgnored() == 2, "count after clear")

S.ClearAllIgnored()
assert(S.CountIgnored() == 0, "wipe")
assert(#S.ListIgnoredQuests() == 0, "list empty")

print("ok ignore")
