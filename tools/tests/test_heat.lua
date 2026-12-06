-- Offline check of the heat and power loads: Gcal of the boilers, the
-- overload share, the house heat meter, the valve, the debt cut-off, the
-- turbine's kW limit and the network trip. The real Delirium Shops shared
-- file, the real Economy (shared + server) and Heating (shared, DH_Power,
-- DH_Server), PZ stubbed. Run: lua5.4 tools/tests/test_heat.lua (from the repo).
local HEAT = "E:/mods/Delirium-Heating/Contents/mods/DeliriumHeating/42/media/lua/"
local ECON = "E:/mods/Delirium-Economy/Contents/mods/DeliriumEconomy/42/media/lua/"
local SHOP = "E:/mods/Delirium-Shops/Contents/mods/DeliriumShops/42/media/lua/"
package.path = HEAT .. "shared/?.lua;" .. ECON .. "shared/?.lua;" .. SHOP .. "shared/?.lua;" .. package.path
local out = io.write
local failed = 0
local function check(label, ok, got)
	out(ok and "ok   " or "FAIL ", label, got ~= nil and ("  (" .. tostring(got) .. ")") or "", "\n")
	if not ok then failed = failed + 1 end
end
local function near(a, b) return math.abs((tonumber(a) or -1e9) - b) < 0.011 end

function print() end
function isClient() return false end
function isServer() return true end
function writeLog() end
function getText(k) return k end
local ms = 0
function getTimestampMs() ms = ms + 10000 return ms end
SandboxVars = { DelHeat = {}, GeneratorTileRange = 20, GeneratorVerticalPowerRange = 3 }
IsoFlagType = { water = "water", waterPiped = "waterPiped", collideW = "cW", collideN = "cN", exterior = "exterior" }
FluidType = { Water = "Water", TaintedWater = "TaintedWater" }
local store = {}
ModData = {
	getOrCreate = function(k) store[k] = store[k] or {} return store[k] end,
	get = function(k) return store[k] end,
	transmit = function() end,
}
local handlers = {}
Events = setmetatable({}, { __index = function(_, name)
	return { Add = function(fn) handlers[name] = handlers[name] or {}; table.insert(handlers[name], fn) end } end })
local function fire(name, ...) for _, fn in ipairs(handlers[name] or {}) do fn(...) end end
local sent = {}
function sendServerCommand(a, b, c, d)
	if type(a) == "string" then table.insert(sent, { to = nil, module = a, command = b, args = c })
	else table.insert(sent, { to = a, module = b, command = c, args = d }) end
end
function sendRemoveItemFromContainer() end
function sendAddItemToContainer() end
function getClimateManager() return { getTemperature = function() return -5 end } end
function getWorld() return { isValidSquare = function() return true end } end
local clock = { year = 1993, month = 6, hours = 1000 }
function getGameTime()
	return { getYear = function() return clock.year end, getMonth = function() return clock.month end,
		getDay = function() return 0 end, getHour = function() return 0 end, getMinutes = function() return 0 end,
		getWorldAgeHours = function() return clock.hours end }
end
local function jlist(t)
	return { size = function() return #t end, get = function(_, i) return t[i + 1] end,
		contains = function(_, v) for _, x in ipairs(t) do if x == v then return true end end return false end }
end
local function safehouse(x, y, w, h, owner, members)
	local sh = {}
	function sh:getX() return x end
	function sh:getY() return y end
	function sh:getW() return w end
	function sh:getH() return h end
	function sh:getOwner() return owner end
	function sh:getPlayers() return jlist(members) end
	function sh:getDatetimeCreated() return 12345 end
	function sh:getTitle() return owner .. "'s" end
	return sh
