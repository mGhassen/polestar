--[[
	Open TSP with precedence and multi-candidate nodes.
	Derived from Pretty Wide Quest Log Routes-Solver.lua (MIT). Flights and
	KeepCampsWhole omitted for Zone Route v1.
]]

local ADDON, ns = ...

local Solver = {}
ns.Solver = Solver

local EPSILON = 0.01
local MAX_SEGMENT = 3
local MAX_MOVES = 1000
local SHAKES = 32
local MIN_SHAKES = 8
local SHAKE_WORK = 1600
local THROWS = 2
local WARM_SHAKES = 16
local WARM_REACH = 150
local TRIP_NEAR = 100
local TRIP_FAR = 300
local TRIP_COST = 150

local sqrt = math.sqrt
local NONE = {}
local legs, legsFor

local function LegCost(a, b)
	local dx, dy = a.x - b.x, a.y - b.y
	local yards = sqrt(dx * dx + dy * dy)
	if yards <= TRIP_NEAR then
		return yards
	elseif yards >= TRIP_FAR then
		return yards + TRIP_COST
	end
	return yards + TRIP_COST * (yards - TRIP_NEAR) / (TRIP_FAR - TRIP_NEAR)
end

local function Distance(a, b)
	local row = legs[a]
	if row then
		local d = row[b]
		if d then return d end
	else
		row = {}
		legs[a] = row
	end
	local d = LegCost(a, b)
	row[b] = d
	return d
end

local function NoYield() end

local function Point(node)
	return node.candidates[node.choice]
end

local positionsFor = setmetatable({}, { __mode = "k" })
local MAIN_THREAD = {}

local function Positions(route)
	local thread = coroutine.running() or MAIN_THREAD
	local positions = positionsFor[thread]
	if positions then
		wipe(positions)
	else
		positions = {}
		positionsFor[thread] = positions
	end
	for i, node in ipairs(route) do
		positions[node] = i
	end
	return positions
end

function Solver.Cost(start, route)
	local cost, previous = 0, start
	for _, node in ipairs(route) do
		local point = Point(node)
		cost = cost + Distance(previous, point) + (point.penalty or 0)
		previous = point
	end
	return cost
end

local function IsReady(node, placed)
	for _, required in ipairs(node.requires or NONE) do
		if not placed[required] then return false end
	end
	return true
end

local function FirstSlot(node, positions)
	local slot = 1
	for _, required in ipairs(node.requires or NONE) do
		local position = positions[required]
		if position and position + 1 > slot then
			slot = position + 1
		end
	end
	return slot
end

local function Construct(start, nodes, yield, route, placed)
	route, placed = route or {}, placed or {}
	for _ = 1, #nodes - #route do
		local positions = Positions(route)
		local bestDelta, bestNode, bestChoice, bestSlot
		for _, node in ipairs(nodes) do
			if not placed[node] and IsReady(node, placed) then
				local firstSlot = FirstSlot(node, positions)
				for choice, candidate in ipairs(node.candidates) do
					local penalty = candidate.penalty or 0
					for slot = firstSlot, #route + 1 do
						local previous = slot == 1 and start or Point(route[slot - 1])
						local nextNode = route[slot]
						local delta = Distance(previous, candidate) + penalty
						if nextNode then
							local nextPoint = Point(nextNode)
							delta = delta + Distance(candidate, nextPoint) - Distance(previous, nextPoint)
						end
						if not bestDelta or delta < bestDelta then
							bestDelta, bestNode, bestChoice, bestSlot = delta, node, choice, slot
						end
					end
				end
			end
			yield()
		end
		if not bestNode then break end
		bestNode.choice = bestChoice
		placed[bestNode] = true
		table.insert(route, bestSlot, bestNode)
	end
	return route
end

local function LocalCost(previous, candidate, nextPoint)
	local cost = Distance(previous, candidate) + (candidate.penalty or 0)
	if nextPoint then cost = cost + Distance(candidate, nextPoint) end
	return cost
end

