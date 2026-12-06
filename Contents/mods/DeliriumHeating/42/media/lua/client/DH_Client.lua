-- Delirium Heating - client: the heat sources at the hot radiators, the
-- server's replies and the context menus. A thing of the heating opens its
-- window (ISUI/DH_Window.lua); a part is put down with the placement cursor
-- (server/DH_Cursor.lua), started from the part in the inventory or from
-- "Heating" on the ground.

if isServer() then return end

require "ISUI/ISToolTip"
require "DH_Shared"
require "TimedActions/DH_LoadFuelAction"
require "TimedActions/DH_BuildAction"
require "ISUI/DH_Window"

local MODULE = DelHeat.MODULE
local PIPE, PUMP, INLET = DelHeat.PIPE, DelHeat.PUMP, DelHeat.INLET
local RADIATOR, BOILER, INTAKE = DelHeat.RADIATOR, DelHeat.BOILER, DelHeat.INTAKE

function DelHeat.send(command, args)
	local player = getPlayer()
	if not player then return end
	sendClientCommand(player, MODULE, command, args or {})
end

-- ---------------------------------------------------------------------------
-- What the server told us. A connect-time request can be lost (see
-- E:\mods\CLAUDE.md), so it is asked again until an answer arrives.
-- ---------------------------------------------------------------------------

-- levels = { ["x,y,z"] = 0..LEVELS } for every radiator a heat unit serves;
-- status = { boilers = { [anchor] = { facing, fuel, water, temp, on, load, supply } },
--            pumps = { [cell] = works }, intakes = { [anchor] = works },
--            inlets = { [cell] = true }, taps = { [cell] = { fed, water } },
--            closed = { [radiator] = true } (its valve shut) }
local levels = {}
local status = { boilers = {}, pumps = {}, intakes = {}, inlets = {}, taps = {}, turbines = {}, stores = {}, sites = {}, closed = {} }
local received = false

local function request()
	if received then return end
	DelHeat.send("sync")
end

-- ---------------------------------------------------------------------------
-- Heat: one IsoHeatSource per hot radiator, as a vanilla fireplace has.
-- The cell throws away the sources outside the loaded area on its own
-- (IsoCell.updateHeatSources), so they are put back every game minute.
-- ---------------------------------------------------------------------------

local sources = {}

local function dropSource(key)
	local source = sources[key]
	if not source then return end
	getCell():removeHeatSource(source)
	sources[key] = nil
end

local function refreshHeat()
	local cell = getCell()
	if not cell then return end
	local full, radius = DelHeat.radiatorTemp(), DelHeat.radiatorRadius()
	for key, _ in pairs(sources) do
		if (levels[key] or 0) <= 0 then dropSource(key) end
	end
	for key, level in pairs(levels) do
		if level > 0 then
			local temp = math.floor(full * level / DelHeat.LEVELS + 0.5)
			local source = sources[key]
			if not source then
				local x, y, z = DelHeat.unkey(key)
				if x then
					source = IsoHeatSource.new(x, y, z, radius, temp)
					sources[key] = source
				end
			end
			if source then
				source:setTemperature(temp)
				source:setRadius(radius)
				-- Adding twice only logs an error; take it out first.
				cell:removeHeatSource(source)
				if source:isInBounds() then cell:addHeatSource(source) end
			end
		end
	end
end

local function everyMinute()
	request()
	refreshHeat()
	DH_Window.ask()
end

Events.OnGameStart.Add(request)
Events.OnCreatePlayer.Add(function() request() end)
Events.EveryOneMinute.Add(everyMinute)

-- ---------------------------------------------------------------------------
-- Server replies
-- ---------------------------------------------------------------------------

local Replies = {}

local function halo(text)
	local player = getPlayer()
	if player then player:setHaloNote(text, 255, 255, 255, 300) end
end

function Replies.notify(args)
	if type(args.key) ~= "string" then return end
	local arg1, arg2 = args.arg1, args.arg2
	-- An argument may itself be a translation key (why a pipe run stopped).
	if type(arg2) == "string" and string.sub(arg2, 1, 5) == "IGUI_" then arg2 = getText(arg2) end
	if arg2 ~= nil then
		halo(getText(args.key, tostring(arg1), tostring(arg2)))
	elseif arg1 ~= nil then
		halo(getText(args.key, tostring(arg1)))
	else
		halo(getText(args.key))
	end
end

function Replies.heat(args)
	if type(args.levels) ~= "table" then return end
	levels = {}
	for key, level in pairs(args.levels) do
		levels[key] = tonumber(level) or 0
	end
	received = true
	refreshHeat()
end

