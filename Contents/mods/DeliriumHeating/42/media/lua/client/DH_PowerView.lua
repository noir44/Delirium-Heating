-- Delirium Heating - a test tool for admins: paints the squares around the
-- player that have electricity, the way the client sees it
-- (IsoGridSquare.haveElectricity: a generator's position in the square's own
-- chunk within GeneratorTileRange). What the client sees is what lights its
-- lamps, so this also shows whether the power has reached this machine.
--
-- It also marks the connected utility poles around (asked from the server,
-- DH_Power.lua polesNear), on the ground under each: yellow a source, green
-- a powered network, red no power - whether the lamp on top shows or not.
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
local POLE_ASK_MS = 2000
local POLE_SOURCE = { 1.0, 0.9, 0.1, 0.8 }
local POLE_ON = { 0.1, 1.0, 0.3, 0.8 }
local POLE_OFF = { 1.0, 0.2, 0.2, 0.8 }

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
	if now - (self.asked or 0) > POLE_ASK_MS then
		self.asked = now
		DelHeat.send("polesNear", { radius = 40 })
	end
	for _, pole in ipairs(self.poles or {}) do
		local c = pole.source and POLE_SOURCE or (pole.on and POLE_ON or POLE_OFF)
		addAreaHighlightForPlayer(self.playerNum, pole.x, pole.y, pole.x + 1, pole.y + 1, 0, c[1], c[2], c[3], c[4])
	end
end

-- The server's answer to polesNear.
function DH_PowerView.onPoles(list)
	if not view then return end
	local poles = {}
	for _, pole in ipairs(type(list) == "table" and list or {}) do
		local x, y = tonumber(pole.x), tonumber(pole.y)
		if x and y then table.insert(poles, { x = x, y = y, on = pole.on == true, source = pole.source == true }) end
	end
	view.poles = poles
end

function DH_PowerView:new(player)
	local o = ISUIElement:new(0, 0, 1, 1)
	setmetatable(o, self)
	self.__index = self
	o.player = player
	o.playerNum = player:getPlayerNum()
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
	-- setConsumeMouseEvents exists on the Java object only (vanilla
	-- ISSleepingUI): called on the Lua table it threw and the view never
	-- showed (2026-11-30).
	view:instantiate()
	view.javaObject:setConsumeMouseEvents(false)
	view:addToUIManager()
	player:setHaloNote(getText("IGUI_DelHeat_PowerViewOn"), 255, 255, 255, 400)
end

function DH_PowerView.isOn()
	return view ~= nil
end
