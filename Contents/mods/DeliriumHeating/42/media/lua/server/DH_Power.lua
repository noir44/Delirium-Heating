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
-- State, in the network's ModData "DelHeat_State":
--   poles = { ["x,y"] = { by = username, source = true | nil } }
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
	if type(s.poles) ~= "table" then s.poles = {} end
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

-- netOf["x,y"] = network id; nets[id] = { poles, sources }
local grid = { netOf = {}, nets = {} }
local gridDirty = true

local function compute(s)
	if not gridDirty then return grid end
	local netOf, nets = {}, {}
	local id = 0
	for key, _ in pairs(s.poles) do
		if not netOf[key] then
			id = id + 1
			local net = { poles = 0, sources = 0 }
			nets[id] = net
			netOf[key] = id
			local stack = { key }
			while #stack > 0 do
				local current = table.remove(stack)
				net.poles = net.poles + 1
				if s.poles[current].source then net.sources = net.sources + 1 end
				local index = indexOf[current]
				for _, other in ipairs(index and linked[index] or {}) do
					local otherKey = keyOf[other]
					if s.poles[otherKey] and not netOf[otherKey] then
						netOf[otherKey] = id
						table.insert(stack, otherKey)
					end
				end
			end
		end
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

local function polePowered(s, key)
	local net = netOfPole(s, key)
	return net ~= nil and net.sources > 0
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
	local index = indexOf[key]
	if not index or not s.poles[key] then return nil end
	return DelHeat.lampSprite(variantOf[index], polePowered(s, key))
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

-- The nearest connected pole within PANEL_REACH of a panel: key, distance.
local function poleNear(s, x, y)
	local best, bestDist
	for key, _ in pairs(s.poles) do
		local px, py = unpoleKey(key)
		if px then
			local dist = math.max(math.abs(px - x), math.abs(py - y))
			if dist <= DelHeat.PANEL_REACH and (not bestDist or dist < bestDist
				or (dist == bestDist and polePowered(s, key) and not polePowered(s, best))) then
				best, bestDist = key, dist
			end
		end
	end
	return best, bestDist
end

-- A panel at x, y, z has power: a powered connected pole within reach.
function DelHeat.panelPowered(x, y, z)
	local s = state()
	local px, py = math.floor(x), math.floor(y)
	for key, _ in pairs(s.poles) do
		local qx, qy = unpoleKey(key)
		if qx and math.max(math.abs(qx - px), math.abs(qy - py)) <= DelHeat.PANEL_REACH and polePowered(s, key) then
			return true
		end
	end
	return false
end

-- For the panel's window: the pole it would take its power from.
function DelHeat.panelFeed(x, y, z)
	local s = state()
	local key, dist = poleNear(s, math.floor(x), math.floor(y))
	if not key then return nil end
	local net = netOfPole(s, key)
	return { pole = key, dist = dist, powered = net ~= nil and net.sources > 0, poles = net and net.poles or 0 }
end

-- After a change: lamps, and the panels' generators on or off.
local function changed(s)
	gridDirty = true
	refreshLamps(s)
	if DelHeat.refreshPanels then DelHeat.refreshPanels() end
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
	if not indexOf[key] then
		notify(player, "IGUI_DelHeat_PoleUnknown")
		return
	end
	local s = state()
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
	local out = { x = x, y = y, known = indexOf[key] ~= nil, connected = pole ~= nil }
	if pole then
		local net = netOfPole(s, key)
		out.by, out.source = pole.by, pole.source == true
		out.poles, out.sources = net and net.poles or 1, net and net.sources or 0
		out.powered = out.sources > 0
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