local function ImproveChoice(start, route, i)
	local node = route[i]
	if #node.candidates < 2 then return false end
	local previous = i == 1 and start or Point(route[i - 1])
	local nextPoint = route[i + 1] and Point(route[i + 1])
	local bestChoice, bestCost = node.choice, LocalCost(previous, Point(node), nextPoint)
	for choice, candidate in ipairs(node.candidates) do
		local cost = LocalCost(previous, candidate, nextPoint)
		if cost < bestCost - EPSILON then
			bestChoice, bestCost = choice, cost
		end
	end
	if bestChoice == node.choice then return false end
	node.choice = bestChoice
	return true
end

local function OrOptIndex(i, first, last, gap, reverse)
	if i >= first and i <= last then
		return gap + 1 + (reverse and last - i or i - first)
	end
	local length = last - first + 1
	local j = i < first and i or i - length
	return j <= gap and j or j + length
end

local function TwoOptIndex(i, first, last)
	return (i >= first and i <= last) and first + last - i or i
end

local function IsValidMove(route, positions, NewIndex, first, last, gap, reverse)
	for i, node in ipairs(route) do
		local requires = node.requires
		if requires and #requires > 0 then
			local at = NewIndex(i, first, last, gap, reverse)
			for _, required in ipairs(requires) do
				local position = positions[required]
				if position and NewIndex(position, first, last, gap, reverse) >= at then
					return false
				end
			end
		end
	end
	return true
end

local function Reversal(route, first, last)
	local added = 0
	for i = first, last - 1 do
		local a, b = Point(route[i]), Point(route[i + 1])
		added = added + Distance(b, a) - Distance(a, b)
	end
	return added
end