-- Sent after every change of the network or of a boiler: the open window
-- asks for its thing again.
function Replies.status(args)
	status = {}
	for _, name in ipairs({ "boilers", "pumps", "intakes", "inlets", "taps", "turbines", "stores", "sites", "closed" }) do
		status[name] = type(args[name]) == "table" and args[name] or {}
	end
	DH_Window.ask()
end

function Replies.info(args)
	DH_Window.onInfo(args)
end

-- Something of the open window changed for this player only (a site).
function Replies.refresh()
	DH_Window.ask()
end

-- The connected poles around, for the admin's power view.
function Replies.polesNear(args)
	if DH_PowerView and DH_PowerView.onPoles then DH_PowerView.onPoles(args.list) end
end

-- The network of a vanilla utility pole (DH_Power.lua).
function Replies.poleInfo(args)
	if not args.connected then
		halo(getText(args.known and "IGUI_DelHeat_PoleNotConnected" or "IGUI_DelHeat_PoleUnknown"))
		return
	end
	halo(getText(args.powered and "IGUI_DelHeat_PoleNetOn" or "IGUI_DelHeat_PoleNetOff",
		tostring(args.poles or 1), tostring(args.sources or 0)))
end

local function onServerCommand(module, command, args)
	if module ~= MODULE then return end
	local handler = Replies[command]
	if handler then handler(args or {}) end
end
Events.OnServerCommand.Add(onServerCommand)

