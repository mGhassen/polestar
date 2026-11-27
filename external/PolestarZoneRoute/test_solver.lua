-- Standalone smoke test for Solver + Blobs (luajit / lua5.1).
-- Run: luajit test_solver.lua

wipe = wipe or function(t) for k in pairs(t) do t[k] = nil end end

local ns = {}
package.loaders = package.loaders or package.searchers
dofile = dofile

-- Minimal addon env
local function loadmod(name, chunk)
	local fn = assert(loadfile(name))
	setfenv(fn, setmetatable({ wipe = wipe }, { __index = _G }))
	fn("PolestarZoneRoute", ns)
end

-- Core pieces without WoW
ns.Blobs = nil
ns.Solver = nil

do
	local path = arg and arg[0] and arg[0]:match("(.+)[/\\]") or "."
	local function read(file)
		local f = assert(io.open(path .. "/" .. file, "r"))
		local src = f:read("*a")
		f:close()
		-- Strip "local ADDON, ns = ..." and inject ns
		src = src:gsub("local ADDON, ns = %.%.%.", "local ADDON, ns = 'PolestarZoneRoute', select(1, ...)")
		local fn, err = loadstring(src, file)
		if not fn then error(err) end
		fn(ns)
	end
	-- Blobs and Solver expect `local ADDON, ns = ...`
	local function run(file)
		local f = assert(io.open(path .. "/" .. file, "r"))
		local src = f:read("*a")
		f:close()
		local fn = assert(loadstring(src, file))
		fn("PolestarZoneRoute", ns)
	end
	run("Blobs.lua")
	run("Solver.lua")
end

local start = { x = 0, y = 0 }
local a = { key = "1:o1", candidates = { { x = 100, y = 0, penalty = 0 }, { x = 120, y = 0, penalty = 50 } }, requires = {} }
local b = { key = "1:o2", candidates = { { x = 200, y = 0, penalty = 0 } }, requires = {} }
local t = { key = "1:turnIn", candidates = { { x = 50, y = 0, penalty = 0 } }, requires = { a, b } }

local route, cost = ns.Solver.Solve(start, { t, b, a })
assert(route and #route == 3, "expected 3 stops")
assert(route[1] == a or route[1] == b, "objectives before turn-in")
assert(route[3] == t, "turn-in last")
local pos = {}
for i, n in ipairs(route) do pos[n] = i end
assert(pos[a] < pos[t] and pos[b] < pos[t], "precedence")

local route2 = ns.Solver.Solve(start, { t, b, a })
for i = 1, 3 do
	assert(route[i].key == route2[i].key, "deterministic order")
end

local pts = ns.Blobs.NewPoints()
for i = 1, 20 do
	ns.Blobs.AddPoint(pts, 10 + (i % 3), 10 + (i % 2), "mob")
end
local blobs = ns.Blobs.Cluster(pts)
assert(#blobs >= 1, "blobs")
local cands = ns.Blobs.Candidates(blobs, start, true)
assert(#cands >= 1 and #cands <= 6, "candidates")

print("ok", "cost=" .. string.format("%.1f", cost), "stops=" .. #route, "blobs=" .. #blobs)
