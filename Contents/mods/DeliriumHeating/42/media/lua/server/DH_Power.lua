-- Delirium Heating - power lines on the vanilla utility poles, the server.
--
-- A player of a power supply company (or an admin) connects a vanilla pole
-- (DelHeat.POLE_DATA: the poles of the map, wired to each other as
-- DelHeat.POLE_LINKS says). The connected poles that the map's wires join
-- make one network; a pole wired to an unconnected one does not pass the
-- power on, so two towns are two networks until the poles between them are
-- connected too. A network with a source is powered. The source, until the
-- power station is made, is a pole an admin marks.
--
-- Where the map has no poles, the company puts up poles of its own (the
-- vanilla pole sprites, in one of four directions) and strings wires between
-- any two poles along x, y or a diagonal, at most WIRE_SPAN cells (the
-- vanilla wire sprites on level 2, laid the way the map lays them). Our own
-- poles are connected from the start; a wire connects the poles at its ends.
--
-- State, in the network's ModData "DelHeat_State":
--   poles   = { ["x,y"] = { by = username, source = true | nil } }   connected
--   myPoles = { ["x,y"] = { dir = "x" | "y" | "se" | "ne", by } }    our own
--   wires   = { ["x,y|x,y"] = { by } }                                our wires
-- The networks are worked out from it, not saved. A connected pole shows a
-- lamp transformer on its level 2 square (green: powered, dark: not); the
-- lamps of unloaded poles are put right every ten minutes once they load.
-- A house panel (DH_Server.lua) asks DelHeat.panelPowered.
--
-- media/lua/server/ is also executed by connected clients, hence the guard
-- (see E:\mods\CLAUDE.md).
if isClient() then return end

require "DH_Shared"
require "DH_PoleData"

local MODULE = DelHeat.MODULE
local Commands = {}

local function log(msg)
	print("DelHeat: " .. msg)
	writeLog("DelHeat", msg)
end

local function state()
	local s = ModData.getOrCreate(DelHeat.STATE_KEY)
	for _, name in ipairs({ "poles", "myPoles", "wires" }) do
		if type(s[name]) ~= "table" then s[name] = {} end
	end
	return s
end

local function reply(player, command, args)
	sendServerCommand(player, MODULE, command, args or {})
end

local function notify(player, key, arg1, arg2)
	reply(player, "notify", { key = key, arg1 = arg1, arg2 = arg2 })
end

local function poleKey(x, y)
	return tostring(math.floor(x)) .. "," .. tostring(math.floor(y))
end

local function unpoleKey(key)
	local x, y = string.match(tostring(key), "^(-?%d+),(-?%d+)$")
	return tonumber(x), tonumber(y)
end

-- The key of a wire: its two poles, the smaller key first.
local function wireKey(a, b)
	if a > b then a, b = b, a end
	return a .. "|" .. b
end

local function wireEnds(key)
	local a, b = string.match(tostring(key), "^([^|]+)|([^|]+)$")
	return a, b
end

-- ---------------------------------------------------------------------------
-- The map's poles
-- ---------------------------------------------------------------------------

-- index -> "x,y", "x,y" -> index, index -> lamp variant, index -> { index }
local keyOf, indexOf, variantOf, linked = {}, {}, {}, {}