-- Squares in the air that the server made for our things (a wire's level 2,
-- a pipe a level up) came out as a black band until the chunk was loaded
-- again (user's screenshots, 2026-12-02): the chunk's lighting and its
-- cached picture of the level knew nothing of them. When such an object
-- arrives (AddItemToMapPacket fires OnObjectAdded on the client), the chunk
-- is asked for both again, once a tick.
local REDO = 32 + 512 + 1024   -- FBORenderChunk DIRTY_LIGHTING | DIRTY_CREATE | DIRTY_REDRAW
local redo = {}
local redoAny = false

local function ours(name)
	return name ~= nil and (string.sub(name, 1, #DelHeat.POLE_TILESET) == DelHeat.POLE_TILESET
		or string.sub(name, 1, #DelHeat.TILESET) == DelHeat.TILESET)
end

local function onObjectAdded(object)
	local square = object and object.getSquare and object:getSquare()
	if not square or square:getZ() < 1 then return end
	local sprite = object:getSprite()
	if not ours(sprite and sprite:getName()) then return end
	local chunk = square:getChunk()
	if chunk then
		redo[chunk] = true
		redoAny = true
	end
end

local function redoChunks()
	if not redoAny then return end
	for chunk, _ in pairs(redo) do
		chunk:checkLightingLater_AllPlayers_AllLevels()
		chunk:invalidateRenderChunkLevels(REDO)
	end
	redo = {}
	redoAny = false
end
Events.OnObjectAdded.Add(onObjectAdded)
Events.OnTick.Add(redoChunks)

-- ---------------------------------------------------------------------------
-- Tooltips of the context menu: the short state of a thing.
-- ---------------------------------------------------------------------------

local RED = " <RGB:1,0.4,0.4> "
local GREEN = " <RGB:0.5,1,0.5> "
local WHITE = " <RGB:1,1,1> "

local function tooltip(lines)
	local tip = ISToolTip:new()
	tip:initialise()
	tip:setVisible(false)
	tip.description = table.concat(lines, " <LINE> ")
	return tip
end

-- Power on any loaded cell of the mill node stands for (the server checks
-- it again when the pipes are made).
function DelHeat.millPoweredHere(node)
	for dy = 0, DelHeat.MILL_SIZE.h - 1 do
		for dx = 0, DelHeat.MILL_SIZE.w - 1 do
			local square = getCell():getGridSquare(node.x + dx, node.y + dy, node.z)
			if square and (square:haveElectricity() or square:hasGridPower()) then return true end
		end
	end
	return false
end

local function number1(value)
	return tostring(math.floor((tonumber(value) or 0) * 10 + 0.5) / 10)
end

local function boilerLines(record)
	if not record then return { getText("IGUI_DelHeat_NoData") } end
	local lines = {}
	local fuel, water = tonumber(record.fuel) or 0, tonumber(record.water) or 0
	if not record.on then
		table.insert(lines, getText("IGUI_DelHeat_Off"))
	elseif water <= 0 then
		table.insert(lines, RED .. getText("IGUI_DelHeat_OutOfWater"))
	elseif fuel <= 0 then
		table.insert(lines, RED .. getText("IGUI_DelHeat_OutOfFuel"))
	else
		table.insert(lines, GREEN .. getText("IGUI_DelHeat_Burning"))
	end
	table.insert(lines, WHITE .. getText("IGUI_DelHeat_Temp", tostring(record.temp or 0)))
	table.insert(lines, getText("IGUI_DelHeat_Fuel", number1(fuel), tostring(DelHeat.fuelCapacity())))
	table.insert(lines, getText("IGUI_DelHeat_Water", tostring(water), tostring(DelHeat.waterCapacity())))
	local load, max = tonumber(record.load) or 0, tonumber(record.max) or 0
	if max > 0 then
		table.insert(lines, (load > max and RED or WHITE) .. getText("IGUI_DelHeat_BoilerLoad", number1(load), number1(max)))
	end
	return lines
end

-- nil for a plain pipe.
local function infoLines(node)
	if node.kind == BOILER then return boilerLines(status.boilers[node.key]) end
	if node.kind == DelHeat.STORE then
		local store = status.stores[node.key]
		if not store then return nil end
		return { getText("IGUI_DelHeat_StoreFuel", number1(store.fuel or 0), tostring(DelHeat.storeCapacity())) }
	end
	if node.kind == DelHeat.TURBINE then
		local turbine = status.turbines[node.key]
		if not turbine then return nil end
		return { turbine.running and (GREEN .. getText("IGUI_DelHeat_TurbineRuns"))
			or (RED .. getText(turbine.fed and "IGUI_DelHeat_TurbineCold" or "IGUI_DelHeat_TurbineNoSteam")) }
	end
	if node.kind == RADIATOR then
		if status.closed[node.key] then return { getText("IGUI_DelHeat_ValveIsClosed") } end
		local level = levels[node.key]
		if level == nil then return { RED .. getText("IGUI_DelHeat_RadiatorDry") } end
		if level <= 0 then return { getText("IGUI_DelHeat_RadiatorCold") } end
		return { GREEN .. getText("IGUI_DelHeat_RadiatorHot", tostring(math.floor(level * 100 / DelHeat.LEVELS + 0.5))) }
	end
	if node.kind == PUMP then
		if status.pumps[node.key] then return { GREEN .. getText("IGUI_DelHeat_Works") } end
		return { RED .. getText("IGUI_DelHeat_PumpNoPower") }
	end
	if node.kind == INTAKE then
		if status.intakes[node.key] then return { GREEN .. getText("IGUI_DelHeat_Works") } end
		return { RED .. getText("IGUI_DelHeat_IntakeNoPower") }
	end
	if node.kind == INLET then
		if status.inlets[node.key] then return { GREEN .. getText("IGUI_DelHeat_InletFed") } end
		return { RED .. getText("IGUI_DelHeat_InletDry") }
	end
	if node.kind == DelHeat.PANEL then
		local square = getCell():getGridSquare(node.x, node.y, node.z)
		if square and (square:haveElectricity() or square:hasGridPower()) then return { GREEN .. getText("IGUI_DelHeat_Works") } end
		return { RED .. getText("IGUI_DelHeat_PanelOff") }
	end
	if node.kind == DelHeat.MILL then
		if DelHeat.millPoweredHere(node) then return { GREEN .. getText("IGUI_DelHeat_Works") } end
		return { RED .. getText("IGUI_DelHeat_MillNoPower") }
	end
	if node.kind == DelHeat.TAP then
		local tap = status.taps[node.key]
		if not tap then return nil end
		local tank = getText("IGUI_DelHeat_TapTank", tostring(tap.water or 0), tostring(math.floor(DelHeat.tapCapacity())))
		if tap.fed then return { GREEN .. getText("IGUI_DelHeat_TapFed"), tank } end
		return { RED .. getText("IGUI_DelHeat_TapDry"), tank }
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Fuel in the player's inventory, bags included.
-- ---------------------------------------------------------------------------

-- { { name, ids = {...}, units }, ... } by item type, and all ids.
-- accept: the fuel classes the thing takes (DelHeat.fuelAccept), nil: all.
function DelHeat.fuelGroups(player, accept)
	local fuelTable = DelHeat.fuelTable()
	local items = player:getInventory():getAllEvalRecurse(function(item)
		return DelHeat.fuelValue(item, fuelTable, accept) ~= nil
	end)
	local groups, byType, all = {}, {}, {}
	for i = 0, items:size() - 1 do
		local item = items:get(i)
		local units = DelHeat.fuelValue(item, fuelTable, accept)
		local fullType = item:getFullType()
		local group = byType[fullType]
		if not group then
			group = { name = item:getDisplayName(), ids = {}, units = 0 }
			byType[fullType] = group
			table.insert(groups, group)
		end
		table.insert(group.ids, item:getID())
		table.insert(all, item:getID())
		group.units = group.units + units
	end
	return groups, all
end

-- Walks up to the boiler and throws the items in.
function DelHeat.loadFuel(player, node, square, ids)
	if luautils.walkAdj(player, square, true) then
		ISTimedActionQueue.add(DH_LoadFuelAction:new(player, node, ids))
	end
end

-- ---------------------------------------------------------------------------
-- Building. An admin's command goes straight to the server; a player walks
-- up and works for a while first (the server checks the rights, the tool,
-- the item and the distance again).
-- ---------------------------------------------------------------------------

DelHeat.TIME = { pipe = 80, radiator = 200, inlet = 250, pump = 300, intake = 500, boiler = 800, support = 150,
	tap = 250, coldpipe = 80, mill = 600, panel = 200, steamboiler = 800, turbine = 800,
	petroltank = 400, gastank = 400, coalfeeder = 400, site = 300 }
-- The parts in the order the menu shows them.
DelHeat.PARTS = { "pipe", "coldpipe", "support", "radiator", "inlet", "tap", "pump", "intake", "boiler", "mill", "panel", "steamboiler", "turbine",
	"petroltank", "gastank", "coalfeeder" }

-- cells: where the work is ({ x, y, z }), best first - the cell built on,
-- or the two ends of a run. noTool: work that takes no pipe wrench (the mill).
function DelHeat.act(player, cells, command, args, time, noTool)
	if DelHeat.isAdmin(player) then
		DelHeat.send(command, args)
		return
	end
	local pz = math.floor(player:getZ())
	-- A floor to walk up to: the cell itself, or the one right under (over)
	-- a pipe of the next level.
	for _, cell in ipairs(cells) do
		if math.abs(cell.z - pz) <= 1 then
			local stand = getCell():getGridSquare(cell.x, cell.y, pz)
			if stand and stand:getFloor() and not DelHeat.isWater(stand) and luautils.walkAdj(player, stand, true) then
				ISTimedActionQueue.add(DH_BuildAction:new(player, command, args, time, cell, noTool))
				return
			end
		end
	end
	-- Nothing to walk on (a pipe out in the air): from where the player stands.
	for _, cell in ipairs(cells) do
		local dx, dy = cell.x + 0.5 - player:getX(), cell.y + 0.5 - player:getY()
		if math.abs(cell.z - pz) <= 1 and dx * dx + dy * dy <= DelHeat.BUILD_REACH * DelHeat.BUILD_REACH then
			ISTimedActionQueue.add(DH_BuildAction:new(player, command, args, time, cell, noTool))
			return
		end
	end
	player:setHaloNote(getText("IGUI_DelHeat_ComeCloser"), 255, 255, 255, 300)
end

-- nil when this player may take the part apart, otherwise a translation
-- key. The server asks the same.
function DelHeat.whyNotDismantle(player, name)
	if DelHeat.isAdmin(player) then return nil end
	if not DelHeat.playersBuild() then return "IGUI_DelHeat_NoRights" end
	local activity = DelHeat.activityOf(name)
	if activity and not DelHeat.isService(player, activity) then return DelHeat.notServiceKey(name) end
	if not DelHeat.hasTool(player) then return "IGUI_DelHeat_NeedTool" end
	return nil
end

-- The same for building it; "unpipe" is taking pipes off with the cursor.
function DelHeat.whyNotBuild(player, name)
	if name == "unpipe" then return DelHeat.whyNotDismantle(player, "pipe") end
	local why = DelHeat.whyNotDismantle(player, name)
	if why then return why end
	if not DelHeat.isAdmin(player) and DelHeat.countOf(player, DelHeat.ITEM[name]) <= 0 then
		return "IGUI_DelHeat_NeedItem"
	end
	return nil
end

-- hall: the power company a house panel is put up for.
local function startCursor(player, name, hall)
	DH_Cursor.start(player, name, nil, hall)
end

local function startSite(player, name)
	DH_Cursor.start(player, name, true)
end

local function disable(option, key)
	option.notAvailable = true
	option.toolTip = tooltip({ getText(key) })
end

-- ---------------------------------------------------------------------------
-- The context menu. A player's work is on the top level (the thing clicked,
-- the pole, "Utilities" with the parts he carries); the admin's tools go to
-- Delirium -> Utilities -> Heating / Water supply / Electricity.
-- ---------------------------------------------------------------------------

DelHeat.SECTIONS = { "heat", "water", "power" }
-- The sections a part belongs to: the pump, the support and the pipe mill
-- serve both kinds of pipe.
local HEAT, WATER, POWER = { heat = true }, { water = true }, { power = true }
local BOTH = { heat = true, water = true }
DelHeat.PART_SECTIONS = {
	pipe = HEAT, radiator = HEAT, inlet = HEAT, boiler = HEAT,
	coldpipe = WATER, tap = WATER, intake = WATER,
	pump = BOTH, support = BOTH, mill = BOTH,
	panel = POWER, steamboiler = POWER, turbine = POWER, petroltank = POWER, gastank = POWER, coalfeeder = POWER,
}

-- The "Delirium" entry: one for every Delirium mod, taken over when another
-- one has added it already.
local function deliriumMenu(context)
	local option = context:getOptionFromName("Delirium")
	if option and option.subOption then
		local sub = context:getSubMenu(option.subOption)
		if sub then return sub end
	end
	option = context:addOption("Delirium")
	local sub = ISContextMenu:getNew(context)
	context:addSubMenu(option, sub)
	return sub
end

local function subMenu(menu, title, tipText)
	local option = menu:addOption(title)
	if tipText then option.toolTip = tooltip({ tipText }) end
	local sub = ISContextMenu:getNew(menu)
	menu:addSubMenu(option, sub)
	return sub
end

-- "Place": the parts of the section the player carries (an admin: all of
-- them), each starting the placement cursor.
local function hallTitle(entry)
	if DelEcon.hallName then return DelEcon.hallName(entry.hall) end
	return entry.hall.name ~= "" and entry.hall.name or entry.id
end

-- One "place" option. A house panel is put up for a power company: the
-- only one the player works for straight away, a submenu of them for several.
local function placeOption(menu, player, name, title)
	title = title or getText("IGUI_DelHeat_Kind_" .. name)
	local why = DelHeat.whyNotBuild(player, name)
	local halls = name == "panel" and DelHeat.powerHalls(player) or {}
	if #halls > 1 then
		local sub = subMenu(menu, title, getText("IGUI_DelHeat_PanelPickHall"))
		for _, entry in ipairs(halls) do
			local option = sub:addOption(hallTitle(entry), player, startCursor, name, entry.id)
			if why then disable(option, why) end
		end
		return
	end
	local option = menu:addOption(title, player, startCursor, name, halls[1] and halls[1].id or nil)
	if why then disable(option, why) end
end

local function placeOptions(menu, player, names)
	for _, name in ipairs(names) do
		placeOption(menu, player, name)
	end
end

local function placeMenu(menu, player, names)
	placeOptions(subMenu(menu, getText("IGUI_DelHeat_PlaceMenu")), player, names)
end

-- "Lay out a construction site": the big structures of the section.
local function siteMenu(menu, player, names)
	local sub = subMenu(menu, getText("IGUI_DelHeat_SiteMenu"), getText("IGUI_DelHeat_SiteMenuTip"))
	for _, name in ipairs(names) do
		local option = sub:addOption(getText("IGUI_DelHeat_Kind_" .. name), player, startSite, name)
		local why = DelHeat.whyNotDismantle(player, name)
		if why then disable(option, why) end
	end
end

-- ---------------------------------------------------------------------------
-- Vanilla utility poles: connect, disconnect, the network (DH_Power.lua)
-- ---------------------------------------------------------------------------

-- The pole among the clicked objects: x, y of its base, or nil.
local function poleClicked(worldobjects)
	for _, object in ipairs(worldobjects) do
		if DelHeat.polePartLevel(object) then
			local square = object:getSquare()
			if square then return square:getX(), square:getY() end
		end
	end
	return nil
end

local function whyNotConnect(player)
	if DelHeat.isAdmin(player) then return nil end
	if not DelHeat.playersBuild() then return "IGUI_DelHeat_NoRights" end
	if not DelHeat.isService(player, DelHeat.POWER_ACTIVITY) then return "IGUI_DelHeat_NotPowerService" end
	return nil
end

local function poleWork(player, x, y, command)
	DelHeat.act(player, { { x = x, y = y, z = 0 } }, command, { x = x, y = y }, DelHeat.POLE_TIME, true)
end

-- The pole a wire is being strung from (client side, until the second
-- pole is picked or the player cancels).
local wireFrom = nil

local function wireStart(player, x, y)
	wireFrom = { x = x, y = y }
	player:setHaloNote(getText("IGUI_DelHeat_WirePickSecond", tostring(DelHeat.WIRE_SPAN)), 255, 255, 255, 400)
end

local function wireCancel(player)
	wireFrom = nil
end

local function wireWork(player, x, y, command)
	local from = wireFrom
	if not from then return end
	wireFrom = nil
	DelHeat.act(player, { { x = x, y = y, z = 0 } }, command,
		{ ax = from.x, ay = from.y, bx = x, by = y }, DelHeat.WIRE_TIME, true)
end

local function wireOptions(sub, player, x, y, why)
	if not wireFrom then
		local option = sub:addOption(getText("IGUI_DelHeat_WireFrom"), player, wireStart, x, y)
		if why then disable(option, why) end
		return
	end
	if wireFrom.x == x and wireFrom.y == y then
		sub:addOption(getText("IGUI_DelHeat_WireCancel"), player, wireCancel)
		return
	end
	local dir, length = DelHeat.wireDir(wireFrom.x, wireFrom.y, x, y)
	local need = length and DelHeat.wiresFor(length) or 0
	local option = sub:addOption(getText("IGUI_DelHeat_WireTo", tostring(length or 0), tostring(need)),
		player, wireWork, x, y, "wireLink")
	if why then
		disable(option, why)
	elseif not dir then
		disable(option, "IGUI_DelHeat_WireLine")
	elseif length > DelHeat.WIRE_SPAN then
		option.notAvailable = true
		option.toolTip = tooltip({ getText("IGUI_DelHeat_WireTooLong", tostring(DelHeat.WIRE_SPAN)) })
	elseif not DelHeat.isAdmin(player) and DelHeat.countOf(player, DelHeat.POLE_WIRE) < need then
		option.notAvailable = true
		option.toolTip = tooltip({ getText("IGUI_DelHeat_WireNeed", tostring(need)) })
	end
	local off = sub:addOption(getText("IGUI_DelHeat_WireOff"), player, wireWork, x, y, "wireUnlink")
	if why then disable(off, why) end
	sub:addOption(getText("IGUI_DelHeat_WireCancel"), player, wireCancel)
end

local function poleMenu(menu, player, x, y)
	local lamp = DelHeat.poleLamp(x, y)
	local stateKey = not lamp and "IGUI_DelHeat_PoleStateNone"
		or (lamp.lit and "IGUI_DelHeat_PoleStateOn" or "IGUI_DelHeat_PoleStateOff")
	local sub = subMenu(menu, getText("IGUI_DelHeat_Pole"), getText(stateKey))
	local why = whyNotConnect(player)
	if not lamp then
		local option = sub:addOption(getText("IGUI_DelHeat_PoleConnect"), player, poleWork, x, y, "poleConnect")
		local whyConnect = why
		if not why and not DelHeat.isAdmin(player) and DelHeat.countOf(player, DelHeat.POLE_WIRE) < 1 then
			whyConnect = "IGUI_DelHeat_PoleNeedWire"
		end
		if whyConnect then
			disable(option, whyConnect)
		else
			option.toolTip = tooltip({ getText("IGUI_DelHeat_PoleConnectTip") })
		end
	else
		local option = sub:addOption(getText("IGUI_DelHeat_PoleDisconnect"), player, poleWork, x, y, "poleDisconnect")
		if why then disable(option, why) end
	end
	wireOptions(sub, player, x, y, why)
	sub:addOption(getText("IGUI_DelHeat_PoleNetwork"), "poleInfo", DelHeat.send, { x = x, y = y })
	-- Only a pole of our own comes down; the server says so for a map one.
	if DelHeat.isAdmin(player) or DelHeat.isService(player, DelHeat.POWER_ACTIVITY) then
		local option = sub:addOption(getText("IGUI_DelHeat_PoleRemove"), player, poleWork, x, y, "poleRemove")
		if why then disable(option, why) end
	end
	if lamp and DelHeat.isAdmin(player) then
		sub:addOption(getText("IGUI_DelHeat_PoleSource"), "poleSource", DelHeat.send, { x = x, y = y })
	end
end

-- nil when this player may put up a pole of his own, otherwise a
-- translation key (the server asks the same in polePlace).
function DelHeat.whyNotPolePlace(player)
	local why = whyNotConnect(player)
	if why or DelHeat.isAdmin(player) then return why end
	if DelHeat.countOf(player, DelHeat.POWER_TOOL) < 1 then return "IGUI_DelHeat_NeedHammer" end
	if DelHeat.countOf(player, DelHeat.POLE_ITEM) < 1 then return "IGUI_DelHeat_NeedItem" end
	return nil
end

local function poleCursor(player)
	DH_Cursor.start(player, "pole")
end

-- "Put up a utility pole": the cursor shows the pole, R turns its line.
local function polePlaceMenu(menu, player)
	local option = menu:addOption(getText("IGUI_DelHeat_PolePlace"), player, poleCursor)
	local why = DelHeat.whyNotPolePlace(player)
	if why then disable(option, why) end
end

-- ---------------------------------------------------------------------------
-- A petrol tank filled from a vehicle standing by it
-- ---------------------------------------------------------------------------

local function vehicleName(vehicle)
	local script = vehicle:getScript()
	return getText("IGUI_VehicleName" .. (script:getCarModelName() or script:getName()))
end

-- The petrol in the vehicles by the tank: { vehicle, part, litres }.
local function fuelVehicles(node)
	local size = DelHeat.sizeOf(DelHeat.STORE, node.facing)
	local reach = DelHeat.VEHICLE_REACH
	local seen, out = {}, {}
	for y = node.y - reach, node.y + size.h - 1 + reach do
		for x = node.x - reach, node.x + size.w - 1 + reach do
			local square = getCell():getGridSquare(x, y, node.z)
			local vehicle = square and square:getVehicleContainer()
			if vehicle and not seen[vehicle:getId()] then
				seen[vehicle:getId()] = true
				if DelHeat.distanceTo(node.x, node.y, size, vehicle:getX(), vehicle:getY()) <= reach then
					for i = 0, vehicle:getPartCount() - 1 do
						local part = vehicle:getPartByIndex(i)
						local content = part:isContainer() and part:getContainerContentType() or nil
						if content and DelHeat.VEHICLE_FUEL[content] and part:getContainerContentAmount() >= 0.1 then
							table.insert(out, { vehicle = vehicle, part = part, litres = part:getContainerContentAmount(),
								storage = content ~= "Gasoline" })
						end
					end
				end
			end
		end
	end
	return out
end

-- The litres of petrol a petrol tank still takes, as the last status says.
function DelHeat.petrolRoom(node)
	local perLitre = DelHeat.petrolPerLitre()
	if perLitre <= 0 then return 0 end
	local store = status.stores[node.key]
	return (DelHeat.storeCapacity() - (tonumber(store and store.fuel) or 0)) / perLitre
end

-- The valve of a radiator, turned at it (the server lets nobody do it in
-- somebody else's safehouse).
local function turnValve(player, node)
	local cell = { x = node.x, y = node.y, z = node.z }
	DelHeat.act(player, { cell }, "valve", cell, 30, true)
end

-- Litre by litre as at a gas pump (DH_PumpAction), stopped any time.
local function pumpVehicle(player, node, square, entry)
	local room = DelHeat.petrolRoom(node)
	local litres = math.min(entry.part:getContainerContentAmount(), room)
	if litres < 0.1 then
		local key = room < 0.1 and "IGUI_DelHeat_PumpFull" or "IGUI_DelHeat_PumpEmpty"
		player:setHaloNote(getText(key), 255, 255, 255, 300)
		return
	end
	if luautils.walkAdj(player, square, true) then
		ISTimedActionQueue.add(DH_PumpAction:new(player, node, square, entry.vehicle, entry.part, litres))
	end
end

local function pumpMenu(menu, player, node, square, list)
	for _, entry in ipairs(list) do
		local key = entry.storage and "IGUI_DelHeat_PumpFromTanker" or "IGUI_DelHeat_PumpFromTank"
		local option = menu:addOption(getText(key, vehicleName(entry.vehicle), number1(entry.litres)),
			player, pumpVehicle, node, square, entry)
		if DelHeat.petrolPerLitre() <= 0 then disable(option, "IGUI_DelHeat_PumpOff") end
	end
end

local function onFill(playerNum, context, worldobjects, test)
	if test then return end
	local player = getSpecificPlayer(playerNum)
	if not player or not worldobjects then return end
	-- The clicked squares: a device wins over a bare pipe.
	local square, node
	for _, object in ipairs(worldobjects) do
		local sq = object:getSquare()
		local found = DelHeat.nodeAt(sq)
		if sq and not square then square = sq end
		if found and (not node or (DelHeat.isPipeKind(node.kind) and not DelHeat.isPipeKind(found.kind))) then
			square, node = sq, found
		end
	end
	if not square then return end
	local admin = DelHeat.isAdmin(player)
	-- A house panel is a vanilla generator underneath: vanilla's "Generator"
	-- entry (info as of a petrol generator, plug, switch) has nothing to do
	-- with it - its own entry and window say all.
	for _, object in ipairs(worldobjects) do
		local info = DelHeat.parseSprite(object:getSprite() and object:getSprite():getName())
		if (node and node.kind == DelHeat.PANEL) or (info and info.kind == DelHeat.PANEL) then
			context:removeOptionByName(getText("ContextMenu_Generator"))
			break
		end
	end

	-- The player's work stays on the top level: the thing clicked, the pole,
	-- the parts carried, the sites of his organizations.
	-- The thing clicked: its window, with its state in the tooltip. A site is
	-- the part it is built for (the server's status says which).
	if node then
		local title = getText("IGUI_DelHeat_Kind_" .. DelHeat.nodeName(node))
		local name = node.kind == DelHeat.SITE and status.sites[node.key] or nil
		if name then title = getText("IGUI_DelHeat_SiteOf", getText("IGUI_DelHeat_Kind_" .. name)) end
		local option = context:addOption(title, player, DH_Window.open, node, square)
		local lines = infoLines(node)
		if lines then option.toolTip = tooltip(lines) end
		if node.kind == DelHeat.STORE and node.model == "petrol" then
			pumpMenu(context, player, node, square, fuelVehicles(node))
		end
		if node.kind == RADIATOR then
			local key = status.closed[node.key] and "IGUI_DelHeat_ValveOpen" or "IGUI_DelHeat_ValveClose"
			context:addOption(getText(key), player, turnValve, node)
		end
	end

	-- Utility poles: the one clicked, or a new one on the ground for a player
	-- carrying a pole (an admin puts one up from his own menu).
	local px, py = poleClicked(worldobjects)
	if px then
		poleMenu(context, player, px, py)
	elseif DelHeat.countOf(player, DelHeat.POLE_ITEM) > 0 then
		polePlaceMenu(context, player)
	end

	if not admin and DelHeat.playersBuild() then
		local names, sites = {}, {}
		for _, name in ipairs(DelHeat.PARTS) do
			if DelHeat.countOf(player, DelHeat.ITEM[name]) > 0 then table.insert(names, name) end
		end
		for _, name in ipairs(DelHeat.SITE_PARTS) do
			if DelHeat.isService(player, DelHeat.activityOf(name)) then table.insert(sites, name) end
		end
		local unpipe = DelHeat.isService(player) and DelHeat.hasTool(player)
		if #names > 0 or #sites > 0 or unpipe then
			local menu = subMenu(context, getText("IGUI_DelHeat_Menu"))
			placeOptions(menu, player, names)
			if #sites > 0 then siteMenu(menu, player, sites) end
			if unpipe then menu:addOption(getText("IGUI_DelHeat_RemovePipes"), player, startCursor, "unpipe") end
		end
	end
	if not admin then return end

	-- The admin's tools: Delirium -> Utilities -> Heating / Water supply /
	-- Electricity, every part and site of the section.
	local utilities = subMenu(deliriumMenu(context), getText("IGUI_DelHeat_Menu"))
	for _, section in ipairs(DelHeat.SECTIONS) do
		local menu = subMenu(utilities, getText("IGUI_DelHeat_Section_" .. section))
		local names, sites = {}, {}
		for _, name in ipairs(DelHeat.PARTS) do
			if DelHeat.PART_SECTIONS[name][section] then table.insert(names, name) end
		end
		for _, name in ipairs(DelHeat.SITE_PARTS) do
			if DelHeat.PART_SECTIONS[name][section] then table.insert(sites, name) end
		end
		placeMenu(menu, player, names)
		if #sites > 0 then siteMenu(menu, player, sites) end
		if section == "power" then
			polePlaceMenu(menu, player)
			if DH_PowerView then
				menu:addOption(getText(DH_PowerView.isOn() and "IGUI_DelHeat_PowerViewHide" or "IGUI_DelHeat_PowerViewShow"),
					player, DH_PowerView.toggle)
			end
		else
			menu:addOption(getText("IGUI_DelHeat_RemovePipes"), player, startCursor, "unpipe")
		end
	end
end
Events.OnFillWorldObjectContextMenu.Add(onFill)

-- "Place" on a part in the inventory.
local function onFillInventory(playerNum, context, items)
	local player = getSpecificPlayer(playerNum)
	items = ISInventoryPane.getActualItems(items)
	if not player or not items or #items < 1 then return end
	local item = items[1]
	local container = item:getContainer()
	if not container or not container:isInCharacterInventory(player) then return end
	local fullType = item:getFullType()
	if fullType == DelHeat.POLE_ITEM then
		polePlaceMenu(context, player)
		return
	end
	for _, name in ipairs(DelHeat.PARTS) do
		if DelHeat.ITEM[name] == fullType then
			placeOption(context, player, name, getText("IGUI_DelHeat_PlaceItem"))
			return
		end
	end
end
Events.OnFillInventoryObjectContextMenu.Add(onFillInventory)