local function TrySegment(start, route, positions, first, last, fromGap, toGap)
	local count = #route
	local length = last - first + 1
	local restCount = count - length
	local firstPoint, lastPoint = Point(route[first]), Point(route[last])
	local previous = first == 1 and start or Point(route[first - 1])
	local following = route[last + 1] and Point(route[last + 1])

	local saving = Distance(previous, firstPoint)
	if following then
		saving = saving + Distance(lastPoint, following) - Distance(previous, following)
	end
	local reversal = length > 1 and Reversal(route, first, last) or 0
	local single = length == 1 and route[first]
	local currentPenalty = firstPoint.penalty or 0

	for gap = math.max(0, fromGap), math.min(restCount, toGap) do
		local before = gap == 0 and start or Point(route[gap < first and gap or gap + length])
		local afterNode = gap < restCount and route[gap + 1 < first and gap + 1 or gap + 1 + length]
		local after = afterNode and Point(afterNode)
		local join = after and Distance(before, after) or 0
		local forward = Distance(before, firstPoint) + (after and Distance(lastPoint, after) or 0) - join
		local backward = Distance(before, lastPoint) + (after and Distance(firstPoint, after) or 0) - join + reversal
		local reverse = backward < forward
		local cost = reverse and backward or forward
		local choice
		if single then
			for index, candidate in ipairs(single.candidates) do
				local candidateCost = Distance(before, candidate)
					+ (after and Distance(candidate, after) or 0)
					- join
					+ (candidate.penalty or 0)
					- currentPenalty
				if candidateCost < cost - EPSILON then
					cost, choice = candidateCost, index
				end
			end
		end
		local unchanged = gap == first - 1 and not reverse and not choice
		if not unchanged and cost < saving - EPSILON then
			if IsValidMove(route, positions, OrOptIndex, first, last, gap, reverse) then
				local touched = { route[first - 1], route[last + 1], afterNode }
				if gap > 0 then
					touched[#touched + 1] = route[gap < first and gap or gap + length]
				end
				local moved = {}
				for i = 1, count do
					moved[OrOptIndex(i, first, last, gap, reverse)] = route[i]
				end
				for i = first, last do
					touched[#touched + 1] = route[i]
				end
				if choice then single.choice = choice end
				return moved, touched
			end
		end
	end
	return nil
end

local function Reverse(route, first, last)
	while first < last do
		route[first], route[last] = route[last], route[first]
		first, last = first + 1, last - 1
	end
end

local function TryReverse(start, route, positions, first, last)
	local previous = first == 1 and start or Point(route[first - 1])
	local firstPoint, lastPoint = Point(route[first]), Point(route[last])
	local following = route[last + 1] and Point(route[last + 1])
	local delta = Distance(previous, lastPoint) - Distance(previous, firstPoint)
	if following then
		delta = delta + Distance(firstPoint, following) - Distance(lastPoint, following)
	end
	if delta >= -EPSILON or delta + Reversal(route, first, last) >= -EPSILON then
		return nil
	end
	if not IsValidMove(route, positions, TwoOptIndex, first, last) then
		return nil
	end
	local touched = { route[first - 1], route[first], route[last], route[last + 1] }
	Reverse(route, first, last)
	return touched
end

local function TryNode(start, route, positions, p)
	local count = #route
	if ImproveChoice(start, route, p) then
		return route, { route[p - 1], route[p], route[p + 1] }
	end
	for length = 1, math.min(MAX_SEGMENT, count - 1) do
		for side = 1, length == 1 and 1 or 2 do
			local first = side == 1 and p or p - length + 1
			local last = first + length - 1
			if first >= 1 and last <= count then
				local moved, touched = TrySegment(start, route, positions, first, last, 0, count)
				if moved then return moved, touched end
			end
		end
	end
	for length = 1, math.min(MAX_SEGMENT, count - 1) do
		for first = 1, count - length + 1 do
			local last = first + length - 1
			if p < first or p > last then
				local at = p < first and p or p - length
				local moved, touched = TrySegment(start, route, positions, first, last, at - 1, at)
				if moved then return moved, touched end
			end
		end
	end
	for first = p, p + 1 do
		for last = first + 1, count do
			local touched = TryReverse(start, route, positions, first, last)
			if touched then return route, touched end
		end
	end
	for last = p - 1, p do
		for first = 1, last - 1 do
			local touched = TryReverse(start, route, positions, first, last)
			if touched then return route, touched end
		end
	end
	return route, nil
end

local function LocalSearch(start, route, yield, active)
	local queue, queued, head, tail = {}, {}, 1, 0
	local function Activate(node)
		if node and not queued[node] then
			queued[node] = true
			tail = tail + 1
			queue[tail] = node
		end
	end
	for _, node in ipairs(route) do
		if not active or active[node] then Activate(node) end
	end
	local positions, moves = Positions(route), 0
	while head <= tail and moves < MAX_MOVES do
		local node = queue[head]
		queue[head], queued[node], head = nil, nil, head + 1
		local moved, touched = TryNode(start, route, positions, positions[node])
		if touched then
			moves = moves + 1
			route = moved
			positions = Positions(route)
			Activate(node)
			for _, other in pairs(touched) do Activate(other) end
		end
		yield()
	end
	return route
end

local function SaveChoices(route)
	local choices = {}
	for i, node in ipairs(route) do choices[i] = node.choice end
	return choices
end

local function RestoreChoices(route, choices)
	for i, node in ipairs(route) do node.choice = choices[i] end
end

local function Copy(route)
	local copy = {}
	for i, node in ipairs(route) do copy[i] = node end
	return copy
end

local function Shake(start, route, yield, most)
	local count = #route
	if count < 3 or most == 0 then return route end

	local seed = 20261105
	local function Random(n)
		seed = (seed * 1103515245 + 12345) % 2147483648
		return math.floor(seed / 65536) % n + 1
	end

	local dependents = {}
	for _, node in ipairs(route) do
		for _, required in ipairs(node.requires or NONE) do
			dependents[required] = dependents[required] or {}
			table.insert(dependents[required], node)
		end
	end

	local shakes = math.min(most or SHAKES, SHAKES, math.max(MIN_SHAKES, math.floor(SHAKE_WORK / count)))
	local best, bestCost, bestChoices = route, Solver.Cost(start, route), SaveChoices(route)
	for _ = 1, shakes do
		local trial = Copy(best)
		RestoreChoices(trial, bestChoices)
		local thrown = {}
		for _ = 1, THROWS do
			local index = Random(count)
			local node = table.remove(trial, index)
			node.choice = Random(#node.candidates)
			local positions = Positions(trial)
			local firstSlot, lastSlot = FirstSlot(node, positions), #trial + 1
			for _, dependent in ipairs(dependents[node] or NONE) do
				lastSlot = math.min(lastSlot, positions[dependent])
			end
			local slot = firstSlot + Random(lastSlot - firstSlot + 1) - 1
			table.insert(trial, slot, node)
			for _, other in pairs({ trial[index - 1], trial[index], trial[slot - 1], node, trial[slot + 1] }) do
				thrown[other] = true
			end
		end
		trial = LocalSearch(start, trial, yield, thrown)
		local cost = Solver.Cost(start, trial)
		if cost < bestCost - EPSILON then
			best, bestCost, bestChoices = trial, cost, SaveChoices(trial)
		end
	end
	RestoreChoices(best, bestChoices)
	return best
end

function Solver.Snapshot(route)
	local keys, points = {}, {}
	for index, node in ipairs(route) do
		if node.key then
			keys[index] = node.key
			local point = Point(node)
			points[node.key] = point and { x = point.x, y = point.y } or nil
		end
	end
	return { keys = keys, points = points }
end

local function NearestCandidate(node, place)
	local best, bestSquared
	for choice, candidate in ipairs(node.candidates) do
		local dx, dy = candidate.x - place.x, candidate.y - place.y
		local squared = dx * dx + dy * dy
		if not bestSquared or squared < bestSquared then
			best, bestSquared = choice, squared
		end
	end
	return bestSquared and bestSquared <= WARM_REACH * WARM_REACH and best or nil
end

local function WarmRoute(nodes, previous)
	local byKey = {}
	for _, node in ipairs(nodes) do
		if node.key then byKey[node.key] = node end
	end
	local route, placed, waiting = {}, {}, {}
	local function Place(node)
		local place = previous.points[node.key]
		node.choice = place and NearestCandidate(node, place) or node.choice
		route[#route + 1] = node
		placed[node] = true
	end
	for index = 1, #previous.keys do
		local node = byKey[previous.keys[index]]
		if node and not placed[node] then
			if IsReady(node, placed) then
				Place(node)
				local placedOne = true
				while placedOne do
					placedOne = false
					for position, other in ipairs(waiting) do
						if IsReady(other, placed) then
							table.remove(waiting, position)
							Place(other)
							placedOne = true
							break
						end
					end
				end
			else
				waiting[#waiting + 1] = node
			end
		end
	end
	return route, placed
end

local function Changed(start, route, previous)
	local order = {}
	for index, key in pairs(previous.keys) do order[key] = index end
	local changed = {}
	if not route[1] then return changed end
	changed[route[1]] = true
	for i = 1, #route - 1 do
		local a, b = order[route[i].key], order[route[i + 1].key]
		if not (a and b and b == a + 1) then
			changed[route[i]], changed[route[i + 1]] = true, true
		end
	end
	for i, node in ipairs(route) do
		if ImproveChoice(start, route, i) then
			changed[route[i - 1] or node], changed[node] = true, true
			if route[i + 1] then changed[route[i + 1]] = true end
		end
	end
	return changed
end

function Solver.Solve(start, nodes, yield, previous)
	yield = yield or NoYield
	if start ~= legsFor then
		legs, legsFor = {}, start
	end
	local usable = {}
	for _, node in ipairs(nodes) do
		if node.candidates and #node.candidates > 0 then
			node.choice = 1
			usable[#usable + 1] = node
		end
	end

	local kept = {}
	for _, node in ipairs(usable) do kept[node] = true end
	for _, node in ipairs(usable) do
		if node.requires then
			local requires = {}
			for _, required in ipairs(node.requires) do
				if kept[required] then requires[#requires + 1] = required end
			end
			node.requires = requires
		end
	end

	local route
	if previous then
		route = Construct(start, usable, yield, WarmRoute(usable, previous))
		route = LocalSearch(start, route, yield, Changed(start, route, previous))
		route = Shake(start, route, yield, WARM_SHAKES)
	else
		route = LocalSearch(start, Construct(start, usable, yield), yield)
		route = Shake(start, route, yield)
	end
	return route, Solver.Cost(start, route)
end