end
-- A: heated by the boiler house; B: powered by the station.
local houses = { safehouse(105, 95, 12, 20, "owner", { "owner" }), safehouse(213, 95, 10, 10, "b", { "b" }) }
SafeHouse = {
	isSafeHouse = function() return nil end,
	getSafehouseList = function() return jlist(houses) end,
	getSafeHouse = function(sq)
		for _, sh in ipairs(houses) do
			if sq:getX() >= sh:getX() and sq:getX() < sh:getX() + sh:getW() and sq:getY() >= sh:getY()
				and sq:getY() < sh:getY() + sh:getH() then return sh end
		end
		return nil
	end,
}
local squares = {}
local function square(x, y, z)
	local key = x .. "," .. y .. "," .. z
	if squares[key] then return squares[key] end
	local sq = { objs = {} }
	function sq:getObjects() local o = self.objs return { size = function() return #o end, get = function(_, i) return o[i + 1] end } end
	function sq:getFloor() return { getSprite = function() return { getProperties = function() return { has = function() return false end } end } end } end
	function sq:isSolid() return false end
	function sq:isSolidTrans() return false end
	function sq:getVehicleContainer() return nil end
	function sq:has(flag) return flag == "exterior" and not self.inside end
	function sq:getX() return x end
	function sq:getY() return y end
	function sq:getZ() return z end
	function sq:haveElectricity() return false end
	function sq:hasGridPower() return false end
	function sq:RecalcProperties() end
	function sq:EnsureSurroundNotNull() end
	function sq:AddTileObject(o) table.insert(self.objs, o) end
	function sq:transmitRemoveItemFromSquare(o)
		for i, v in ipairs(self.objs) do if v == o then table.remove(self.objs, i) return end end
	end
	squares[key] = sq
	return sq
end
local function appliance(x, y, z, units)
	local sq = square(x, y, z)
	sq.inside = true
	local o = { units = units, couldBePoweredByGenerator = function() return true end }
	function o.getGeneratorPowerConsumption() return o.units end
	table.insert(sq.objs, o)
	return o
end
function getCell()
	return { getGridSquare = function(_, x, y, z) return square(x, y, z) end,
		createNewGridSquare = function(_, x, y, z) return square(x, y, z) end }
end
IsoObject = { new = function(cell, sq, name)
	return { couldBePoweredByGenerator = function() return false end, getSprite = function() return { getName = function() return name end, getProperties = function()
		return { has = function() return false end } end } end, transmitCompleteItemToClients = function() end }
end }
function instanceItem(t) local it = { t = t } function it:setCondition() end return it end
IsoGenerator = { new = function(item, cell, sq)
	local g = { fuel = 0, max = 100, on = false, connected = false, cond = 100, isGen = true }
	function g:getSprite() return { getName = function() return "delheat_01_75" end } end
	function g:isConnected() return self.connected end
	function g:setConnected(v) self.connected = v end
	function g:getCondition() return self.cond end
	function g:setCondition(v) self.cond = v end
	function g:getFuel() return self.fuel end
	function g:getMaxFuel() return self.max end
	function g:setFuel(v) self.fuel = v end
	function g:isActivated() return self.on end
	function g:setActivated(v) self.on = v end
	function g:getTotalPowerUsing() return 0.02 end
	function g:sync() end
	function g:couldBePoweredByGenerator() return false end
	table.insert(sq.objs, g)
	return g
end }
function instanceof(o, cls) return cls == "IsoGenerator" and o.isGen == true end
local online = {}
function getOnlinePlayers() return jlist(online) end
local function player(name, admin)
	local p = { name = name, admin = admin, x = 0, y = 0, inv = {} }
	function p:getUsername() return self.name end
	function p:getX() return self.x end
	function p:getY() return self.y end
	function p:getZ() return 0 end
	function p:getInventory() return { getAllEvalRecurse = function() return jlist({}) end } end
	return p
end

store.DelEcon_State = { houses = {}, nextId = 3, services = {}, nextService = 1, halls = {
	["1"] = { name = "HeatCo", mayor = "boss", treasury = 0, activities = { heating = true }, staff = {} },
	["2"] = { name = "PowerCo", treasury = 0, activities = { power = true }, staff = {} },
} }
store.DelShops_Balance = {}

require "DS_Shared"
require "DE_Shared"
dofile(ECON .. "server/DE_Server.lua")
require "DH_Shared"
DelHeat.POLE_DATA, DelHeat.POLE_LINKS = {}, {}
package.preload.DH_PoleData = function() return true end
dofile(HEAT .. "server/DH_Power.lua")
dofile(HEAT .. "server/DH_Server.lua")
DelShops.hasAdminRights = function(p) return p and p.admin == true end
fire("OnInitGlobalModData")
local S = store.DelHeat_State
local E = store.DelEcon_State
local function last(command, to)
	for i = #sent, 1, -1 do
		if sent[i].command == command and (not to or sent[i].to == to) then return sent[i].args end
	end
end
local admin = player("adm", true)
local owner = player("owner")
online = { owner }
local function info(x, y, z)
	fire("OnClientCommand", "DelHeat", "info", admin, { x = x, y = y, z = z or 0 })
	return last("info", admin)
end
local K = DelHeat.key

-- The boiler house S at 100,100 (3 x 2), its hot port east of 102,101; pipe
-- 103..106, heat unit 107,101, five radiators in house A.
local B = K(100, 100, 0)
for dx = 0, 2 do for dy = 0, 1 do
	S.nodes[K(100 + dx, 100 + dy, 0)] = DelHeat.BOILER
	S.cells[K(100 + dx, 100 + dy, 0)] = B
end end
S.boilers[B] = { facing = "S", fuel = 100, water = 500, temp = 85, on = true }
for x = 103, 106 do S.nodes[K(x, 101, 0)] = DelHeat.PIPE end
S.nodes[K(107, 101, 0)] = DelHeat.INLET
S.inlets[K(107, 101, 0)] = "N"
for x = 108, 112 do
	S.nodes[K(x, 103, 0)] = DelHeat.RADIATOR
	S.rads[K(x, 103, 0)] = "N"
end
DelEcon.bindService(houses[1], "heating", "1", "adm")
fire("EveryOneMinute")

local r = info(108, 103)
check("radiator at full heat", r.level == 10 and near(r.gcal, 1), r.level .. " / " .. tostring(r.gcal))
check("house A takes 5 Gcal/h", near(r.houseGcal, 5), r.houseGcal)
local b = info(100, 100)
check("boiler load 5 of 50", near(b.load, 5) and near(b.max, 50), tostring(b.load) .. " / " .. tostring(b.max))
local fuel0 = S.boilers[B].fuel
fire("EveryOneMinute")
check("burns (5 idle + 5) / 10 an hour", near((fuel0 - S.boilers[B].fuel) * 60, 1), (fuel0 - S.boilers[B].fuel) * 60)
fire("EveryHours")
local link = E.houses["105,95"] and E.houses["105,95"].services.heating
check("an hour billed: 5 Gcal", link and near(link.usage, 5), link and link.usage)

-- overload: the boiler gives 2.5 of the 5 wanted
SandboxVars.DelHeat.BoilerMaxGcal = 2.5
fire("EveryOneMinute")
r = info(108, 103)
check("overloaded: radiator at half", r.level == 5 and near(r.gcal, 0.5), r.level .. " / " .. tostring(r.gcal))
b = info(100, 100)
check("boiler shows 5 of 2.5", near(b.load, 5) and near(b.max, 2.5), tostring(b.load) .. " / " .. tostring(b.max))
fuel0 = S.boilers[B].fuel
fire("EveryOneMinute")
check("burns (5 + 2.5) / 10", near((fuel0 - S.boilers[B].fuel) * 60, 0.75), (fuel0 - S.boilers[B].fuel) * 60)
SandboxVars.DelHeat.BoilerMaxGcal = nil

-- the valve
fire("OnClientCommand", "DelHeat", "valve", admin, { x = 108, y = 103, z = 0 })
r = info(108, 103)
check("valve closed: cold, nothing taken", r.closed == true and r.level == 0 and r.fed == false, tostring(r.closed))
check("house A now 4", near(r.houseGcal, 4), r.houseGcal)
check("status tells the clients", last("status").closed[K(108, 103, 0)] == true)
fire("OnClientCommand", "DelHeat", "valve", admin, { x = 108, y = 103, z = 0 })
check("valve open again", info(108, 103).level == 10)

-- debt: the house is cut off
local realCut = DelEcon.isServiceCut
DelEcon.isServiceCut = function(_, _, service) return service == "heating" end
fire("EveryTenMinutes")
r = info(110, 103)
check("cut off: radiators cold", r.cut == true and r.level == 0, tostring(r.cut))
local note = last("notify", owner)
check("owner told", note and note.key == "IGUI_DelHeat_HeatCutNotice", note and note.key)
DelEcon.isServiceCut = realCut
fire("EveryTenMinutes")
check("paid: warm again", info(110, 103).level == 10)

-- The station: steam boiler S at 200,100, pipe 203,101, turbine E at 204,101
-- (5 x 2, steam in from the west), a connected pole at 210,99, the panel of
-- house B at 213,100.
local SB = K(200, 100, 0)
for dx = 0, 2 do for dy = 0, 1 do
	S.nodes[K(200 + dx, 100 + dy, 0)] = DelHeat.BOILER
	S.cells[K(200 + dx, 100 + dy, 0)] = SB
end end
S.boilers[SB] = { facing = "S", fuel = 100, water = 500, temp = 90, on = true, model = "steam" }
S.nodes[K(203, 101, 0)] = DelHeat.PIPE
local T = K(204, 101, 0)
for dx = 0, 4 do for dy = 0, 1 do
	S.nodes[K(204 + dx, 101 + dy, 0)] = DelHeat.TURBINE
	S.cells[K(204 + dx, 101 + dy, 0)] = T
end end
S.turbines[T] = { facing = "E" }
S.poles["210,99"] = { by = "adm" }
S.nodes[K(213, 100, 0)] = DelHeat.PANEL
S.panels[K(213, 100, 0)] = { facing = "N", hall = "2", house = "213,95", by = "adm" }
local fridge = appliance(215, 98, 0, 0.13)
DelEcon.bindService(houses[2], "power", "2", "adm")
DelHeat.heatChanged()
fire("EveryOneMinute")
check("turbine runs", S.turbines[T].running == true)
fire("EveryTenMinutes")
local p = info(213, 100)
check("panel on, house reads 1.3 kW", p.on == true and near(p.kw, 1.3) and not p.tripped, tostring(p.on) .. " " .. tostring(p.kw))
check("network 1.3 of 50 kW", near(p.netKw, 1.3) and near(p.netCapacity, 50), tostring(p.netKw) .. " / " .. tostring(p.netCapacity))
local t = info(204, 101)
check("turbine takes 10 + 1.3 Gcal/h", near(t.gcal, 11.3), t.gcal)
b = info(200, 100)
check("steam boiler load 11.3 of 100", near(b.load, 11.3) and near(b.max, 100), tostring(b.load) .. " / " .. tostring(b.max))

-- over the turbine's output: the whole network trips
SandboxVars.DelHeat.TurbineMaxKw = 1
fire("EveryTenMinutes")
p = info(213, 100)
check("tripped: panel off", p.tripped == true and p.on == false, tostring(p.tripped) .. " " .. tostring(p.on))
check("the reading stays for the trip", near(p.kw, 1.3), p.kw)
t = info(204, 101)
check("turbine window: tripped, idle steam", t.tripped == true and near(t.gcal, 10), tostring(t.tripped) .. " " .. tostring(t.gcal))
local usage = E.houses["213,95"].services.power.usage or 0
fire("EveryHours")
check("no power, no bill", near(E.houses["213,95"].services.power.usage or 0, usage), E.houses["213,95"].services.power.usage)
fridge.units = 0.05
fire("EveryTenMinutes")
p = info(213, 100)
check("enough switched off: back on", p.on == true and not p.tripped and near(p.kw, 0.5), tostring(p.on) .. " " .. tostring(p.kw))
SandboxVars.DelHeat.TurbineMaxKw = nil

-- a steam boiler too small: the turbine gives less
SandboxVars.DelHeat.SteamBoilerMaxGcal = 5.25
fire("EveryOneMinute")
t = info(204, 101)
check("boiler gives half the steam: half the output", near(t.share, 0.5) and near(t.capacity, 25), tostring(t.share) .. " " .. tostring(t.capacity))
SandboxVars.DelHeat.SteamBoilerMaxGcal = nil

out(failed == 0 and "all passed\n" or (failed .. " FAILED\n"))
