--[[
	Stop / list icons: Polestar guide verb glyphs (list) and map: medallion
	glyphs (world map).
]]

local ADDON, ns = ...

ns.Icons = ns.Icons or {}
local Icons = ns.Icons

local MAP_ICON = {
	accept = "map:quest-available",
	pickup = "map:quest-available",
	series = "map:quest-available",
	turnin = "map:quest-turnin",
	kill = "map:kill",
	collect = "map:loot",
	interact = "map:use",
	talk = "map:target",
	use = "map:use",
	complete = "map:explore",
}

-- Theme palette token for a verb glyph (! / ? gold, kill red, …) — same as map pins.
local COLOR = {
	accept = "quest",
	pickup = "quest",
	series = "quest",
	turnin = "quest",
	kill = "danger",
	collect = "item",
	interact = "place",
	talk = "npc",
	use = "item",
	complete = "place",
}

-- List / UI texture (Theme verb glyph).
function Icons.Texture(verb)
	verb = verb or "note"
	if verb == "pickup" or verb == "series" then verb = "accept" end
	local Theme = Polestar and Polestar.Theme
	if Theme and Theme.VerbIcon then
		return Theme.VerbIcon(verb)
	end
	return nil
end

-- Pins layer icon id (`map:kill`, …).
function Icons.MapIcon(verb)
	verb = verb or "note"
	return MAP_ICON[verb] or "map:target"
end

function Icons.Color(verb)
	verb = verb or "note"
	if verb == "pickup" or verb == "series" then verb = "accept" end
	return COLOR[verb] or "quest"
end

function Icons.ForStop(stop)
	local verb = ns.Route and ns.Route.GoalVerb and ns.Route.GoalVerb(stop) or "note"
	return Icons.Texture(verb), verb, Icons.MapIcon(verb), Icons.Color(verb)
end
