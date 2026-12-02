-- Delirium Heating - petrol pumped from a vehicle into a station's petrol
-- tank the way a gas pump fills a car (vanilla ISRefuelFromGasPump: 50
-- ticks a litre): litre by litre, so the player can stop it and leave the
-- vehicle enough to drive off. A client-side timer: every whole litre goes
-- to the server as a pumpVehicle command, which checks it and moves it.

if isServer() then return end

require "TimedActions/ISBaseTimedAction"
require "DH_Shared"

DH_PumpAction = ISBaseTimedAction:derive("DH_PumpAction")

DH_PumpAction.TICKS_PER_LITRE = 50

function DH_PumpAction:isValid()
	if not self.vehicle or not self.part then return false end
	local size = DelHeat.sizeOf(DelHeat.STORE, self.node.facing)
	if DelHeat.distanceTo(self.node.x, self.node.y, size, self.vehicle:getX(), self.vehicle:getY()) > DelHeat.VEHICLE_REACH then
		return false
	end
	if self.part:getContainerContentAmount() < 0.1 then return false end
	local room = DelHeat.petrolRoom and DelHeat.petrolRoom(self.node)
	return room == nil or room > 0.05
end

function DH_PumpAction:waitToStart()
	self.character:faceLocation(self.square:getX() + 0.5, self.square:getY() + 0.5)
	return self.character:shouldBeTurning()
end

-- Sends what the job has come to and was not sent yet.
function DH_PumpAction:sendUpTo(litres)
	local n = litres - self.sent
	if n < 0.05 then return end
	DelHeat.send("pumpVehicle", { x = self.node.x, y = self.node.y, z = self.node.z,
		vehicle = self.vehicle:getId(), part = self.part:getId(), litres = n, quiet = true })
	self.sent = litres
end

function DH_PumpAction:update()
	self.character:faceLocation(self.square:getX() + 0.5, self.square:getY() + 0.5)
	self.character:setMetabolicTarget(Metabolics.HeavyDomestic)
	self:sendUpTo(math.floor(self.litres * self:getJobDelta()))
end

function DH_PumpAction:start()
	self:setActionAnim("fill_container_tap")
	self:setOverrideHandModels(nil, nil)
	self.sound = self.character:playSound("VehicleAddFuelFromGasPump")
end

function DH_PumpAction:finish()
	if self.sound then self.character:stopOrTriggerSound(self.sound) end
	if self.sent >= 0.1 then
		self.character:setHaloNote(getText("IGUI_DelHeat_Pumped", string.format("%.1f", self.sent)), 255, 255, 255, 300)
	end
end

-- Stopped: what has run over stays in the tank, the rest in the vehicle.
function DH_PumpAction:stop()
	self:sendUpTo(self.litres * self:getJobDelta())
	self:finish()
	ISBaseTimedAction.stop(self)
end

function DH_PumpAction:perform()
	self:sendUpTo(self.litres)
	self:finish()
	-- needed to remove from queue / start next.
	ISBaseTimedAction.perform(self)
end

function DH_PumpAction:getDuration()
	if self.character:isTimedActionInstant() then return 1 end
	return math.max(1, math.floor(self.litres * DH_PumpAction.TICKS_PER_LITRE))
end

-- node: the petrol tank (status node), square: its cell clicked, litres: as
-- much as the vehicle has and the tank takes.
function DH_PumpAction:new(character, node, square, vehicle, part, litres)
	local o = ISBaseTimedAction.new(self, character)
	o.node = node
	o.square = square
	o.vehicle = vehicle
	o.part = part
	o.litres = litres
	o.sent = 0
	o.stopOnWalk = true
	o.stopOnRun = true
	o.maxTime = o:getDuration()
	return o
end
