--[[
	Spawn clustering into blobs / candidates.
	Derived from Pretty Wide Quest Log Routes-Blobs.lua (MIT).
]]

local ADDON, ns = ...

local CLUSTER_RADIUS = 180
local MAX_CANDIDATES = 6
local SPARSE_PENALTY = 300
local MIN_STOP_RADIUS = 30
local NAME_LIMIT = 4

ns.Blobs = ns.Blobs or {}
local Blobs = ns.Blobs

local function ByCountThenPosition(a, b)
	if a.count ~= b.count then return a.count > b.count end
	if a.x ~= b.x then return a.x < b.x end
	return a.y < b.y
end

function Blobs.NewPoints()
	return { x = {}, y = {}, name = {}, count = 0 }
end

function Blobs.AddPoint(points, x, y, name)
	local n = points.count + 1
	points.count = n
	points.x[n], points.y[n], points.name[n] = x, y, name or false
end

function Blobs.Cluster(points, yield)
	yield = yield or function() end
	local xs, ys, names = points.x, points.y, points.name
	local cellOf, cellIndex = {}, {}
	local sumX, sumY, counts = {}, {}, {}
	local cellCount = 0
	for i = 1, points.count do
		local key = math.floor(xs[i] / CLUSTER_RADIUS) * 65536 + math.floor(ys[i] / CLUSTER_RADIUS)
		local cell = cellIndex[key]
		if not cell then
			cellCount = cellCount + 1
			cell = cellCount
			cellIndex[key] = cell
			sumX[cell], sumY[cell], counts[cell] = 0, 0, 0
		end
		cellOf[i] = cell
		sumX[cell] = sumX[cell] + xs[i]
		sumY[cell] = sumY[cell] + ys[i]
		counts[cell] = counts[cell] + 1
	end

	local order, middleX, middleY = {}, {}, {}
	for cell = 1, cellCount do
		order[cell] = cell
		middleX[cell] = sumX[cell] / counts[cell]
		middleY[cell] = sumY[cell] / counts[cell]
	end
	table.sort(order, function(a, b)
		if counts[a] ~= counts[b] then return counts[a] > counts[b] end
		if middleX[a] ~= middleX[b] then return middleX[a] < middleX[b] end
		return middleY[a] < middleY[b]
	end)

	local blobs, blobOf = {}, {}
	local reach = CLUSTER_RADIUS * CLUSTER_RADIUS
	for i, seed in ipairs(order) do
		if not blobOf[seed] then
			local blob = { x = 0, y = 0, count = 0, radius = 0, names = {} }
			blobs[#blobs + 1] = blob
			blobOf[seed] = blob
			local blobSumX, blobSumY, blobCount = sumX[seed], sumY[seed], counts[seed]
			for j = i + 1, cellCount do
				local other = order[j]
				if not blobOf[other] then
					local dx = middleX[other] - blobSumX / blobCount
					local dy = middleY[other] - blobSumY / blobCount
					if dx * dx + dy * dy <= reach then
						blobOf[other] = blob
						blobSumX = blobSumX + sumX[other]
						blobSumY = blobSumY + sumY[other]
						blobCount = blobCount + counts[other]
					end
				end
			end
			blob.x, blob.y, blob.count = blobSumX / blobCount, blobSumY / blobCount, blobCount
			yield()
		end
	end

	for i = 1, points.count do
		local blob = blobOf[cellOf[i]]
		local dx, dy = xs[i] - blob.x, ys[i] - blob.y
		local distance = dx * dx + dy * dy
		if distance > blob.radius then blob.radius = distance end
		local name = names[i]
		if name and #blob.names < NAME_LIMIT then
			local found = false
			for _, n in ipairs(blob.names) do
				if n == name then found = true; break end
			end
			if not found then blob.names[#blob.names + 1] = name end
		end
	end
	for _, blob in ipairs(blobs) do
		blob.radius = math.max(MIN_STOP_RADIUS, math.sqrt(blob.radius))
		table.sort(blob.names)
	end
	table.sort(blobs, ByCountThenPosition)
	return blobs
end

function Blobs.Candidates(blobs, start, penalize)
	local candidates = {}
	for i = 1, math.min(MAX_CANDIDATES, #blobs) do
		candidates[i] = {
			x = blobs[i].x,
			y = blobs[i].y,
			radius = blobs[i].radius,
			count = blobs[i].count,
			names = blobs[i].names,
			penalty = 0,
			map = blobs[i].map,
			f = blobs[i].f,
			mx = blobs[i].mx,
			my = blobs[i].my,
			continent = blobs[i].continent,
			wx = blobs[i].x,
			wy = blobs[i].y,
		}
	end
	local nearest, nearestDistance
	for _, blob in ipairs(blobs) do
		local dx, dy = blob.x - start.x, blob.y - start.y
		local distance = dx * dx + dy * dy
		if not nearestDistance or distance < nearestDistance then
			nearest, nearestDistance = blob, distance
		end
	end
	if nearest then
		local already = false
		for _, c in ipairs(candidates) do
			if c.x == nearest.x and c.y == nearest.y then already = true; break end
		end
		local entry = {
			x = nearest.x, y = nearest.y, radius = nearest.radius,
			count = nearest.count, names = nearest.names, penalty = 0,
			map = nearest.map, f = nearest.f, mx = nearest.mx, my = nearest.my,
			continent = nearest.continent, wx = nearest.x, wy = nearest.y,
		}
		if not already and #candidates > 0 then
			candidates[#candidates] = entry
		elseif not already then
			candidates[1] = entry
		end
	end
	local densest = blobs[1] and blobs[1].count or 1
	for _, candidate in ipairs(candidates) do
		candidate.penalty = penalize and SPARSE_PENALTY * (1 - candidate.count / densest) or 0
	end
	return candidates
end

Blobs.MIN_STOP_RADIUS = MIN_STOP_RADIUS