local function loadPoles()
	local data = DelHeat.POLE_DATA or {}
	local count = math.floor(#data / 3)
	for i = 1, count do
		local key = poleKey(data[i * 3 - 2], data[i * 3 - 1])
		keyOf[i], indexOf[key], variantOf[i], linked[i] = key, i, data[i * 3], {}
	end
	local links = DelHeat.POLE_LINKS or {}
	for i = 1, math.floor(#links / 2) do
		local a, b = links[i * 2 - 1], links[i * 2]
		if linked[a] and linked[b] then
			table.insert(linked[a], b)
			table.insert(linked[b], a)
		end
	end
	log("Power: " .. count .. " poles on the map")
end
loadPoles()

-- ---------------------------------------------------------------------------
-- Networks
-- ---------------------------------------------------------------------------

-- netOf["x,y"] = network id; nets[id] = { poles, sources, stations, panels,
-- turbines }: sources are the admin's marks, stations the poles a running
-- turbine set feeds, panels the house panels the network powers.
local grid = { netOf = {}, nets = {} }
local gridDirty = true

-- The nearest connected pole within PANEL_REACH of a panel: key, distance.
local function poleNear(s, x, y)
	local best, bestDist
	for key, _ in pairs(s.poles) do
		local px, py = unpoleKey(key)
		if px then
			local dist = math.max(math.abs(px - x), math.abs(py - y))
			-- The nearest; poleNear runs inside compute, so no power test here.
			if dist <= DelHeat.PANEL_REACH and (not bestDist or dist < bestDist) then
				best, bestDist = key, dist
			end
		end
	end
	return best, bestDist
end

-- The connected pole a turbine set (anchor, record) gives its power to:
-- the nearest within STATION_REACH of its footprint.
local function turbinePole(s, anchor, turbine)
	local x, y = DelHeat.unkey(anchor)
	if not x then return nil end
	local size = DelHeat.sizeOf(DelHeat.TURBINE, turbine.facing)
	local best, bestDist
	for key, _ in pairs(s.poles) do
		local px, py = unpoleKey(key)
		if px then
			local dx = math.max(0, x - px, px - (x + size.w - 1))
			local dy = math.max(0, y - py, py - (y + size.h - 1))
			local dist = math.max(dx, dy)
			if dist <= DelHeat.STATION_REACH and (not bestDist or dist < bestDist) then
				best, bestDist = key, dist
			end
		end
	end
	return best, bestDist
end

-- What the houses of a network draw, kW: every house once (each of its
-- panels carries the whole house), the panels an overload switched off
-- included - they are what overloads it (panel.live, DH_Server.lua).
local function netKw(s, net)
	local kw, houseKw = 0, {}
	for _, panelKey in ipairs(net.panelKeys or {}) do
		local panel = s.panels[panelKey]
		local live = panel and (panel.live == true or (panel.live == nil and panel.on == true))
		local used = live and tonumber(panel.kw) or 0
		if panel and panel.house then
			houseKw[panel.house] = math.max(houseKw[panel.house] or 0, used)
		else
			kw = kw + used
		end
	end
	for _, used in pairs(houseKw) do kw = kw + used end
	return kw
end

-- The most the running turbine sets of a network give, kW: TurbineMaxKw
-- each, less while their boilers cannot raise all the steam it takes
-- (turbine.share, kept by DH_Server.lua every minute).
local function netCapacity(s, net)
	local kw = 0
	for _, anchor in ipairs(net.running or {}) do
		local turbine = s.turbines[anchor]
		local share = math.max(0, math.min(1, tonumber(turbine and turbine.share) or 1))
		kw = kw + DelHeat.turbineMaxKw() * share
	end
	return kw
end

-- kW drawn, kW it may give, whether it is tripped: the houses draw more than
-- the turbines give. A network with an admin's source never trips.
local function netLoad(s, net)
	local kw, capacity = netKw(s, net), netCapacity(s, net)
	return kw, capacity, net.sources == 0 and net.stations > 0 and kw > capacity + 0.001
end

local function compute(s)
	if not gridDirty then return grid end
	-- Our wires, both ways.
	local wired = {}
	for key, _ in pairs(s.wires) do
		local a, b = wireEnds(key)
		if a then
			wired[a] = wired[a] or {}
			wired[b] = wired[b] or {}
			table.insert(wired[a], b)
			table.insert(wired[b], a)
		end
	end
	-- The turbine sets: the pole each is joined to, and those running.
	local feeding, attached = {}, {}
	for anchor, turbine in pairs(s.turbines or {}) do
		local key = turbinePole(s, anchor, turbine)
		if key then
			attached[key] = (attached[key] or 0) + 1
			if turbine.running then
				feeding[key] = feeding[key] or {}
				table.insert(feeding[key], anchor)
			end
		end
	end
	local netOf, nets = {}, {}
	local id = 0
	for key, _ in pairs(s.poles) do
		if not netOf[key] then
			id = id + 1
			local net = { poles = 0, sources = 0, stations = 0, panels = 0, turbines = 0, panelKeys = {}, running = {} }
			nets[id] = net
			netOf[key] = id
			local stack = { key }
			while #stack > 0 do
				local current = table.remove(stack)
				net.poles = net.poles + 1
				if s.poles[current].source then net.sources = net.sources + 1 end
				for _, anchor in ipairs(feeding[current] or {}) do
					net.stations = net.stations + 1
					table.insert(net.running, anchor)
				end
				net.turbines = net.turbines + (attached[current] or 0)
				local index = indexOf[current]
				for _, other in ipairs(index and linked[index] or {}) do
					local otherKey = keyOf[other]
					if s.poles[otherKey] and not netOf[otherKey] then
						netOf[otherKey] = id
						table.insert(stack, otherKey)
					end
				end
				for _, otherKey in ipairs(wired[current] or {}) do
					if s.poles[otherKey] and not netOf[otherKey] then
						netOf[otherKey] = id
						table.insert(stack, otherKey)
					end
				end
			end
		end
	end
	-- House panels by the network they take their power from: the nearest
	-- powered one within reach (as DelHeat.panelPowered decides).
	for key, _ in pairs(s.panels or {}) do
		local x, y = DelHeat.unkey(key)
		local best, bestDist
		for pole, _ in pairs(x and s.poles or {}) do
			local px, py = unpoleKey(pole)
			local net = px and netOf[pole] and nets[netOf[pole]]
			if net and net.sources + net.stations > 0 then
				local dist = math.max(math.abs(px - x), math.abs(py - y))
				if dist <= DelHeat.PANEL_REACH and (not bestDist or dist < bestDist) then best, bestDist = net, dist end
			end
		end
		if best then
			best.panels = best.panels + 1
			table.insert(best.panelKeys, key)
		end
	end
	for _, net in pairs(nets) do
		net.kw, net.capacity, net.tripped = netLoad(s, net)
	end
	grid = { netOf = netOf, nets = nets }
	gridDirty = false
	return grid
end

local function netOfPole(s, key)
	local g = compute(s)
	local id = g.netOf[key]
	return id and g.nets[id] or nil
end

-- Something feeds it (an overload aside).
local function netLive(net)
	return net ~= nil and (net.sources > 0 or net.stations > 0)
end

local function netPowered(net)
	return netLive(net) and not net.tripped
end

local function polePowered(s, key)
	return netPowered(netOfPole(s, key))
end

-- ---------------------------------------------------------------------------
-- Lamps
-- ---------------------------------------------------------------------------

-- The pole's level 2 square. A square in the air does not exist until it is
-- made, even over a pole whose crossarm is drawn there (the lamp never
-- showed, 2026-11-30): made the way the pipes in the air make theirs;
-- createNewGridSquare gives nil while the chunk is not loaded.
local function lampSquare(x, y, make)
	local z = DelHeat.POLE_LAMP_Z
	local square = getCell():getGridSquare(x, y, z)
	if not square and make and getWorld():isValidSquare(x, y, z) then
		square = getCell():createNewGridSquare(x, y, z, true)
		if square then square:EnsureSurroundNotNull() end
	end
	return square
end

-- Puts the wanted lamp (sprite name, or nil for none) on the pole's level 2
-- square. false while the place is not loaded.
local function setLamp(x, y, wanted)
	local square = lampSquare(x, y, wanted ~= nil)
	if not square then return false end
	local found = {}
	local objects = square:getObjects()
	for i = 0, objects:size() - 1 do
		local object = objects:get(i)
		local sprite = object:getSprite()
		local name = sprite and sprite:getName()
		if DelHeat.lampOf(name) then table.insert(found, { object = object, name = name }) end
	end
	if wanted and #found == 1 and found[1].name == wanted then return true end
	if not wanted and #found == 0 then return true end
	for _, entry in ipairs(found) do
		square:transmitRemoveItemFromSquare(entry.object)
	end
	if wanted then
		local object = IsoObject.new(getCell(), square, wanted)
		square:AddTileObject(object)
		object:transmitCompleteItemToClients()
		log("Power: lamp " .. wanted .. " at " .. x .. "," .. y .. "," .. DelHeat.POLE_LAMP_Z)
	end
	return true
end

local function lampOfPole(s, key)
	if not s.poles[key] then return nil end
	local mine = s.myPoles[key]
	local dir = mine and DelHeat.POLE_DIRS[mine.dir]
	local index = indexOf[key]
	local variant = dir and dir.lamp or (index and variantOf[index])
	if not variant then return nil end
	return DelHeat.lampSprite(variant, polePowered(s, key))
end

local function refreshLamps(s)
	for key, _ in pairs(s.poles) do
		local x, y = unpoleKey(key)
		if x then setLamp(x, y, lampOfPole(s, key)) end
	end
end

-- ---------------------------------------------------------------------------
-- House panels
-- ---------------------------------------------------------------------------

-- A panel at x, y, z has power: a powered connected pole within reach.
-- Second: it would have but for an overload of the network.
function DelHeat.panelPowered(x, y, z)
	local s = state()
	local px, py = math.floor(x), math.floor(y)
	local live = false
	for key, _ in pairs(s.poles) do
		local qx, qy = unpoleKey(key)
		if qx and math.max(math.abs(qx - px), math.abs(qy - py)) <= DelHeat.PANEL_REACH then
			local net = netOfPole(s, key)
			if netPowered(net) then return true, true end
			if netLive(net) then live = true end
		end
	end
	return false, live
end

-- For the panel's window: the pole it would take its power from.
function DelHeat.panelFeed(x, y, z)
	local s = state()
	local key, dist = poleNear(s, math.floor(x), math.floor(y))
	if not key then return nil end
	local net = netOfPole(s, key)
	return { pole = key, dist = dist, powered = netPowered(net), poles = net and net.poles or 0,
		tripped = net and net.tripped == true, kw = net and net.kw, capacity = net and net.capacity,
		limited = net ~= nil and net.sources == 0 }
end

-- The pole a turbine set gives its power to and its network, for the
-- set's window.
function DelHeat.turbineFeed(anchor)
	local s = state()
	local turbine = s.turbines and s.turbines[anchor]
	if not turbine then return nil end
	local key, dist = turbinePole(s, anchor, turbine)
	if not key then return nil end
	local net = netOfPole(s, key)
	return { pole = key, dist = dist, poles = net and net.poles or 1, panels = net and net.panels or 0,
		kw = net and net.kw or 0, capacity = net and net.capacity or 0, tripped = net and net.tripped == true,
		limited = net == nil or net.sources == 0 }
end

-- Steam a turbine set takes from its boilers, Gcal per hour: TurbineIdleGcal,
-- and GcalPerKw for every kW its network's houses draw, shared among the
-- running sets of the network. Nothing for the houses while it is tripped,
-- unless `full` - what it would take, for the boilers' share (DH_Server.lua).
function DelHeat.turbineGcal(anchor, full)
	local s = state()
	local turbine = s.turbines and s.turbines[anchor]
	local gcal = DelHeat.turbineIdleGcal()
	if not turbine then return gcal end
	local key = turbinePole(s, anchor, turbine)
	local net = key and netOfPole(s, key)
	if net and net.stations > 0 and (full or not net.tripped) then
		gcal = gcal + DelHeat.gcalPerKw() * (net.kw or 0) / net.stations
	end
	return gcal
end

-- After a change: lamps, and the panels' generators on or off.
local function changed(s)
	gridDirty = true
	refreshLamps(s)
	if DelHeat.refreshPanels then DelHeat.refreshPanels() end
	if DelHeat.heatChanged then DelHeat.heatChanged() end
end

-- A turbine started or stopped, a panel or a set came or went
-- (DH_Server.lua).
function DelHeat.powerChanged()
	changed(state())
end

-- The houses' readings or the turbines' steam changed (DH_Server.lua): a
-- network that tripped or came back switches its panels and lamps.
function DelHeat.checkLoad()
	local s = state()
	local g = compute(s)
	for _, net in pairs(g.nets) do
		local kw, capacity, tripped = netLoad(s, net)
		net.kw, net.capacity = kw, capacity
		if tripped ~= (net.tripped == true) then
			log(string.format("Power: a network of %d poles %s: %.2f kW of %.2f kW", net.poles,
				tripped and "tripped" or "is back", kw, capacity))
			changed(s)
			return
		end
	end
end

-- ---------------------------------------------------------------------------
-- Commands
-- ---------------------------------------------------------------------------

local function poleArgs(args)
	local x, y = tonumber(args.x), tonumber(args.y)
	if not x or not y then return nil end
	x, y = math.floor(x), math.floor(y)
	return x, y, poleKey(x, y)
end

local function nearPole(player, x, y)
	local dx, dy = x + 0.5 - player:getX(), y + 0.5 - player:getY()
	local reach = DelHeat.BUILD_REACH + 1
	return math.floor(player:getZ()) <= 1 and dx * dx + dy * dy <= reach * reach
end

-- "admin", "player", or nil after telling the player why not.
local function workerOf(player, x, y)
	if DelHeat.isAdmin(player) then return "admin" end
	if not DelHeat.playersBuild() then
		notify(player, "IGUI_DelHeat_NoRights")
		return nil
	end
	if not DelHeat.isService(player, DelHeat.POWER_ACTIVITY) then
		notify(player, "IGUI_DelHeat_NotPowerService")
		return nil
	end
	if not nearPole(player, x, y) then
		notify(player, "IGUI_DelHeat_ComeCloser")
		return nil
	end
	return "player"
end

local function takeWire(player)
	local items = DelHeat.itemsOf(player, DelHeat.POLE_WIRE)
	if items:size() < 1 then return false end
	local item = items:get(0)
	local container = item:getContainer() or player:getInventory()
	player:removeFromHands(item)
	container:DoRemoveItem(item)
	sendRemoveItemFromContainer(container, item)
	return true
end

function Commands.poleConnect(player, args)
	local x, y, key = poleArgs(args)
	if not x then return end
	local s = state()
	if not indexOf[key] and not s.myPoles[key] then
		notify(player, "IGUI_DelHeat_PoleUnknown")
		return
	end
	if s.poles[key] then
		notify(player, "IGUI_DelHeat_PoleAlready")
		return
	end
	local who = workerOf(player, x, y)
	if not who then return end
	if who == "player" and not takeWire(player) then
		notify(player, "IGUI_DelHeat_PoleNeedWire")
		return
	end
	s.poles[key] = { by = player:getUsername() }
	changed(s)
	if not lampSquare(x, y, false) then log("Power: no square for the lamp at " .. key .. " yet") end
	local net = netOfPole(s, key)
	notify(player, (net and net.sources > 0) and "IGUI_DelHeat_PoleConnectedOn" or "IGUI_DelHeat_PoleConnectedOff",
		net and net.poles or 1)
	log("Power: " .. player:getUsername() .. " connected the pole " .. key)
end

function Commands.poleDisconnect(player, args)
	local x, y, key = poleArgs(args)
	if not x then return end
	local s = state()
	if not s.poles[key] then return end
	if s.myPoles[key] then
		notify(player, "IGUI_DelHeat_PoleOwnDisconnect")
		return
	end
	if not workerOf(player, x, y) then return end
	s.poles[key] = nil
	changed(s)
	setLamp(x, y, nil)
	notify(player, "IGUI_DelHeat_PoleDisconnected")
	log("Power: " .. player:getUsername() .. " disconnected the pole " .. key)
end

-- Admin: the pole is (no longer) a source of power - until the station.
function Commands.poleSource(player, args)
	local x, y, key = poleArgs(args)
	if not x or not DelHeat.isAdmin(player) then return end
	local s = state()
	local pole = s.poles[key]
	if not pole then return end
	-- No "on" given: switches.
	if args.on == nil then
		pole.source = not pole.source or nil
	else
		pole.source = args.on == true or nil
	end
	changed(s)
	notify(player, pole.source and "IGUI_DelHeat_PoleSourceOn" or "IGUI_DelHeat_PoleSourceOff")
	log("Power: " .. player:getUsername() .. (pole.source and " made" or " unmade") .. " the pole " .. key .. " a source")
end

-- ---------------------------------------------------------------------------
-- Our own poles and wires
-- ---------------------------------------------------------------------------

local function isPole(s, key)
	return indexOf[key] ~= nil or s.myPoles[key] ~= nil
end

-- A square of the level, made where it is in the air (nil: not loaded).
local function levelSquare(x, y, z)
	local square = getCell():getGridSquare(x, y, z)
	if not square and z > 0 and getWorld():isValidSquare(x, y, z) then
		square = getCell():createNewGridSquare(x, y, z, true)
		if square then square:EnsureSurroundNotNull() end
	end
	return square
end

-- Objects we put on a square, marked in their modData.
local function addObject(square, sprite, mark, value)
	local object = IsoObject.new(getCell(), square, sprite)
	object:getModData()[mark] = value
	square:AddTileObject(object)
	object:transmitCompleteItemToClients()
	return object
end

local function removeMarked(square, mark, value)
	if not square then return end
	local found = {}
	local objects = square:getObjects()
	for i = 0, objects:size() - 1 do
		local object = objects:get(i)
		if object:hasModData() and object:getModData()[mark] == value then table.insert(found, object) end
	end
	for _, object in ipairs(found) do
		square:transmitRemoveItemFromSquare(object)
	end
end

-- The squares and sprites of a wire from a to b, laid the way the map lays
-- its wires: along x two rows (109 on the poles' row, 108 south of it),
-- along y two columns (96 on the poles' column, 97 east of it), the
-- diagonals a band of three (120, 121, 122) or four (114, 113, 112, 115)
-- squares per row. nil when the poles are not on one of the eight lines.
-- The map's rows run on past a pole: laid from row to row of the poles, the
-- wire stuck out 1-2 cells past the northern / western one (user's
-- screenshot, 2026-12-02; measured on the vanilla sprites: 116 px past it,
-- 25 past the other). That first row is left out; full: with it, as wires
-- strung before were laid - to take those down whole.
local function wireCells(ax, ay, bx, by, full)
	local dir = DelHeat.wireDir(ax, ay, bx, by)
	if not dir then return nil end
	local first = full and 0 or 1
	local cells = {}
	local function add(x, y, index)
		table.insert(cells, { x = x, y = y, sprite = DelHeat.POLE_TILESET .. tostring(index) })
	end
	if dir == "x" then
		for x = math.min(ax, bx) + first, math.max(ax, bx) do
			add(x, ay, 109)
			add(x, ay + 1, 108)
		end
	elseif dir == "y" then
		for y = math.min(ay, by) + first, math.max(ay, by) do
			add(ax, y, 96)
			add(ax + 1, y, 97)
		end
	elseif dir == "se" then
		-- From the northern pole down to the south-east.
		local px, py = ax, ay
		if by < ay then px, py = bx, by end
		for y = math.min(ay, by) + first, math.max(ay, by) do
			local x0 = px + (y - py)
			add(x0 - 1, y, 120)
			add(x0, y, 121)
			add(x0 + 1, y, 122)
		end
	else
		-- ne: from the southern pole up to the north-east.
		local px, py = ax, ay
		if by > ay then px, py = bx, by end
		for y = math.min(ay, by) + first, math.max(ay, by) do
			local k = py - y
			add(px - 1 + k, y, 114)
			add(px + k, y, 113)
			add(px + 1 + k, y, 112)
			add(px + 2 + k, y, 115)
		end
	end
	return cells, dir
end

local function placePole(x, y, dir)
	local d = DelHeat.POLE_DIRS[dir]
	for level, index in ipairs({ d.base, d.mid, d.arm }) do
		local square = levelSquare(x, y, level - 1)
		if square then
			addObject(square, DelHeat.POLE_TILESET .. tostring(index), "DelHeatPole", true)
			square:RecalcProperties()
		end
	end
end

local function removePole(x, y)
	for level = 0, 2 do
		removeMarked(getCell():getGridSquare(x, y, level), "DelHeatPole", true)
	end
end

local function removeWire(s, key)
	local a, b = wireEnds(key)
	local ax, ay = unpoleKey(a)
	local bx, by = unpoleKey(b)
	local cells = ax and bx and wireCells(ax, ay, bx, by, true)
	for _, cell in ipairs(cells or {}) do
		removeMarked(getCell():getGridSquare(cell.x, cell.y, DelHeat.POLE_LAMP_Z), "DelHeatWire", key)
	end
	s.wires[key] = nil
end

local function giveItem(player, fullType)
	local item = instanceItem(fullType)
	if not item then return end
	local inventory = player:getInventory()
	inventory:AddItem(item)
	sendAddItemToContainer(inventory, item)
end

local function takeItems(player, fullType, count)
	local items = DelHeat.itemsOf(player, fullType)
	if items:size() < count then return false end
	for i = 0, count - 1 do
		local item = items:get(i)
		local container = item:getContainer() or player:getInventory()
		player:removeFromHands(item)
		container:DoRemoveItem(item)
		sendRemoveItemFromContainer(container, item)
	end
	return true
end

-- A pole goes on a free ground square: a floor, no water, nothing solid, no
-- car, no pipe of ours.
local function freeForPole(s, square, x, y)
	if not square:getFloor() or DelHeat.isWater(square) then return false end
	if square:isSolid() or square:isSolidTrans() or square:getVehicleContainer() then return false end
	if s.nodes and s.nodes[DelHeat.key(x, y, 0)] then return false end
	return true
end

function Commands.polePlace(player, args)
	local x, y, key = poleArgs(args)
	local dir = DelHeat.POLE_DIRS[tostring(args.dir)] and tostring(args.dir)
	if not x or not dir then return end
	local s = state()
	local square = getCell():getGridSquare(x, y, 0)
	if not square then
		notify(player, "IGUI_DelHeat_NotLoaded")
		return
	end
	if isPole(s, key) or not freeForPole(s, square, x, y) then
		notify(player, "IGUI_DelHeat_Occupied")
		return
	end
	local who = workerOf(player, x, y)
	if not who then return end
	if who == "player" then
		if DelHeat.countOf(player, DelHeat.POWER_TOOL) < 1 then
			notify(player, "IGUI_DelHeat_NeedHammer")
			return
		end
		if not takeItems(player, DelHeat.POLE_ITEM, 1) then
			notify(player, "IGUI_DelHeat_NeedItem")
			return
		end
	end
	placePole(x, y, dir)
	s.myPoles[key] = { dir = dir, by = player:getUsername() }
	s.poles[key] = s.poles[key] or { by = player:getUsername() }
	changed(s)
	notify(player, "IGUI_DelHeat_PolePlaced")
	log("Power: " .. player:getUsername() .. " put up a pole (" .. dir .. ") at " .. key)
end

function Commands.poleRemove(player, args)
	local x, y, key = poleArgs(args)
	if not x then return end
	local s = state()
	if not s.myPoles[key] then
		notify(player, "IGUI_DelHeat_PoleMapOne")
		return
	end
	local who = workerOf(player, x, y)
	if not who then return end
	if who == "player" and DelHeat.countOf(player, DelHeat.POWER_TOOL) < 1 then
		notify(player, "IGUI_DelHeat_NeedHammer")
		return
	end
	local gone = {}
	for wkey, _ in pairs(s.wires) do
		local a, b = wireEnds(wkey)
		if a == key or b == key then table.insert(gone, wkey) end
	end
	for _, wkey in ipairs(gone) do
		removeWire(s, wkey)
	end
	removePole(x, y)
	setLamp(x, y, nil)
	s.myPoles[key] = nil
	s.poles[key] = nil
	changed(s)
	if who == "player" then giveItem(player, DelHeat.POLE_ITEM) end
	notify(player, "IGUI_DelHeat_PoleRemoved")
	log("Power: " .. player:getUsername() .. " took down the pole " .. key .. " and " .. #gone .. " wires")
end

local function wireArgs(args)
	local ax, ay, bx, by = tonumber(args.ax), tonumber(args.ay), tonumber(args.bx), tonumber(args.by)
	if not ax or not ay or not bx or not by then return nil end
	ax, ay, bx, by = math.floor(ax), math.floor(ay), math.floor(bx), math.floor(by)
	return ax, ay, bx, by, poleKey(ax, ay), poleKey(bx, by)
end

-- The map's own wire between two map poles.
local function mapLinked(a, b)
	local ia, ib = indexOf[a], indexOf[b]
	if not ia or not ib then return false end
	for _, other in ipairs(linked[ia]) do
		if other == ib then return true end
	end
	return false
end

-- The player stands at b, the pole clicked second.
function Commands.wireLink(player, args)
	local ax, ay, bx, by, a, b = wireArgs(args)
	if not ax then return end
	local s = state()
	if not isPole(s, a) or not isPole(s, b) then
		notify(player, "IGUI_DelHeat_PoleUnknown")
		return
	end
	local cells, dir = wireCells(ax, ay, bx, by)
	if not cells then
		notify(player, "IGUI_DelHeat_WireLine")
		return
	end
	local _, length = DelHeat.wireDir(ax, ay, bx, by)
	if length > DelHeat.WIRE_SPAN then
		notify(player, "IGUI_DelHeat_WireTooLong", DelHeat.WIRE_SPAN)
		return
	end
	local key = wireKey(a, b)
	if s.wires[key] or mapLinked(a, b) then
		notify(player, "IGUI_DelHeat_WireAlready")
		return
	end
	local who = workerOf(player, bx, by)
	if not who then return end
	-- Every square of the wire, made where it is in the air; none missing.
	local squares = {}
	for i, cell in ipairs(cells) do
		squares[i] = levelSquare(cell.x, cell.y, DelHeat.POLE_LAMP_Z)
		if not squares[i] then
			notify(player, "IGUI_DelHeat_NotLoaded")
			return
		end
	end
	local count = DelHeat.wiresFor(length)
	if who == "player" and not takeItems(player, DelHeat.POLE_WIRE, count) then
		notify(player, "IGUI_DelHeat_WireNeed", count)
		return
	end
	for i, cell in ipairs(cells) do
		addObject(squares[i], cell.sprite, "DelHeatWire", key)
	end
	s.wires[key] = { by = player:getUsername() }
	s.poles[a] = s.poles[a] or { by = player:getUsername() }
	s.poles[b] = s.poles[b] or { by = player:getUsername() }
	changed(s)
	local net = netOfPole(s, b)
	notify(player, "IGUI_DelHeat_WireLaid", length, net and net.poles or 2)
	log("Power: " .. player:getUsername() .. " strung a wire " .. key .. " (" .. dir .. ", " .. length .. " cells)")
end

function Commands.wireUnlink(player, args)
	local ax, ay, bx, by, a, b = wireArgs(args)
	if not ax then return end
	local s = state()
	local key = wireKey(a, b)
	if not s.wires[key] then
		notify(player, "IGUI_DelHeat_WireNone")
		return
	end
	local who = workerOf(player, bx, by)
	if not who then return end
	local _, length = DelHeat.wireDir(ax, ay, bx, by)
	removeWire(s, key)
	changed(s)
	if who == "player" then
		for _ = 1, DelHeat.wiresFor(length or 1) do giveItem(player, DelHeat.POLE_WIRE) end
	end
	notify(player, "IGUI_DelHeat_WireRemoved")
	log("Power: " .. player:getUsername() .. " took down the wire " .. key)
end

-- Admin test view (DH_PowerView): the connected poles around the player.
function Commands.polesNear(player, args)
	if not DelHeat.isAdmin(player) then return end
	local s = state()
	local px, py = math.floor(player:getX()), math.floor(player:getY())
	local radius = math.min(80, math.max(10, math.floor(tonumber(args.radius) or 40)))
	local list = {}
	for key, pole in pairs(s.poles) do
		local x, y = unpoleKey(key)
		if x and math.abs(x - px) <= radius and math.abs(y - py) <= radius then
			table.insert(list, { x = x, y = y, on = polePowered(s, key), source = pole.source == true })
		end
	end
	reply(player, "polesNear", { list = list })
end

function Commands.poleInfo(player, args)
	local x, y, key = poleArgs(args)
	if not x then return end
	local s = state()
	local pole = s.poles[key]
	local out = { x = x, y = y, known = indexOf[key] ~= nil or s.myPoles[key] ~= nil, connected = pole ~= nil,
		mine = s.myPoles[key] ~= nil }
	if pole then
		local net = netOfPole(s, key)
		out.by, out.source = pole.by, pole.source == true
		out.poles, out.sources = net and net.poles or 1, (net and net.sources or 0) + (net and net.stations or 0)
		out.powered = netPowered(net)
		out.tripped = net ~= nil and net.tripped == true
	end
	reply(player, "poleInfo", out)
end

-- ---------------------------------------------------------------------------
-- Time and events
-- ---------------------------------------------------------------------------

local function everyTenMinutes()
	refreshLamps(state())
end

local function onInitGlobalModData()
	state()
	gridDirty = true
end

Events.OnInitGlobalModData.Add(onInitGlobalModData)
Events.EveryTenMinutes.Add(everyTenMinutes)

local function onClientCommand(module, command, player, args)
	if module ~= MODULE then return end
	local handler = Commands[command]
	if not handler then return end
	handler(player, args or {})
end
Events.OnClientCommand.Add(onClientCommand)
