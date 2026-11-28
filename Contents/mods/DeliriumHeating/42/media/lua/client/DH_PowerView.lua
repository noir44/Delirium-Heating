-- Delirium Heating - a test tool for admins: paints the squares around the
-- player that have electricity, the way the client sees it
-- (IsoGridSquare.haveElectricity: a generator's position in the square's own
-- chunk within GeneratorTileRange). What the client sees is what lights its
-- lamps, so this also shows whether the power has reached this machine.
--
-- Highlights live one frame (vanilla FireBrushUI, ISAddDesignationAnimalZoneUI):
-- they are added again from render() of a 1x1 element, the squares worked
-- out only now and then and kept as runs along x.

if isServer() then return end

require "ISUI/ISUIElement"
require "DH_Shared"

DH_PowerView = ISUIElement:derive("DH_PowerView")

local RADIUS = 25
local RECHECK_MS = 500
local GREEN = { 0.2, 1.0, 0.2, 0.35 }
local GRID = { 0.3, 0.6, 1.0, 0.25 }

local view

-- Runs of powered squares on the player's level: { x1, x2, y, grid }.
function DH_PowerView:scan()
	local player = self.player
	local px, py, pz = math.floor(player:getX()), math.floor(player:getY()), math.floor(player:getZ())
	local cell = getCell()
	local runs = {}
	for y = py - RADIUS, py + RADIUS do
		local start, grid
		for x = px - RADIUS, px + RADIUS + 1 do
			local square = x <= px + RADIUS and cell:getGridSquare(x, y, pz) or nil
			local on = square ~= nil and square:haveElectricity()
			local isGrid = not on and square ~= nil and square:hasGridPower()
			local any = on or isGrid
			if start and (not any or isGrid ~= grid) then
				table.insert(runs, { start, x - 1, y, grid })
				start = nil
			end
			if any and not start then start, grid = x, isGrid end
		end
	end
	self.runs, self.z = runs, pz
end

function DH_PowerView:render()
	local now = getTimestampMs()
	if not self.runs or now - (self.scanned or 0) > RECHECK_MS then
		self.scanned = now
		self:scan()
	end
	for _, run in ipairs(self.runs) do
		local c = run[4] and GRID or GREEN
		addAreaHighlightForPlayer(self.playerNum, run[1], run[3], run[2] + 1, run[3] + 1, self.z, c[1], c[2], c[3], c[4])
	end
end

function DH_PowerView:new(player)
	local o = ISUIElement:new(0, 0, 1, 1)
	setmetatable(o, self)
	self.__index = self
	o.player = player
	o.playerNum = player:getPlayerNum()
	o:setConsumeMouseEvents(false)
	return o
end

-- On or off; tells the player which.
function DH_PowerView.toggle(player)
	if view then
		view:removeFromUIManager()
		view = nil
		player:setHaloNote(getText("IGUI_DelHeat_PowerViewOff"), 255, 255, 255, 300)
		return
	end
	view = DH_PowerView:new(player)
	view:initialise()
	view:addToUIManager()
	player:setHaloNote(getText("IGUI_DelHeat_PowerViewOn"), 255, 255, 255, 400)
end

function DH_PowerView.isOn()
	return view ~= nil
end
