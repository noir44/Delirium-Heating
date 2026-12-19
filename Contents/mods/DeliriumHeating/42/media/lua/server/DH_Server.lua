-- Delirium Heating - the server side: keeps the network, puts down and
-- removes its objects, pumps the water, burns the fuel, heats the water and
-- tells the clients which radiators are hot.
--
-- State: ModData "DelHeat_State". It is never transmitted whole (a town's
-- pipes are thousands of cells): the clients get the radiator heat levels
-- ("heat") and the devices ("status") by command. It rolls back with the
-- world save, together with the objects and the items, so there is no file
-- of our own.
--   nodes   = { ["x,y,z"] = "p" | "u" | "i" | "r" | "b" | "w" }
--   cells   = { [boiler, intake or mill cell] = its anchor }
--   boilers = { [anchor] = { facing, fuel, water, temp, on, by } }
--   intakes = { [anchor] = { powered, by } }
--   mills   = { [anchor] = { facing, by } }   pipe mills, no part of the network
--   panels  = { [cell] = { facing, by, hall, house, kw, on, cut } }  house
--             power panels: hall = the power company (Economy id), house =
--             the safehouse key it meters (DelEcon.houseKey), kw = the last
--             draw read off its generator, on = powered and not cut off,
--             cut = cut off for the house's debt to the company
--   turbines = { [anchor] = { facing, running, by } }
--   stores  = { [anchor] = { facing, type, fuel, by } }   fuel stores
--   sites   = { [anchor] = { name, facing, have = { [need] = count }, by } }
--             construction sites (DelHeat.SITE_PLANS)
--   rads    = { [cell] = facing }
--   inlets  = { [cell] = facing }
--   pumps   = { [cell] = true | false }   has power, as last seen
--   pumpFacing = { [cell] = "E" | "S" }   the pipe it stands along
--
-- An admin builds for free and anywhere; a player (sandbox PlayersBuild)
-- needs a pipe wrench and the item, stands next to the place and gets the
-- item back when taking a thing apart. Anything but a radiator also takes
-- the head or staff of a heat supply organization (DelHeat.isService).
--
-- media/lua/server/ is also executed by connected clients, hence the guard
-- (see E:\mods\CLAUDE.md).
if isClient() then return end

require "DH_Shared"

local MODULE = DelHeat.MODULE
local PIPE, PUMP, INLET = DelHeat.PIPE, DelHeat.PUMP, DelHeat.INLET
local RADIATOR, BOILER, INTAKE = DelHeat.RADIATOR, DelHeat.BOILER, DelHeat.INTAKE
local SUPPORT, TAP, COLD, MILL = DelHeat.SUPPORT, DelHeat.TAP, DelHeat.COLD, DelHeat.MILL
local PANEL, TURBINE, STORE, SITE = DelHeat.PANEL, DelHeat.TURBINE, DelHeat.STORE, DelHeat.SITE
local HOT_WATER, COLD_WATER = DelHeat.HOT_WATER, DelHeat.COLD_WATER

local Commands = {}
-- House power panels, defined further down.
local panelGenerator, keepPanel, dropPanel

-- Worked out from the state, not saved; rebuilt whenever the network or a
-- pump's power changes.
--   feeds[radiator] = { boiler anchor, ... } of the open radiators of houses
--   not cut off;   demand[boiler] = Gcal/h its radiators want (a radiator on
--   two boilers half each);   radHouse[radiator] = the safehouse it is in
--   turbines[set] = { boiler anchor, ... }   boilerTurbines[boiler] = { set, ... }
--   supply[boiler] = working intakes that reach it
--   heat[cell], water[cell] = cells the hot / the intake water would still go
--   inlets[heat unit] = { boiler anchor, ... } for those hot water reaches
--   reached[intake] = boilers its water arrives at
local net = { feeds = {}, demand = {}, supply = {}, heat = {}, water = {}, inlets = {}, reached = {}, turbines = {},
	boilerTurbines = {}, radHouse = {} }
local dirty = true
-- Radiator levels as last sent to the clients.
local sentLevels = {}

-- ---------------------------------------------------------------------------
-- Helpers
-- ---------------------------------------------------------------------------

local function log(msg)
	print("DelHeat: " .. msg)
	writeLog("DelHeat", msg)
end

local function state()
	local s = ModData.getOrCreate(DelHeat.STATE_KEY)
	for _, name in ipairs({ "nodes", "cells", "boilers", "intakes", "rads", "inlets", "pumps", "pumpFacing", "taps", "mills",
		"panels", "turbines", "stores", "sites", "closed", "heatCut" }) do
		if type(s[name]) ~= "table" then s[name] = {} end
	end
	return s
end

local function reply(player, command, args)
	sendServerCommand(player, MODULE, command, args or {})
end

-- The client renders the text in its own language.
local function notify(player, key, arg1, arg2)
	reply(player, "notify", { key = key, arg1 = arg1, arg2 = arg2 })
end

local function coords(args, xName, yName)
	local x, y, z = tonumber(args[xName or "x"]), tonumber(args[yName or "y"]), tonumber(args.z)
	if not x or not y or not z then return nil end
	return math.floor(x), math.floor(y), math.floor(z)
end

local function oneOf(list, value)
	for _, v in ipairs(list) do
		if v == value then return v end
	end
	return nil
end

local function round1(value)
	return math.floor((tonumber(value) or 0) * 10 + 0.5) / 10
end

-- Air temperature the water cools down to.
local function ambient()
	local climate = getClimateManager()
	local air = climate and climate:getTemperature() or 10
	return math.max(5, math.min(25, air))
end

local function hasPower(square)
	return square:haveElectricity() or square:hasGridPower()
end

local isWater = DelHeat.isWater

-- Cells of a structure anchored at x, y, z.
local function structCells(x, y, z, size)
	local out = {}
	for dy = 0, size.h - 1 do
		for dx = 0, size.w - 1 do
			table.insert(out, { x = x + dx, y = y + dy, z = z, dx = dx, dy = dy })
		end
	end
	return out
end

-- ---------------------------------------------------------------------------
-- The builder: rights, tool, items
-- ---------------------------------------------------------------------------

-- Of a part by its name in DelHeat.ITEM: "admin", "player", or nil after
-- telling the player why not.
-- ---------------------------------------------------------------------------
-- House panels and the power company (Delirium Economy)
-- ---------------------------------------------------------------------------

-- An organization for a notice: its name, the id for the nameless one.
local function hallTitle(hallId)
	local hall = DelEcon.getHall and DelEcon.getHall(DelEcon.getState(), hallId)
	if hall and hall.name and hall.name ~= "" then return hall.name end
	return tostring(hallId or "?")
end

local function isOfficial(player, hallId)
	local hall = DelEcon.getHall and DelEcon.getHall(DelEcon.getState(), hallId)
	return hall ~= nil and (DelEcon.isMayorOf(hall, player) or DelEcon.isStaffOf(hall, player))
end

-- Panels of one company in one safehouse.
local function housePanels(s, house, hallId)
	local count = 0
	for _, panel in pairs(s.panels) do
		if panel.house == house and panel.hall == hallId then count = count + 1 end
	end
	return count
end

-- Cut off: the house has owed its power company longer than the company's
-- grace days (DelEcon.isServiceCut).
local function panelCut(panel)
	if not panel.house or not DelEcon.isServiceCut then return false end
	local safehouse = DelEcon.findSafehouse(panel.house)
	if not safehouse then return false end
	return DelEcon.isServiceCut(DelEcon.getState(), safehouse, DelHeat.POWER_ACTIVITY) == true
end

-- A notice to the members of a safehouse who are online.
local function tellHouse(house, key, arg1)
	local safehouse = house and DelEcon.findSafehouse(house)
	if not safehouse then return end
	local online = getOnlinePlayers()
	for i = 0, online:size() - 1 do
		local p = online:get(i)
		if DelEcon.isMember(safehouse, p:getUsername()) then notify(p, key, arg1) end
	end
end

-- The safehouse a panel at (x, y, z) meters: the one its cell is in, else the
-- nearest whose edge is at most PANEL_HOUSE_GAP cells away - a panel hangs
-- outdoors on the wall, and a claim often ends at that wall.
local PANEL_HOUSE_GAP = 2
local function panelHouseAt(x, y, z)
	local square = getCell():getGridSquare(x, y, z)
	local inside = square and SafeHouse.getSafeHouse(square)
	if inside then return inside end
	local best, bestGap
	local list = SafeHouse.getSafehouseList()
	for i = 0, list:size() - 1 do
		local safehouse = list:get(i)
		local x0, y0 = safehouse:getX(), safehouse:getY()
		local x1, y1 = x0 + safehouse:getW() - 1, y0 + safehouse:getH() - 1
		local gap = math.max(x0 - x, 0, x - x1, y0 - y, y - y1)
		if gap <= PANEL_HOUSE_GAP and (not bestGap or gap < bestGap) then
			best, bestGap = safehouse, gap
		end
	end
	return best
end

-- A panel follows its house: put up before the house was claimed, it finds
-- the house now; the power company is the one the house is bound to in
-- Economy (the head may rebind it), and a house bound to nobody yet gets
-- the panel's company. True when something changed.
local function relinkPanel(key, panel)
	local touched = false
	local safehouse = panel.house and DelEcon.findSafehouse(panel.house)
	if not safehouse then
		local x, y, z = DelHeat.unkey(key)
		safehouse = x and panelHouseAt(x, y, z)
		local houseKey = safehouse and DelEcon.houseKey(safehouse)
		if houseKey ~= panel.house then
			panel.house = houseKey
			touched = true
		end
	end
	if not safehouse or not DelEcon.entryService then return touched end
	local bound = DelEcon.entryService(DelEcon.houseEntry(DelEcon.getState(), safehouse), DelHeat.POWER_ACTIVITY)
	if bound then
		if bound ~= panel.hall then
			panel.hall = bound
			touched = true
		end
	elseif panel.hall and DelEcon.bindService then
		DelEcon.bindService(safehouse, DelHeat.POWER_ACTIVITY, panel.hall, panel.by)
	end
	return touched
end

-- A heat unit by a safehouse bound to no heat company yet: the house pays
-- the one of whoever put it up, if that is just one (an admin of the only
-- one). Otherwise the head binds it in Economy.
local function bindHeat(player, x, y, z)
	if not DelEcon.bindService or not DelEcon.entryService then return end
	local safehouse = panelHouseAt(x, y, z)
	if not safehouse then return end
	if DelEcon.entryService(DelEcon.houseEntry(DelEcon.getState(), safehouse), DelHeat.ACTIVITY) then return end
	local halls = DelHeat.powerHalls(player, DelHeat.ACTIVITY)
	if #halls == 1 then DelEcon.bindService(safehouse, DelHeat.ACTIVITY, halls[1].id, player:getUsername()) end
end

local function builderOf(player, name)
	if DelHeat.isAdmin(player) then return "admin" end
	if not DelHeat.playersBuild() then
		notify(player, "IGUI_DelHeat_NoRights")
		return nil
	end
	local activity = DelHeat.activityOf(name)
	if activity and not DelHeat.isService(player, activity) then
		notify(player, DelHeat.notServiceKey(name))
		return nil
	end
	if not DelHeat.hasTool(player) then
		notify(player, "IGUI_DelHeat_NeedTool")
		return nil
	end
	return "player"
end

local function near(player, x, y, z, size)
	if math.abs(math.floor(player:getZ()) - z) > 1 then return false end
	return DelHeat.distanceTo(x, y, size or { w = 1, h = 1 }, player:getX(), player:getY()) <= DelHeat.BUILD_REACH
end

-- The square of a cell. One in the air, where nothing ever was, is made for
-- a pipe the way vanilla makes it for a floor built upstairs
-- (ISBuildIsoEntity:create); nil when the place is not loaded.
local function squareAt(x, y, z, make)
	local square = getCell():getGridSquare(x, y, z)
	if not square and make and z > 0 and getWorld():isValidSquare(x, y, z) then
		square = getCell():createNewGridSquare(x, y, z, true)
		if square then square:EnsureSurroundNotNull() end
	end
	return square
end

-- Somebody else's safehouse.
local function foreign(player, square)
	return square ~= nil and SafeHouse.isSafeHouse(square, player:getUsername(), true) ~= nil
end

local function takeItems(player, fullType, count)
	local items = DelHeat.itemsOf(player, fullType)
	local taken = 0
	for i = 0, items:size() - 1 do
		if taken >= count then break end
		local item = items:get(i)
		local container = item:getContainer() or player:getInventory()
		player:removeFromHands(item)
		container:DoRemoveItem(item)
		sendRemoveItemFromContainer(container, item)
		taken = taken + 1
	end
	return taken
end

local function giveItems(player, fullType, count)
	local inventory = player:getInventory()
	for _ = 1, count do
		local item = instanceItem(fullType)
		if item then
			inventory:AddItem(item)
			sendAddItemToContainer(inventory, item)
		end
	end
end

-- ---------------------------------------------------------------------------
-- The network
-- ---------------------------------------------------------------------------

local function pumpWorks(s, key, needsPower)
	return not needsPower or s.pumps[key] == true
end

local function intakeWorks(intake, needsPower)
	return not needsPower or intake.powered == true
end

-- What a side of the cell takes (DelHeat.sideMedium): nil, "h", "c", "*".
local function sideAt(s, key, bit)
	local kind = s.nodes[key]
	if not kind then return nil end
	if kind == BOILER or kind == INTAKE or kind == TURBINE then
		local anchor = s.cells[key]
		if not anchor then return nil end
		local ax, ay = DelHeat.unkey(anchor)
		local x, y = DelHeat.unkey(key)
		local record = kind == TURBINE and s.turbines[anchor] or s.boilers[anchor]
		return DelHeat.sideMedium(kind, record and record.facing, x - ax, y - ay, bit)
	end
	return DelHeat.sideMedium(kind, s.pumpFacing[key], 0, 0, bit)
end

local function carries(kind)
	return DelHeat.kindMedium(kind) ~= nil
end

-- Water of a medium ("h" from a boiler, "c" from an intake) leaves the start
-- cells with `reach` cells ahead of it and runs through the pipes, pumps and
-- units of its medium; a working pump on the way sends it on for pumpReach
-- more. In the plane it passes only where both sides the cells share let
-- its medium through; up and down, between cells whose medium lets it.
-- Returns best[cell] = the most cells still ahead of the water there, and
-- the structures (by anchor) the water arrives at.
local function flood(s, starts, reach, pumpReach, needsPower, medium)
	local nodes = s.nodes
	local best, touched, queue, head = {}, {}, {}, 1
	for _, cell in ipairs(starts) do
		local key = DelHeat.key(cell.x, cell.y, cell.z)
		best[key] = reach
		queue[#queue + 1] = key
	end
	local function enter(nkey, left)
		local kind = nodes[nkey]
		if carries(kind) then
			local ahead = left - 1
			if kind == PUMP and ahead < pumpReach and pumpWorks(s, nkey, needsPower) then
				ahead = pumpReach
			end
			if (best[nkey] or -1) < ahead then
				best[nkey] = ahead
				queue[#queue + 1] = nkey
			end
		elseif kind == BOILER or kind == INTAKE or kind == TURBINE then
			local anchor = s.cells[nkey]
			if anchor then touched[anchor] = true end
		end
	end
	while head <= #queue do
		local key = queue[head]
		head = head + 1
		local left = best[key]
		if left > 0 then
			local x, y, z = DelHeat.unkey(key)
			for _, dir in ipairs(DelHeat.DIRS) do
				if DelHeat.lets(sideAt(s, key, dir.bit), medium) then
					local nkey = DelHeat.key(x + dir.dx, y + dir.dy, z)
					if DelHeat.lets(sideAt(s, nkey, dir.back), medium) then enter(nkey, left) end
				end
			end
			if DelHeat.lets(DelHeat.kindMedium(nodes[key]), medium) then
				for dz = -1, 1, 2 do
					local nkey = DelHeat.key(x, y, z + dz)
					if DelHeat.lets(DelHeat.kindMedium(nodes[nkey]), medium) then enter(nkey, left) end
				end
			end
		end
	end
	return best, touched
end

-- Safehouse rectangles { key, x0, y0, x1, y1, safehouse } and the one a
-- cell is in.
local function houseRects()
	local out = {}
	local list = SafeHouse.getSafehouseList()
	for i = 0, list:size() - 1 do
		local safehouse = list:get(i)
		local x0, y0 = safehouse:getX(), safehouse:getY()
		table.insert(out, { key = DelEcon.houseKey(safehouse), x0 = x0, y0 = y0, x1 = x0 + safehouse:getW() - 1,
			y1 = y0 + safehouse:getH() - 1, safehouse = safehouse })
	end
	return out
end

local function rectAt(rects, x, y)
	for _, r in ipairs(rects) do
		if x >= r.x0 and x <= r.x1 and y >= r.y0 and y <= r.y1 then return r end
	end
	return nil
end

local function rebuild(s)
	local needsPower = DelHeat.pumpNeedsPower()
	local pumpReach = DelHeat.pumpReach()
	local radius, floors = DelHeat.inletRadius(), DelHeat.INLET_FLOORS
	local feeds, supply, heat, water, inlets, reached = {}, {}, {}, {}, {}, {}

	-- A closed valve, a house cut off for debt: the radiator takes nothing.
	local rects = houseRects()
	local rads, radHouse = {}, {}
	for key, _ in pairs(s.rads) do
		local x, y, z = DelHeat.unkey(key)
		local rect = x and rectAt(rects, x, y)
		if x and not s.closed[key] and not (rect and s.heatCut[rect.key]) then
			table.insert(rads, { key = key, x = x, y = y, z = z })
			radHouse[key] = rect and rect.key
		end
	end

	-- Hot water: boiler -> pipes -> heat units -> the radiators around them,
	-- and the turbines it arrives at.
	local turbines = {}
	for bkey, boiler in pairs(s.boilers) do
		local bx, by, bz = DelHeat.unkey(bkey)
		local best, touched = flood(s, structCells(bx, by, bz, DelHeat.sizeOf(BOILER, boiler.facing)),
			DelHeat.boilerReach(), pumpReach, needsPower, HOT_WATER)
		for anchor, _ in pairs(touched) do
			if s.turbines[anchor] then
				turbines[anchor] = turbines[anchor] or {}
				table.insert(turbines[anchor], bkey)
			end
		end
		local fed = {}
		for key, ahead in pairs(best) do
			if (heat[key] or -1) < ahead then heat[key] = ahead end
			if s.nodes[key] == INLET then
				if not inlets[key] then inlets[key] = {} end
				table.insert(inlets[key], bkey)
				local ix, iy, iz = DelHeat.unkey(key)
				for _, rad in ipairs(rads) do
					if not fed[rad.key] and math.abs(rad.x - ix) <= radius and math.abs(rad.y - iy) <= radius
						and math.abs(rad.z - iz) <= floors then
						fed[rad.key] = true
						if not feeds[rad.key] then feeds[rad.key] = {} end
						table.insert(feeds[rad.key], bkey)
					end
				end
			end
		end
	end

	local demand, perRadiator = {}, DelHeat.radiatorGcal()
	for _, list in pairs(feeds) do
		for _, bkey in ipairs(list) do
			demand[bkey] = (demand[bkey] or 0) + perRadiator / #list
		end
	end
	local boilerTurbines = {}
	for anchor, list in pairs(turbines) do
		for _, bkey in ipairs(list) do
			boilerTurbines[bkey] = boilerTurbines[bkey] or {}
			table.insert(boilerTurbines[bkey], anchor)
		end
	end

	-- Cold water: working intake -> pipes -> the boilers it arrives at.
	for ikey, intake in pairs(s.intakes) do
		if intakeWorks(intake, needsPower) then
			local ix, iy, iz = DelHeat.unkey(ikey)
			local best, touched = flood(s, structCells(ix, iy, iz, DelHeat.sizeOf(INTAKE)),
				DelHeat.intakeReach(), pumpReach, needsPower, COLD_WATER)
			for key, ahead in pairs(best) do
				if (water[key] or -1) < ahead then water[key] = ahead end
			end
			local count = 0
			for anchor, _ in pairs(touched) do
				if s.boilers[anchor] then
					supply[anchor] = (supply[anchor] or 0) + 1
					count = count + 1
				end
			end
			reached[ikey] = count
		end
	end

	net = { feeds = feeds, demand = demand, supply = supply, heat = heat, water = water, inlets = inlets,
		reached = reached, turbines = turbines, boilerTurbines = boilerTurbines, radHouse = radHouse }
	dirty = false
end

local function network(s)
	if dirty then rebuild(s) end
	return net
end

-- Every boiler's heat, Gcal per hour: want (its radiators and its share of
-- the turbines it feeds), full (the turbines as if their network were not
-- tripped), max, share - the part of the want it gives, under 1 only when
-- overloaded: then every radiator of it heats that much less - and fullShare.
local function boilerLoads(s, n)
	local out = {}
	for bkey, boiler in pairs(s.boilers) do
		local want = n.demand[bkey] or 0
		local full = want
		for _, anchor in ipairs(n.boilerTurbines[bkey] or {}) do
			local count = #(n.turbines[anchor] or {})
			if DelHeat.turbineGcal and count > 0 then
				want = want + DelHeat.turbineGcal(anchor) / count
				full = full + DelHeat.turbineGcal(anchor, true) / count
			end
		end
		local max = DelHeat.boilerMaxGcal(boiler.model)
		out[bkey] = { want = want, full = full, max = max, gives = math.min(want, max),
			share = want > max and max / want or 1, fullShare = full > max and max / full or 1 }
	end
	return out
end

-- Heat level of every radiator a heat unit serves (0 while the water is
-- cold), the boiler's share taken off.
local function levels(s, loads)
	local n = network(s)
	loads = loads or boilerLoads(s, n)
	local out = {}
	for key, boilers in pairs(n.feeds) do
		local level = 0
		for _, bkey in ipairs(boilers) do
			local boiler, load = s.boilers[bkey], loads[bkey]
			if boiler and load then
				level = math.max(level, math.floor(DelHeat.heatLevel(boiler.temp) * load.share + 0.5))
			end
		end
		out[key] = level
	end
	return out
end

-- Gcal per hour the radiators of every safehouse take now.
local function houseHeat(s, lv)
	local n = network(s)
	lv = lv or levels(s)
	local per, out = DelHeat.radiatorGcal(), {}
	for key, level in pairs(lv) do
		local house = n.radHouse[key]
		if house and level > 0 then out[house] = (out[house] or 0) + per * level / DelHeat.LEVELS end
	end
	return out
end

local function round2(value)
	return math.floor((tonumber(value) or 0) * 100 + 0.5) / 100
end

local function sameLevels(a, b)
	for key, level in pairs(a) do
		if b[key] ~= level then return false end
	end
	for key, _ in pairs(b) do
		if a[key] == nil then return false end
	end
	return true
end

local function statusOf(s)
	local n = network(s)
	local needsPower = DelHeat.pumpNeedsPower()
	local boilers, pumps, intakes = {}, {}, {}
	local loads = boilerLoads(s, n)
	for key, boiler in pairs(s.boilers) do
		boilers[key] = {
			facing = boiler.facing,
			fuel = round1(boiler.fuel),
			water = math.floor((tonumber(boiler.water) or 0) + 0.5),
			temp = math.floor((tonumber(boiler.temp) or 0) + 0.5),
			on = boiler.on == true,
			load = round1(loads[key] and loads[key].want or 0),
			max = round1(loads[key] and loads[key].max or 0),
			supply = n.supply[key] or 0,
			model = boiler.model,
		}
	end
	local stores = {}
	for key, store in pairs(s.stores) do
		stores[key] = { type = store.type, fuel = round1(store.fuel) }
	end
	local turbines = {}
	for key, turbine in pairs(s.turbines) do
		turbines[key] = { running = turbine.running == true, fed = n.turbines[key] ~= nil }
	end
	for key, _ in pairs(s.pumps) do
		pumps[key] = pumpWorks(s, key, needsPower)
	end
	for key, intake in pairs(s.intakes) do
		intakes[key] = intakeWorks(intake, needsPower)
	end
	local inlets = {}
	for key, _ in pairs(n.inlets) do
		inlets[key] = true
	end
	local taps = {}
	for key, tap in pairs(s.taps) do
		taps[key] = { fed = n.water[key] ~= nil, water = math.floor((tonumber(tap.water) or 0) + 0.5) }
	end
	-- The part a site is for: the client's menu files it under its section.
	local sites = {}
	for key, site in pairs(s.sites) do
		sites[key] = site.name
	end
	local closed = {}
	for key, _ in pairs(s.closed) do
		closed[key] = true
	end
	return { boilers = boilers, pumps = pumps, intakes = intakes, inlets = inlets, taps = taps, turbines = turbines, stores = stores,
		sites = sites, closed = closed }
end

-- B42.23: living MP players skip thermoregulation in client BodyDamage.Update.
-- The server cell does not prune sources. Track loaded squares ourselves.
local serverSources = {}
local function refreshServerHeat(now)
	if not isServer() then return end -- SP shares the client's cell
	local cell = getCell()
	if not cell then return end
	local full, radius = DelHeat.radiatorTemp(), DelHeat.radiatorRadius()
	local active = {}
	for key, level in pairs(now) do
		if level > 0 then
			local x, y, z = DelHeat.unkey(key)
			if x and cell:getGridSquare(x, y, z) then
				local temp = math.floor(full * level / DelHeat.LEVELS + 0.5)
				local source = serverSources[key]
				if source then
					source:setTemperature(temp)
					source:setRadius(radius)
				else
					source = IsoHeatSource.new(x, y, z, radius, temp)
					cell:addHeatSource(source)
				end
				active[key] = source
			end
		end
	end
	for key, source in pairs(serverSources) do
		if not active[key] then cell:removeHeatSource(source) end
	end
	serverSources = active
end

-- To everyone; the heat only when it changed (or forced).
local function pushHeat(s, force, loads)
	local now = levels(s, loads)
	refreshServerHeat(now) -- squares can load or unload at unchanged levels
	if not force and sameLevels(now, sentLevels) then return end
	sentLevels = now
	sendServerCommand(MODULE, "heat", { levels = now })
end

local function pushStatus(s)
	sendServerCommand(MODULE, "status", statusOf(s))
end

-- After any change of the network.
local function changed(s)
	dirty = true
	pushHeat(s, false)
	pushStatus(s)
end

-- ---------------------------------------------------------------------------
-- World objects: the picture of a cell is rebuilt from the state.
-- ---------------------------------------------------------------------------

-- Sprites the cell should show, bottom first.
local function wantedSprites(s, x, y, z)
	local key = DelHeat.key(x, y, z)
	local kind = s.nodes[key]
	if not kind then return {} end
	if kind == BOILER or kind == INTAKE then
		local anchor = s.cells[key]
		if not anchor then return {} end
		local ax, ay = DelHeat.unkey(anchor)
		if kind == INTAKE then return { DelHeat.intakeSprite(x - ax, y - ay) } end
		local boiler = s.boilers[anchor]
		if not boiler then return {} end
		return { DelHeat.boilerSprite(boiler.facing, x - ax, y - ay, boiler.model) }
	end
	if kind == TURBINE then
		local anchor = s.cells[key]
		local turbine = anchor and s.turbines[anchor]
		if not turbine then return {} end
		local ax, ay = DelHeat.unkey(anchor)
		return { DelHeat.turbineSprite(turbine.facing, x - ax, y - ay) }
	end
	if kind == STORE then
		local anchor = s.cells[key]
		local store = anchor and s.stores[anchor]
		if not store then return {} end
		local ax, ay = DelHeat.unkey(anchor)
		return { DelHeat.storeSprite(store.type, store.facing, x - ax, y - ay) }
	end
	if kind == SITE then
		local anchor = s.cells[key]
		local site = anchor and s.sites[anchor]
		if not site then return {} end
		local ax, ay = DelHeat.unkey(anchor)
		return { DelHeat.siteSprite(DelHeat.siteShape(site.name), site.facing, x - ax, y - ay) }
	end
	if kind == MILL then
		local anchor = s.cells[key]
		local mill = anchor and s.mills[anchor]
		if not mill then return {} end
		local ax, ay = DelHeat.unkey(anchor)
		return { DelHeat.millSprite(mill.facing, x - ax, y - ay) }
	end
	-- A panel is a generator object of its own, never redrawn here.
	if kind == PANEL then return {} end
	if kind == RADIATOR then return { DelHeat.radiatorSprite(s.rads[key]) } end
	if kind == SUPPORT then return { DelHeat.supportSprite() } end
	local list = {}
	local medium = DelHeat.kindMedium(kind)
	-- A pump's sprite carries its own length of pipe; a pipe and a unit show
	-- an arm to every neighbour that joins it from this side.
	if kind ~= PUMP then
		local mask = 0
		for _, dir in ipairs(DelHeat.DIRS) do
			if DelHeat.joins(medium, sideAt(s, DelHeat.key(x + dir.dx, y + dir.dy, z), dir.back)) then
				mask = mask + dir.bit
			end
		end
		if DelHeat.isPipeKind(kind) or mask > 0 then table.insert(list, DelHeat.pipeSprite(mask, medium)) end
	end
	-- The pipe goes on up to the cell above, in the colour of the pipe.
	local above = DelHeat.kindMedium(s.nodes[DelHeat.key(x, y, z + 1)])
	if DelHeat.joins(medium, above) then
		table.insert(list, DelHeat.riserSprite(medium == DelHeat.ANY_WATER and above or medium))
	end
	if kind == PUMP then table.insert(list, DelHeat.pumpSprite(s.pumpFacing[key])) end
	if kind == INLET then table.insert(list, DelHeat.inletSprite(s.inlets[key])) end
	if kind == TAP then table.insert(list, DelHeat.tapSprite(s.taps[key] and s.taps[key].facing)) end
	return list
end

local function ourObjects(square)
	local out = {}
	local objects = square:getObjects()
	for i = 0, objects:size() - 1 do
		local object = objects:get(i)
		local sprite = object:getSprite()
		local name = sprite and sprite:getName()
		local info = DelHeat.parseSprite(name)
		if info and info.kind ~= PANEL then table.insert(out, { object = object, name = name }) end
	end
	return out
end

-- false when the square is not loaded (its picture stays as it was).
local function redraw(s, x, y, z)
	local square = getCell():getGridSquare(x, y, z)
	if not square then return false end
	local wanted = wantedSprites(s, x, y, z)
	local current = ourObjects(square)
	local same = #wanted == #current
	if same then
		for i, name in ipairs(wanted) do
			if current[i].name ~= name then same = false end
		end
	end
	if same then return true end
	for _, entry in ipairs(current) do
		square:transmitRemoveItemFromSquare(entry.object)
	end
	for _, name in ipairs(wanted) do
		local object = IsoObject.new(getCell(), square, name)
		square:AddTileObject(object)
		object:transmitCompleteItemToClients()
	end
	square:RecalcProperties()
	return true
end

-- Redraws the cells, their neighbours and the cell below each (its riser),
-- each once.
local function redrawAround(s, cells)
	local done = {}
	for _, cell in ipairs(cells) do
		local spots = { { 0, 0, 0 }, { 0, -1, 0 }, { 1, 0, 0 }, { 0, 1, 0 }, { -1, 0, 0 }, { 0, 0, -1 } }
		for _, d in ipairs(spots) do
			local x, y, z = cell.x + d[1], cell.y + d[2], cell.z + d[3]
			local key = DelHeat.key(x, y, z)
			if not done[key] then
				done[key] = true
				redraw(s, x, y, z)
			end
		end
	end
end

-- nil when a pipe, a radiator, a heat unit or a support (name) may go on the square,
-- otherwise a translation key. A pipe above the ground wants no floor.
local function blockedThin(s, square, x, y, z, name)
	if not square then return "IGUI_DelHeat_NotLoaded" end
	if s.nodes[DelHeat.key(x, y, z)] then return "IGUI_DelHeat_Occupied" end
	if DelHeat.needsFloor(name, z) and not square:getFloor() then return "IGUI_DelHeat_NoFloor" end
	return nil
end

-- The same for a device that stands in the way.
local function blockedSolid(s, square, x, y, z)
	local why = blockedThin(s, square, x, y, z)
	if why then return why end
	if square:isSolid() or square:isSolidTrans() or square:getVehicleContainer() or isWater(square) then
		return "IGUI_DelHeat_Occupied"
	end
	return nil
end

local path = DelHeat.path

local function waterNear(x, y, z, size)
	local range = DelHeat.WATER_RANGE
	for wy = y - range, y + size.h - 1 + range do
		for wx = x - range, x + size.w - 1 + range do
			if isWater(getCell():getGridSquare(wx, wy, z)) then return true end
		end
	end
	return false
end

-- ---------------------------------------------------------------------------
-- Commands: building
-- ---------------------------------------------------------------------------

-- The records of a structure (its part name) anchored at key, over its
-- cells: placed from its item or finished on a site.
local function putStructure(s, name, key, facing, cells, by)
	local storeType = DelHeat.STORE_TYPES[name]
	local kind
	if name == "boiler" or name == "steamboiler" then
		s.boilers[key] = { facing = facing, fuel = 0, water = 0, temp = ambient(), on = false, by = by,
			model = name == "steamboiler" and "steam" or nil }
		kind = BOILER
	elseif name == "turbine" then
		s.turbines[key] = { facing = facing, running = false, by = by }
		kind = TURBINE
	elseif storeType then
		s.stores[key] = { facing = facing, type = storeType, fuel = 0, by = by }
		kind = STORE
	elseif name == "intake" then
		local x, y, z = DelHeat.unkey(key)
		local square = getCell():getGridSquare(x, y, z)
		s.intakes[key] = { powered = square ~= nil and hasPower(square), by = by }
		kind = INTAKE
	elseif name == "mill" then
		s.mills[key] = { facing = facing, by = by }
		kind = MILL
	end
	for _, cell in ipairs(cells) do
		local ckey = DelHeat.key(cell.x, cell.y, cell.z)
		s.nodes[ckey], s.cells[ckey] = kind, key
	end
end

-- What was carried into a site goes down on its loaded cells, in turn: the
-- whole items one by one, a need in uses as full drainables (a blowtorch, a
-- bucket of concrete) and one with the rest.
local function dropSite(site, cells)
	local plan = DelHeat.SITE_PLANS[site.name]
	if not plan or type(site.have) ~= "table" then return end
	local squares = {}
	for _, cell in ipairs(cells) do
		local square = getCell():getGridSquare(cell.x, cell.y, cell.z)
		if square then table.insert(squares, square) end
	end
	if #squares == 0 then return end
	local dropped = 0
	for i, entry in ipairs(plan.needs) do
		local count = math.floor(tonumber(site.have[i]) or 0)
		while count > 0 do
			local item = instanceItem(entry.types[1])
			if not item then break end
			if entry.uses and item:IsDrainable() then
				local uses = math.min(count, math.max(1, item:getMaxUses()))
				item:setCurrentUses(uses)
				count = count - uses
			else
				count = count - 1
			end
			dropped = dropped + 1
			local square = squares[(dropped - 1) % #squares + 1]
			square:AddWorldInventoryItem(item, ZombRandFloat(0.1, 0.9), ZombRandFloat(0.1, 0.9), 0)
		end
	end
	log(string.format("Site of %s taken apart: %d items dropped", tostring(site.name), dropped))
end

-- { x, y, z, kind = "pipe" | "radiator" | "inlet" | "pump" | "boiler" | "intake", facing, site }
-- For a boiler and an intake the clicked cell is the one next to the
-- anchor's south-east: the middle of a boiler's front, the near corner of
-- an intake. site = true: a construction site of the part (no item taken).
function Commands.place(player, args)
	local x, y, z = coords(args)
	local name = args.kind
	local itemType = DelHeat.ITEM[name]
	if not x or not itemType then return end
	local who = builderOf(player, name)
	if not who then return end
	local s = state()

	local storeType = DelHeat.STORE_TYPES[name]
	local structure = name == "boiler" or name == "steamboiler" or name == "intake" or name == "mill" or name == "turbine"
		or storeType ~= nil
	-- args.site: a construction site of the part instead of the part itself.
	local site = args.site == true and DelHeat.SITE_PLANS[name] ~= nil
	local facing, size, cells
	if name == "boiler" or name == "steamboiler" or name == "mill" or storeType then
		facing = oneOf(DelHeat.BOILER_FACINGS, args.facing)
		if not facing then return end
	elseif name == "turbine" then
		facing = oneOf(DelHeat.TURBINE_FACINGS, args.facing)
		if not facing then return end
	elseif name == "radiator" or name == "inlet" or name == "tap" or name == "panel" then
		facing = oneOf(DelHeat.RADIATOR_FACINGS, args.facing) or "N"
	elseif name == "pump" then
		facing = oneOf(DelHeat.PUMP_FACINGS, args.facing) or "E"
	end
	if structure then
		x, y, size = DelHeat.anchorOf(name, facing, x, y)
		cells = structCells(x, y, z, size)
	else
		cells = { { x = x, y = y, z = z, dx = 0, dy = 0 } }
	end

	for _, cell in ipairs(cells) do
		local square = squareAt(cell.x, cell.y, cell.z, DelHeat.isPipeName(name))
		local why
		if DelHeat.isPipeName(name) or name == "radiator" or name == "inlet" or name == "support" or name == "tap"
			or name == "panel" then
			why = blockedThin(s, square, cell.x, cell.y, cell.z, name)
		else
			why = blockedSolid(s, square, cell.x, cell.y, cell.z)
		end
		-- Walls inside the footprint; those along its north and west edge are fine.
		if not why and ((cell.dx > 0 and square:has(IsoFlagType.collideW))
			or (cell.dy > 0 and square:has(IsoFlagType.collideN))) then
			why = "IGUI_DelHeat_Occupied"
		end
		if not why and who == "player" and foreign(player, square) then why = "IGUI_DelHeat_Safehouse" end
		-- A generator on an inside square poisons the building.
		if not why and name == "panel" and not square:has(IsoFlagType.exterior) then why = "IGUI_DelHeat_PanelOutside" end
		if why then return notify(player, why) end
	end
	-- A house panel: the power company it is for (the player picks it) and
	-- the safehouse it meters; a player puts one up only in a safehouse.
	local panelHallId, panelHouse
	if name == "panel" and not site then
		panelHouse = panelHouseAt(x, y, z)
		if not panelHouse and who == "player" then return notify(player, "IGUI_DelHeat_PanelNoHouse") end
		-- Next to a house, not in it: only for a house of one's own.
		if panelHouse and who == "player" and not DelEcon.isMember(panelHouse, player:getUsername()) then
			return notify(player, "IGUI_DelHeat_Safehouse")
		end
		local other = panelHouse and DelEcon.entryService
			and DelEcon.entryService(DelEcon.houseEntry(DelEcon.getState(), panelHouse), DelHeat.POWER_ACTIVITY)
		if other and who == "admin" and args.hall == nil then
			-- The admin picked none: the company the house is bound to.
			panelHallId = other
		else
			local why
			panelHallId, why = DelHeat.panelHall(player, args.hall)
			if why then return notify(player, why) end
		end
		-- One company per house: another one's panels have to come down first.
		if other and panelHallId and other ~= panelHallId and housePanels(s, DelEcon.houseKey(panelHouse), other) > 0 then
			return notify(player, "IGUI_DelHeat_PanelOtherHall", hallTitle(other))
		end
	end
	if who == "player" then
		if not near(player, x, y, z, size) then return notify(player, "IGUI_DelHeat_ComeCloser") end
		if name == "intake" and not waterNear(x, y, z, size) then return notify(player, "IGUI_DelHeat_NeedWater") end
		if not site and takeItems(player, itemType, 1) < 1 then return notify(player, "IGUI_DelHeat_NeedItem") end
	end

	local key = DelHeat.key(x, y, z)
	if site then
		s.sites[key] = { name = name, facing = facing or "S", have = {}, by = player:getUsername() }
		for _, cell in ipairs(cells) do
			local ckey = DelHeat.key(cell.x, cell.y, cell.z)
			s.nodes[ckey], s.cells[ckey] = SITE, key
		end
		redrawAround(s, cells)
		changed(s)
		notify(player, "IGUI_DelHeat_SiteLaid")
		log(string.format("Site laid: %s (%s) %s at %s", player:getUsername(), who, name, key))
		return
	end
	if structure then putStructure(s, name, key, facing, cells, player:getUsername()) end
	for _, cell in ipairs(cells) do
		local ckey = DelHeat.key(cell.x, cell.y, cell.z)
		if structure then
			-- putStructure took the cells.
		elseif name == "pump" then
			s.nodes[ckey] = PUMP
			s.pumps[ckey] = hasPower(getCell():getGridSquare(x, y, z))
			s.pumpFacing[ckey] = facing
		elseif name == "inlet" then
			s.nodes[ckey] = INLET
			s.inlets[ckey] = facing
		elseif name == "tap" then
			s.nodes[ckey] = TAP
			s.taps[ckey] = { facing = facing, water = 0, fixtures = 0, fillable = 0, by = player:getUsername() }
		elseif name == "radiator" then
			s.nodes[ckey] = RADIATOR
			s.rads[ckey] = facing
		elseif name == "support" then
			s.nodes[ckey] = SUPPORT
		elseif name == "panel" then
			s.nodes[ckey] = PANEL
			s.panels[ckey] = { facing = facing, by = player:getUsername(), hall = panelHallId,
				house = panelHouse and DelEcon.houseKey(panelHouse) or nil }
		elseif name == "coldpipe" then
			s.nodes[ckey] = COLD
		else
			s.nodes[ckey] = PIPE
		end
	end
	redrawAround(s, cells)
	if name == "panel" then
		-- The house pays the company from now on (Economy: bound and ticked).
		if panelHouse and panelHallId and DelEcon.bindService then
			DelEcon.bindService(panelHouse, DelHeat.POWER_ACTIVITY, panelHallId, player:getUsername())
		end
		keepPanel(s, key)
	end
	changed(s)
	if (name == "panel" or name == "turbine") and DelHeat.powerChanged then DelHeat.powerChanged() end
	if name == "inlet" then bindHeat(player, x, y, z) end
	notify(player, "IGUI_DelHeat_Placed")
	log(string.format("Placed: %s (%s) %s at %s", player:getUsername(), who, name, key))
end

-- The run of a line command: who, state, cells; nil after telling why not.
local function lineOf(player, args, name)
	local who = builderOf(player, name)
	if not who then return nil end
	local x1, y1, z = coords(args, "x1", "y1")
	local x2, y2 = coords(args, "x2", "y2")
	if not x1 or not x2 then return nil end
	if math.abs(x2 - x1) + math.abs(y2 - y1) + 1 > DelHeat.MAX_LINE then
		notify(player, "IGUI_DelHeat_LineTooLong", tostring(DelHeat.MAX_LINE))
		return nil
	end
	-- Either end will do: a run out into the air is laid from where it starts.
	if who == "player" and not near(player, x2, y2, z) and not near(player, x1, y1, z) then
		notify(player, "IGUI_DelHeat_ComeCloser")
		return nil
	end
	return who, state(), path(x1, y1, x2, y2, z)
end

-- { x1, y1, x2, y2, z, kind = "pipe" | "coldpipe" }: pipes along x, then
-- along y. Cells that already hold something are passed over; the run stops
-- at the first cell that takes no pipe, or when the player's pipes run out.
function Commands.line(player, args)
	local name = args.kind == "coldpipe" and "coldpipe" or "pipe"
	local kind = name == "coldpipe" and COLD or PIPE
	local who, s, cells = lineOf(player, args, name)
	if not who then return end
	local have = who == "player" and DelHeat.countOf(player, DelHeat.ITEM[name]) or nil
	local laid, stopped = {}, nil
	for _, cell in ipairs(cells) do
		local key = DelHeat.key(cell.x, cell.y, cell.z)
		if not s.nodes[key] then
			local square = squareAt(cell.x, cell.y, cell.z, true)
			local why = blockedThin(s, square, cell.x, cell.y, cell.z, name)
			if not why and who == "player" and foreign(player, square) then why = "IGUI_DelHeat_Safehouse" end
			if not why and have and #laid >= have then why = "IGUI_DelHeat_NeedItem" end
			if why then
				stopped = why
				break
			end
			s.nodes[key] = kind
			table.insert(laid, cell)
		end
	end
	if #laid > 0 then
		if who == "player" then takeItems(player, DelHeat.ITEM[name], #laid) end
		redrawAround(s, laid)
		changed(s)
		log(string.format("Pipes laid: %s (%s) %d to %d,%d,%d", player:getUsername(), who, #laid,
			cells[#cells].x, cells[#cells].y, cells[#cells].z))
	end
	if stopped then
		notify(player, "IGUI_DelHeat_LineStopped", tostring(#laid), stopped)
	else
		notify(player, "IGUI_DelHeat_LineLaid", tostring(#laid))
	end
end

-- { x1, y1, x2, y2, z }: takes the pipes of both kinds off the same run;
-- devices stay.
function Commands.unline(player, args)
	local who, s, cells = lineOf(player, args, "pipe")
	if not who then return end
	local taken, hot, cold = {}, 0, 0
	for _, cell in ipairs(cells) do
		local key = DelHeat.key(cell.x, cell.y, cell.z)
		local kind = s.nodes[key]
		if DelHeat.isPipeKind(kind) then
			-- An unloaded square would keep its sprite: stop there.
			local square = getCell():getGridSquare(cell.x, cell.y, cell.z)
			if not square or (who == "player" and foreign(player, square)) then break end
			s.nodes[key] = nil
			table.insert(taken, cell)
			if kind == COLD then cold = cold + 1 else hot = hot + 1 end
		end
	end
	if #taken > 0 then
		if who == "player" then
			if hot > 0 then giveItems(player, DelHeat.ITEM.pipe, hot) end
			if cold > 0 then giveItems(player, DelHeat.ITEM.coldpipe, cold) end
		end
		redrawAround(s, taken)
		changed(s)
		log(string.format("Pipes removed: %s (%s) %d to %d,%d,%d", player:getUsername(), who, #taken,
			cells[#cells].x, cells[#cells].y, cells[#cells].z))
	end
	notify(player, "IGUI_DelHeat_LineRemoved", tostring(#taken))
end

-- { x, y, z (any cell) }: removes what stands there, a structure whole. A
-- player gets the item back.
function Commands.remove(player, args)
	local x, y, z = coords(args)
	if not x then return end
	local s = state()
	local key = DelHeat.key(x, y, z)
	local square = getCell():getGridSquare(x, y, z)
	local kind = s.nodes[key]
	-- Sprites without a record are the admin's to clear.
	if not kind and not DelHeat.isAdmin(player) then return end
	local cells = { { x = x, y = y, z = z } }
	local anchor, size = s.cells[key], nil
	-- The part's name: the rights it takes and the item it gives back. The
	-- station's boiler and the stores are parts of their own; a site gives
	-- back what was carried in instead of an item.
	local partName = DelHeat.NAME[kind or PIPE]
	local site = anchor and s.sites[anchor]
	if anchor and s.boilers[anchor] and s.boilers[anchor].model == "steam" then partName = "steamboiler" end
	if anchor and s.stores[anchor] then partName = DelHeat.STORE_NAMES[s.stores[anchor].type] or "petroltank" end
	if site then partName = site.name end
	local who = builderOf(player, partName)
	if not who then return end
	-- A house panel comes down by the staff of its own company.
	local panel = kind == PANEL and s.panels[key]
	if who == "player" and panel and panel.hall and not isOfficial(player, panel.hall) then
		return notify(player, "IGUI_DelHeat_PanelNotYours", hallTitle(panel.hall))
	end
	if site then
		size = DelHeat.siteSize(DelHeat.siteShape(site.name), site.facing)
	elseif anchor and s.boilers[anchor] then
		size = DelHeat.sizeOf(BOILER, s.boilers[anchor].facing)
	elseif anchor and s.intakes[anchor] then
		size = DelHeat.sizeOf(INTAKE)
	elseif anchor and s.mills[anchor] then
		size = DelHeat.sizeOf(MILL)
	elseif anchor and s.turbines[anchor] then
		size = DelHeat.sizeOf(TURBINE, s.turbines[anchor].facing)
	elseif anchor and s.stores[anchor] then
		size = DelHeat.sizeOf(STORE, s.stores[anchor].facing)
	else
		-- Sprites without a record (the state rolled back without them): the
		-- admin clears them, nothing is given back.
		local node = DelHeat.nodeAt(square)
		if not kind and (not node or who ~= "admin") then return end
		anchor = nil
		if not kind and node.kind == SITE then
			anchor, size = node.key, DelHeat.siteSize(node.model, node.facing)
		elseif not kind and (node.kind == BOILER or node.kind == INTAKE or node.kind == MILL or node.kind == TURBINE
			or node.kind == STORE) then
			anchor, size = node.key, DelHeat.sizeOf(node.kind, node.facing)
		end
	end
	local ax, ay, az = x, y, z
	if anchor then
		ax, ay, az = DelHeat.unkey(anchor)
		cells = structCells(ax, ay, az, size)
	end
	if who == "player" then
		if not near(player, ax, ay, az, size) then return notify(player, "IGUI_DelHeat_ComeCloser") end
		for _, cell in ipairs(cells) do
			if foreign(player, getCell():getGridSquare(cell.x, cell.y, cell.z)) then
				return notify(player, "IGUI_DelHeat_Safehouse")
			end
		end
	end
	local itemName = kind and not site and partName or nil
	local wasPower = kind == PANEL or kind == TURBINE
	if site then dropSite(site, cells) end
	if anchor then
		s.boilers[anchor] = nil
		s.intakes[anchor] = nil
		s.mills[anchor] = nil
		s.turbines[anchor] = nil
		s.stores[anchor] = nil
		s.sites[anchor] = nil
	end
	local onSquare = DelHeat.nodeAt(square)
	if kind == PANEL or (not kind and onSquare and onSquare.kind == PANEL) then dropPanel(square) end
	for _, cell in ipairs(cells) do
		local ckey = DelHeat.key(cell.x, cell.y, cell.z)
		s.nodes[ckey] = nil
		s.cells[ckey] = nil
		s.rads[ckey] = nil
		s.closed[ckey] = nil
		s.inlets[ckey] = nil
		s.taps[ckey] = nil
		s.pumps[ckey] = nil
		s.pumpFacing[ckey] = nil
		s.panels[ckey] = nil
	end
	local itemType = itemName and DelHeat.ITEM[itemName]
	if who == "player" and itemType then giveItems(player, itemType, 1) end
	redrawAround(s, cells)
	changed(s)
	if wasPower and DelHeat.powerChanged then DelHeat.powerChanged() end
	notify(player, "IGUI_DelHeat_Removed")
	log(string.format("Removed: %s (%s) %s at %s", player:getUsername(), who, tostring(kind), key))
end

-- ---------------------------------------------------------------------------
-- House power panels (prototype): a vanilla generator kept full and on
-- ---------------------------------------------------------------------------

-- The generator object of the panel on this square, or nil.
function panelGenerator(square)
	if not square then return nil end
	local objects = square:getObjects()
	for i = 0, objects:size() - 1 do
		local object = objects:get(i)
		if instanceof(object, "IsoGenerator") and DelHeat.isPanelObject(object) then return object end
	end
	return nil
end

-- Makes the panel's generator if it is missing (placed now, or lost with a
-- rollback), then tops it up: fuel to the brim, condition 100, connected,
-- and switches it on while a powered connected pole is within reach
-- (DelHeat.panelPowered, DH_Power.lua), off otherwise. Nothing while the
-- square is not loaded.
function keepPanel(s, key)
	local panel = s.panels[key]
	local x, y, z = DelHeat.unkey(key)
	if not panel or not x then return end
	-- On while powered and not cut off for debt; kept for an unloaded panel
	-- too, the hourly meter reads it.
	local cut = panelCut(panel)
	if cut ~= (panel.cut == true) then
		panel.cut = cut or nil
		log(string.format("Panel %s at %s (house %s, hall %s)", cut and "cut off" or "back on", key,
			tostring(panel.house), tostring(panel.hall)))
		if cut then tellHouse(panel.house, "IGUI_DelHeat_PanelCutNotice", hallTitle(panel.hall)) end
	end
	-- live: it would have power but for an overload of its network - what
	-- the network's draw counts (DelHeat.checkLoad, DH_Power.lua).
	local powered, live = true, true
	if DelHeat.panelPowered then powered, live = DelHeat.panelPowered(x, y, z) end
	panel.live = live and not cut
	panel.on = powered and not cut
	panel.tripped = (live and not powered) or nil
	local square = getCell():getGridSquare(x, y, z)
	if not square then return end
	local gen = panelGenerator(square)
	if not gen then
		local item = instanceItem(DelHeat.PANEL_GEN .. tostring(panel.facing or "N"))
		if not item then
			log("Panel: no generator item for " .. tostring(panel.facing))
			return
		end
		item:setCondition(100)
		-- The constructor adds the object to the square and sends it out.
		gen = IsoGenerator.new(item, getCell(), square)
		log("Panel: generator made at " .. key)
	end
	local touched = false
	if not gen:isConnected() then
		gen:setConnected(true)
		touched = true
	end
	if gen:getCondition() < 100 then
		gen:setCondition(100)
		touched = true
	end
	if gen:getFuel() < gen:getMaxFuel() * 0.9 then
		gen:setFuel(gen:getMaxFuel())
		touched = true
	end
	local on = panel.on
	if gen:isActivated() ~= on then
		gen:setActivated(on)
		touched = true
	end
	if touched then gen:sync() end
end

local function toKw(units)
	return math.floor(math.max(0, units) * DelHeat.kwPerUnit() * 100 + 0.5) / 100
end

-- A vanilla generator's reach (IsoGenerator.isPoweringSquare): a circle of
-- GeneratorTileRange cells around it, GeneratorVerticalPowerRange levels up
-- and down; walls do not matter.
local function generatorReach()
	local sv = SandboxVars or {}
	return tonumber(sv.GeneratorTileRange) or 20, tonumber(sv.GeneratorVerticalPowerRange) or 3
end

-- What one safehouse's appliances draw, in generator units. Counted the way
-- IsoGenerator.setSurroundingElectricity counts what it powers
-- (couldBePoweredByGenerator, getGeneratorPowerConsumption > 0 - it is 0 for
-- a stove or a lamp turned off - nothing on the grid, nothing outdoors unless
-- AllowExteriorGenerator), but only on the safehouse's own cells that one of
-- its working panels reaches: each appliance once however many panels see
-- it, and the neighbours' never. nil when such a cell is not loaded.
local function houseUnits(safehouse, sources)
	local radius, levels = generatorReach()
	local reach2 = radius * radius
	local outdoors = SandboxVars and SandboxVars.AllowExteriorGenerator
	local cell = getCell()
	local x0, y0 = safehouse:getX(), safehouse:getY()
	local units = 0
	for x = x0, x0 + safehouse:getW() - 1 do
		for y = y0, y0 + safehouse:getH() - 1 do
			local zMin, zMax
			for _, p in ipairs(sources) do
				local dx, dy = x - p.x, y - p.y
				if dx * dx + dy * dy <= reach2 then
					zMin = math.min(zMin or p.z - levels, p.z - levels)
					zMax = math.max(zMax or p.z + levels, p.z + levels)
				end
			end
			if zMin then
				-- A loaded chunk always has its ground cells.
				if not cell:getGridSquare(x, y, 0) then return nil end
				for z = zMin, zMax do
					local square = cell:getGridSquare(x, y, z)
					if square and not square:hasGridPower()
						and (outdoors or not square:has(IsoFlagType.exterior)) then
						local objects = square:getObjects()
						for i = 0, objects:size() - 1 do
							local object = objects:get(i)
							if object:couldBePoweredByGenerator() then
								local draw = object:getGeneratorPowerConsumption()
								if draw > 0 then units = units + draw end
							end
						end
					end
				end
			end
		end
	end
	return units
end

-- The draw every game hour, in kW, onto the bill of the house. A panel in a
-- safehouse reads the whole house (houseUnits), every panel of it the same
-- number; a house partly unloaded keeps its last reading - the freezers stay
-- cold with nobody near. A panel with no house (an admin's, free) reads its
-- own generator's sum without the idle draw, as the generator's window does.
-- Reads the panels now: their kw, by house ({ [house] = { keys, safehouse } }
-- of those in a house). `only` limits it to the house of one panel key.
local function readPanels(s, only)
	local cell = getCell()
	local houses = {}
	local onlyHouse = only and s.panels[only] and s.panels[only].house
	for key, panel in pairs(s.panels) do
		local x, y, z = DelHeat.unkey(key)
		if panel.house then
			if not only or panel.house == onlyHouse then
				local house = houses[panel.house] or { keys = {}, sources = {} }
				houses[panel.house] = house
				table.insert(house.keys, key)
				-- Read while it would have power: an overload is judged by it.
				local live = panel.live == true or (panel.live == nil and panel.on == true)
				if x and live then table.insert(house.sources, { x = x, y = y, z = z }) end
			end
		elseif not only or key == only then
			local square = x and cell:getGridSquare(x, y, z)
			local gen = square and panelGenerator(square)
			if gen then
				panel.kw = gen:isActivated() and toKw(gen:getTotalPowerUsing() - DelHeat.GENERATOR_IDLE) or 0
			end
		end
	end
	for houseKey, house in pairs(houses) do
		house.safehouse = DelEcon.findSafehouse(houseKey)
		local kw
		if #house.sources == 0 then
			kw = 0
		elseif house.safehouse then
			local units = houseUnits(house.safehouse, house.sources)
			kw = units and toKw(units)
		end
		if kw then
			for _, key in ipairs(house.keys) do s.panels[key].kw = kw end
		end
	end
	return houses
end

-- A panel's window reads it live, at most every few seconds a house.
local readAt = {}
local function readPanelNow(s, key)
	local panel = s.panels[key]
	if not panel then return end
	if relinkPanel(key, panel) then changed(s) end
	local now = getTimestampMs()
	local stamp = panel.house or key
	if readAt[stamp] and now - readAt[stamp] < 5000 then return end
	readAt[stamp] = now
	readPanels(s, key)
end

local function meterPanels()
	local s = state()
	local relinked = false
	for key, panel in pairs(s.panels) do
		if relinkPanel(key, panel) then relinked = true end
	end
	if relinked then changed(s) end
	for _, house in pairs(readPanels(s)) do
		local used = 0
		for _, key in ipairs(house.keys) do
			local panel = s.panels[key]
			if panel.on then used = math.max(used, tonumber(panel.kw) or 0) end
		end
		if used > 0 and house.safehouse and DelEcon.addUsage then
			DelEcon.addUsage(house.safehouse, DelHeat.POWER_ACTIVITY, used)
		end
	end
end
Events.EveryHours.Add(meterPanels)

-- Heat onto the bill of every safehouse, every game hour: what its open
-- radiators took, RadiatorGcal each at full heat, less as the water is cooler
-- or the boiler overloaded (Economy counts it only for a house bound to a heat
-- company, DelEcon.addUsage).
local function meterHeat()
	if not DelEcon.addUsage then return end
	local s = state()
	for house, gcal in pairs(houseHeat(s)) do
		local safehouse = DelEcon.findSafehouse(house)
		if safehouse then DelEcon.addUsage(safehouse, DelHeat.ACTIVITY, round2(gcal)) end
	end
end
Events.EveryHours.Add(meterHeat)

-- Houses that owe their heat company longer than its grace days: their
-- radiators go cold until paid (DelEcon.isServiceCut).
local function checkHeatCut(s)
	if not DelEcon.isServiceCut then return end
	local econ = DelEcon.getState()
	local rects, houses = houseRects(), {}
	for key, _ in pairs(s.rads) do
		local x, y = DelHeat.unkey(key)
		local rect = x and rectAt(rects, x, y)
		if rect then houses[rect.key] = rect.safehouse end
	end
	for house, safehouse in pairs(houses) do
		local cut = DelEcon.isServiceCut(econ, safehouse, DelHeat.ACTIVITY) == true
		if cut ~= (s.heatCut[house] == true) then
			s.heatCut[house] = cut or nil
			dirty = true
			local id = DelEcon.houseService(econ, safehouse, DelHeat.ACTIVITY)
			log(string.format("Heat %s: house %s, hall %s", cut and "cut off" or "back on", house, tostring(id)))
			if cut then tellHouse(house, "IGUI_DelHeat_HeatCutNotice", hallTitle(id)) end
		end
	end
	for house, _ in pairs(s.heatCut) do
		if not houses[house] then s.heatCut[house] = nil end
	end
end

-- Every panel, after the power lines changed (DH_Power.lua).
function DelHeat.refreshPanels()
	local s = state()
	for key, _ in pairs(s.panels) do
		keepPanel(s, key)
	end
end

-- Switches the panel's generator off and takes it away.
function dropPanel(square)
	local gen = panelGenerator(square)
	if not gen then return end
	gen:setActivated(false)
	square:transmitRemoveItemFromSquare(gen)
end

-- ---------------------------------------------------------------------------
-- The pipe mill
-- ---------------------------------------------------------------------------

-- Power on any loaded cell of the mill anchored there.
local function millPowered(anchor)
	local x, y, z = DelHeat.unkey(anchor)
	if not x then return false end
	for _, cell in ipairs(structCells(x, y, z, DelHeat.MILL_SIZE)) do
		local square = getCell():getGridSquare(cell.x, cell.y, cell.z)
		if square and hasPower(square) then return true end
	end
	return false
end

-- { x, y, z (any cell of the mill), kind = "pipe" | "coldpipe", count }:
-- turns up to count (at most MILL_BATCH) of the player's sheets of metal into
-- MILL_PIPES pipes each. Anybody may use a mill; it wants power and the
-- player by it.
function Commands.mill(player, args)
	local x, y, z = coords(args)
	if not x then return end
	local name = args.kind == "coldpipe" and "coldpipe" or "pipe"
	local s = state()
	local anchor = s.cells[DelHeat.key(x, y, z)]
	if not anchor or not s.mills[anchor] then return end
	local ax, ay, az = DelHeat.unkey(anchor)
	if not near(player, ax, ay, az, DelHeat.MILL_SIZE) then return notify(player, "IGUI_DelHeat_ComeCloser") end
	if not millPowered(anchor) then return notify(player, "IGUI_DelHeat_MillNoPower") end
	local want = math.max(1, math.min(DelHeat.MILL_BATCH, math.floor(tonumber(args.count) or 1)))
	local sheets = takeItems(player, DelHeat.MILL_SHEET, want)
	if sheets < 1 then return notify(player, "IGUI_DelHeat_MillNoSheets") end
	local pipes = sheets * DelHeat.MILL_PIPES
	giveItems(player, DelHeat.ITEM[name], pipes)
	notify(player, "IGUI_DelHeat_MillMade", tostring(pipes), tostring(sheets))
	log(string.format("Mill: %s made %d %s out of %d sheets at %s", player:getUsername(), pipes, name, sheets, anchor))
end

-- ---------------------------------------------------------------------------
-- Commands: admin
-- ---------------------------------------------------------------------------

-- What takes fuel under the cell (a boiler or a fuel store), when the
-- player stands near enough: record, anchor, capacity, the fuel classes it
-- takes (nil: all).
local function holderNear(s, player, args)
	local x, y, z = coords(args)
	if not x then return nil end
	local anchor = s.cells[DelHeat.key(x, y, z)]
	local boiler = anchor and s.boilers[anchor]
	local store = anchor and s.stores[anchor]
	local record = boiler or store
	if not record then return nil end
	local ax, ay, az = DelHeat.unkey(anchor)
	if math.floor(player:getZ()) ~= az or DelHeat.distanceTo(ax, ay, DelHeat.sizeOf(BOILER, record.facing),
		player:getX(), player:getY()) > DelHeat.REACH then
		notify(player, "IGUI_DelHeat_TooFar")
		return nil
	end
	if store then return store, anchor, DelHeat.storeCapacity(), DelHeat.fuelAccept(STORE, store.type) end
	return boiler, anchor, DelHeat.fuelCapacity(), DelHeat.fuelAccept(BOILER, boiler.model)
end

-- The fuel stores touching a boiler (anchor, record): side by side or
-- corner to corner, on its level.
local function storesOf(s, anchor, boiler)
	local bx, by, bz = DelHeat.unkey(anchor)
	local bsize = DelHeat.sizeOf(BOILER, boiler.facing)
	local out = {}
	for skey, store in pairs(s.stores) do
		local sx, sy, sz = DelHeat.unkey(skey)
		if sx and sz == bz then
			local ssize = DelHeat.sizeOf(STORE, store.facing)
			local gapX = math.max(sx - (bx + bsize.w), bx - (sx + ssize.w))
			local gapY = math.max(sy - (by + bsize.h), by - (sy + ssize.h))
			if gapX <= 0 and gapY <= 0 and (gapX == 0 or gapY == 0) then table.insert(out, store) end
		end
	end
	return out
end

-- { x, y, z (any boiler cell), what = "fuel" | "water" }: to the brim.
function Commands.fill(player, args)
	if not DelHeat.isAdmin(player) then return end
	local x, y, z = coords(args)
	if not x then return end
	local s = state()
	local anchor = s.cells[DelHeat.key(x, y, z)] or ""
	local store = s.stores[anchor]
	if store then
		store.fuel = DelHeat.storeCapacity()
		notify(player, "IGUI_DelHeat_Refuelled", tostring(round1(store.fuel)))
		pushStatus(s)
		return
	end
	local boiler = s.boilers[anchor]
	if not boiler then return end
	if args.what == "water" then
		boiler.water = DelHeat.waterCapacity()
		notify(player, "IGUI_DelHeat_WaterFilled", tostring(boiler.water))
	else
		boiler.fuel = DelHeat.fuelCapacity()
		notify(player, "IGUI_DelHeat_Refuelled", tostring(round1(boiler.fuel)))
	end
	pushStatus(s)
	log(string.format("Filled (%s): %s at %s", tostring(args.what), player:getUsername(), DelHeat.key(x, y, z)))
end

-- ---------------------------------------------------------------------------
-- Commands: anyone
-- ---------------------------------------------------------------------------

-- The hottest water among these boilers, or nil.
local function hottest(s, boilers)
	local temp
	for _, bkey in ipairs(boilers or {}) do
		local boiler = s.boilers[bkey]
		local t = boiler and tonumber(boiler.temp)
		if t and (not temp or t > temp) then temp = t end
	end
	return temp and math.floor(temp + 0.5) or nil
end

-- { x, y, z (any cell of the thing) }: everything its window shows.
--   key (a structure's anchor), kind (nil when the state holds nothing there),
--   heat, water = cells the boiler's / the intake's water would still go from
--   a pipe, a pump or a heat unit (nil when it does not get there), and by kind:
--   boiler:   facing, fuel, water (litres), temp, on, load, supply, by
--   intake:   works, boilers (its water arrives at), by
--   mill:     facing, powered, by
--   pump:     works
--   inlet:    fed, temp (of the hottest water reaching it), rads (in its radius)
--   radiator: fed (a heat unit with hot water in range), temp, level
function Commands.info(player, args)
	local x, y, z = coords(args)
	if not x then return end
	local s = state()
	local n = network(s)
	local key = DelHeat.key(x, y, z)
	local kind = s.nodes[key]
	local needsPower = DelHeat.pumpNeedsPower()
	local out = { key = key, kind = kind }
	if kind == BOILER or kind == INTAKE then
		local anchor = s.cells[key]
		out.key = anchor or key
		local boiler = kind == BOILER and anchor and s.boilers[anchor]
		local intake = kind == INTAKE and anchor and s.intakes[anchor]
		if boiler then
			out.model = boiler.model
			if boiler.model == "steam" then
				local reserve, count = 0, 0
				for _, store in ipairs(storesOf(s, anchor, boiler)) do
					reserve = reserve + (tonumber(store.fuel) or 0)
					count = count + 1
				end
				out.reserve, out.stores = round1(reserve), count
			end
			out.facing = boiler.facing
			out.fuel = round1(boiler.fuel)
			out.litres = math.floor((tonumber(boiler.water) or 0) + 0.5)
			out.temp = math.floor((tonumber(boiler.temp) or 0) + 0.5)
			out.on = boiler.on == true
			local load = boilerLoads(s, n)[anchor]
			out.load = round1(load and load.want or 0)
			out.max = round1(load and load.max or DelHeat.boilerMaxGcal(boiler.model))
			out.supply = n.supply[anchor] or 0
			out.by = boiler.by
		elseif intake then
			out.works = intakeWorks(intake, needsPower)
			out.boilers = n.reached[anchor] or 0
			out.by = intake.by
		end
	elseif kind == SITE then
		local anchor = s.cells[key]
		local site = anchor and s.sites[anchor]
		local plan = site and DelHeat.SITE_PLANS[site.name]
		out.key = anchor or key
		if plan then
			out.name, out.facing, out.by = site.name, site.facing, site.by
			local have = {}
			for i, _ in ipairs(plan.needs) do
				have[i] = math.floor(tonumber(site.have and site.have[i]) or 0)
			end
			out.have = have
		end
	elseif kind == STORE then
		local anchor = s.cells[key]
		local store = anchor and s.stores[anchor]
		out.key = anchor or key
		if store then
			out.model, out.facing, out.by = store.type, store.facing, store.by
			out.fuel = round1(store.fuel)
			out.capacity = DelHeat.storeCapacity()
			local boilers = 0
			for bkey, boiler in pairs(s.boilers) do
				if boiler.model == "steam" then
					for _, other in ipairs(storesOf(s, bkey, boiler)) do
						if other == store then boilers = boilers + 1 end
					end
				end
			end
			out.boilers = boilers
		end
	elseif kind == TURBINE then
		local anchor = s.cells[key]
		local turbine = anchor and s.turbines[anchor]
		out.key = anchor or key
		if turbine then
			local fed = n.turbines[anchor] or {}
			out.facing, out.by = turbine.facing, turbine.by
			out.running = turbine.running == true
			out.boilers = #fed
			out.temp = hottest(s, fed)
			out.need = DelHeat.TURBINE_TEMP
			out.gcal = round1(DelHeat.turbineGcal and DelHeat.turbineGcal(anchor) or DelHeat.turbineIdleGcal())
			out.share = tonumber(turbine.share) or 1
			local feed = DelHeat.turbineFeed and DelHeat.turbineFeed(anchor)
			if feed then
				out.pole, out.poleDist, out.netPoles, out.netPanels = feed.pole, feed.dist, feed.poles, feed.panels
				out.kw, out.capacity, out.tripped, out.limited = round2(feed.kw), round2(feed.capacity), feed.tripped, feed.limited
			end
			out.reach = DelHeat.STATION_REACH
		end
	elseif kind == PANEL then
		readPanelNow(s, key)
		local panel = s.panels[key]
		local gen = panelGenerator(getCell():getGridSquare(x, y, z))
		out.by = panel and panel.by
		if panel then out.hall, out.house, out.kw, out.cut = panel.hall, panel.house, panel.kw, panel.cut end
		out.on = gen ~= nil and gen:isActivated()
		local feed = DelHeat.panelFeed and DelHeat.panelFeed(x, y, z)
		if feed then
			out.pole, out.poleDist, out.polePowered, out.netPoles = feed.pole, feed.dist, feed.powered, feed.poles
			out.tripped, out.limited = feed.tripped, feed.limited
			out.netKw, out.netCapacity = feed.kw and round2(feed.kw), feed.capacity and round2(feed.capacity)
		end
		out.reach = DelHeat.PANEL_REACH
		out.range = math.floor(tonumber(SandboxVars.GeneratorTileRange) or 20)
		out.floors = math.floor(tonumber(SandboxVars.GeneratorVerticalPowerRange) or 3)
	elseif kind == MILL then
		local anchor = s.cells[key]
		local mill = anchor and s.mills[anchor]
		out.key = anchor or key
		if mill then
			out.facing, out.by = mill.facing, mill.by
			out.powered = millPowered(anchor)
		end
	elseif kind == RADIATOR then
		local lv = levels(s)
		out.closed = s.closed[key] == true
		out.fed = n.feeds[key] ~= nil
		out.temp = hottest(s, n.feeds[key])
		out.level = lv[key] or 0
		out.gcal = round2(DelHeat.radiatorGcal() * out.level / DelHeat.LEVELS)
		local rect = rectAt(houseRects(), x, y)
		if rect then
			out.house, out.cut = rect.key, s.heatCut[rect.key] == true
			out.houseGcal = round2(houseHeat(s, lv)[rect.key] or 0)
		end
	elseif kind then
		out.heat, out.water = n.heat[key], n.water[key]
		if kind == PUMP then
			out.works = pumpWorks(s, key, needsPower)
		elseif kind == TAP then
			local tap = s.taps[key] or {}
			out.fed = n.water[key] ~= nil
			out.litres = math.floor((tonumber(tap.water) or 0) + 0.5)
			out.capacity = DelHeat.tapCapacity()
			out.fixtures, out.fillable = tap.fixtures or 0, tap.fillable or 0
			out.clean = DelHeat.tapClean()
			out.by = tap.by
		elseif kind == INLET then
			out.fed = n.inlets[key] ~= nil
			out.temp = hottest(s, n.inlets[key])
			local radius, floors, count = DelHeat.inletRadius(), DelHeat.INLET_FLOORS, 0
			for rkey, _ in pairs(s.rads) do
				local rx, ry, rz = DelHeat.unkey(rkey)
				if rx and math.abs(rx - x) <= radius and math.abs(ry - y) <= radius and math.abs(rz - z) <= floors then
					count = count + 1
				end
			end
			out.rads = count
			local safehouse = panelHouseAt(x, y, z)
			if safehouse then
				out.house = DelEcon.houseKey(safehouse)
				out.cut = s.heatCut[out.house] == true
				out.houseGcal = round2(houseHeat(s)[out.house] or 0)
			end
		end
	end
	reply(player, "info", out)
end

-- The valve of a radiator: a closed one takes no heat and is not billed.
-- Anybody at it but in somebody else's safehouse.
function Commands.valve(player, args)
	local x, y, z = coords(args)
	if not x then return end
	local s = state()
	local key = DelHeat.key(x, y, z)
	if s.nodes[key] ~= RADIATOR then return end
	if not DelHeat.isAdmin(player) then
		if not near(player, x, y, z) then return notify(player, "IGUI_DelHeat_ComeCloser") end
		if foreign(player, getCell():getGridSquare(x, y, z)) then return notify(player, "IGUI_DelHeat_Safehouse") end
	end
	s.closed[key] = (not s.closed[key]) or nil
	log(string.format("Valve: %s %s the radiator at %s", player:getUsername(), s.closed[key] and "closed" or "opened", key))
	changed(s)
	notify(player, s.closed[key] and "IGUI_DelHeat_ValveClosed" or "IGUI_DelHeat_ValveOpened")
end

-- The boiler under the cell, when the player stands near enough.
local function boilerNear(s, player, args)
	local x, y, z = coords(args)
	if not x then return nil end
	local anchor = s.cells[DelHeat.key(x, y, z)]
	local boiler = anchor and s.boilers[anchor]
	if not boiler then return nil end
	local ax, ay, az = DelHeat.unkey(anchor)
	if math.floor(player:getZ()) ~= az or DelHeat.distanceTo(ax, ay, DelHeat.sizeOf(BOILER, boiler.facing),
		player:getX(), player:getY()) > DelHeat.REACH then
		notify(player, "IGUI_DelHeat_TooFar")
		return nil
	end
	return boiler, anchor
end

-- { x, y, z (any boiler cell) }: fire on / off.
function Commands.toggle(player, args)
	local s = state()
	local boiler, anchor = boilerNear(s, player, args)
	if not boiler then return end
	boiler.on = not boiler.on
	pushStatus(s)
	notify(player, boiler.on and "IGUI_DelHeat_SwitchedOn" or "IGUI_DelHeat_SwitchedOff")
	log(string.format("Boiler %s: %s at %s", boiler.on and "on" or "off", player:getUsername(), anchor))
end

-- { x, y, z (any boiler cell), ids = { item id, ... } }: the items go into
-- the furnace until it is full.
function Commands.load(player, args)
	local s = state()
	local boiler, anchor, capacity, accept = holderNear(s, player, args)
	if not boiler or type(args.ids) ~= "table" then return end
	local fuelTable = DelHeat.fuelTable()
	local inventory = player:getInventory()
	local added = 0
	for _, id in ipairs(args.ids) do
		local room = capacity - (boiler.fuel or 0)
		if room <= 0.01 then break end
		local item = tonumber(id) and inventory:getItemWithIDRecursiv(tonumber(id))
		local value, how = DelHeat.fuelValue(item, fuelTable, accept)
		if value and how == "item" then
			if value <= room + 0.01 then
				local container = item:getContainer() or inventory
				player:removeFromHands(item)
				container:DoRemoveItem(item)
				sendRemoveItemFromContainer(container, item)
				boiler.fuel = boiler.fuel + value
				added = added + value
			end
		elseif value and how == "drain" then
			local take = math.min(value, room)
			local left = item:getCurrentUsesFloat()
			item:setUsedDelta(math.max(0, left - left * take / value))
			item:syncItemFields()
			boiler.fuel = boiler.fuel + take
			added = added + take
		elseif value and how == "fluid" then
			local fluid = item:getFluidContainer()
			local litres = fluid:getAmount()
			local take = math.min(value, room)
			fluid:adjustAmount(math.max(0, litres - litres * take / value))
			item:syncItemFields()
			boiler.fuel = boiler.fuel + take
			added = added + take
		end
	end
	pushStatus(s)
	if added > 0 then
		notify(player, "IGUI_DelHeat_Loaded", tostring(round1(added)), tostring(round1(boiler.fuel)))
		log(string.format("Fuel: %s +%.1f at %s, now %.1f", player:getUsername(), added, anchor, boiler.fuel))
	elseif capacity - (boiler.fuel or 0) <= 0.01 then
		notify(player, "IGUI_DelHeat_Full")
	else
		notify(player, "IGUI_DelHeat_NoRoom")
	end
end

-- ---------------------------------------------------------------------------
-- Construction sites
-- ---------------------------------------------------------------------------

-- The site under the cell: record, anchor, plan, footprint; nil when none.
local function siteAt(s, args)
	local x, y, z = coords(args)
	if not x then return nil end
	local anchor = s.cells[DelHeat.key(x, y, z)]
	local site = anchor and s.sites[anchor]
	local plan = site and DelHeat.SITE_PLANS[site.name]
	if not plan then return nil end
	if type(site.have) ~= "table" then site.have = {} end
	return site, anchor, plan, DelHeat.siteSize(DelHeat.siteShape(site.name), site.facing)
end

-- { x, y, z (any cell of a site) }: the player's materials the site still
-- needs go into it, as many as it takes. Anybody may carry them in.
function Commands.siteDeliver(player, args)
	local s = state()
	local site, anchor, plan, size = siteAt(s, args)
	if not site then return end
	local ax, ay, az = DelHeat.unkey(anchor)
	if not near(player, ax, ay, az, size) then return notify(player, "IGUI_DelHeat_ComeCloser") end
	local inventory = player:getInventory()
	local moved = 0
	for i, entry in ipairs(plan.needs) do
		local still = entry.count - (tonumber(site.have[i]) or 0)
		if still > 0 then
			local items = inventory:getAllEvalRecurse(function(item)
				return DelHeat.needTakes(entry, item)
			end)
			for j = 0, items:size() - 1 do
				if still <= 0 then break end
				local item = items:get(j)
				local took = 0
				if entry.uses then
					took = math.min(still, item:getCurrentUses())
					for _ = 1, took do
						item:UseAndSync()
					end
				else
					local container = item:getContainer() or inventory
					player:removeFromHands(item)
					container:DoRemoveItem(item)
					sendRemoveItemFromContainer(container, item)
					took = 1
				end
				still = still - took
				site.have[i] = (tonumber(site.have[i]) or 0) + took
				moved = moved + took
			end
		end
	end
	if moved > 0 then
		notify(player, "IGUI_DelHeat_SiteDelivered", tostring(moved))
		log(string.format("Site: %s carried %d into %s at %s", player:getUsername(), moved, site.name, anchor))
	else
		notify(player, "IGUI_DelHeat_SiteNothing")
	end
	reply(player, "refresh")
end

local function hasMask(player)
	return player:getInventory():getAllEvalRecurse(function(item)
		return item:hasTag(ItemTag.WELDING_MASK) or item:getType() == "WeldingMask"
	end):size() > 0
end

-- { x, y, z (any cell of a site) }: with every material in, the site becomes
-- its structure. A player needs the rights of the part, a pipe wrench, the
-- skills and (where the plan says) a welding mask, and gets the experience;
-- an admin finishes any site at once.
function Commands.siteFinish(player, args)
	local s = state()
	local site, anchor, plan, size = siteAt(s, args)
	if not site then return end
	local who = builderOf(player, site.name)
	if not who then return end
	local ax, ay, az = DelHeat.unkey(anchor)
	if who == "player" then
		if not near(player, ax, ay, az, size) then return notify(player, "IGUI_DelHeat_ComeCloser") end
		for i, entry in ipairs(plan.needs) do
			if (tonumber(site.have[i]) or 0) < entry.count then return notify(player, "IGUI_DelHeat_SiteMissing") end
		end
		for _, skill in ipairs(plan.skills or {}) do
			if player:getPerkLevel(Perks.FromString(skill[1])) < skill[2] then
				return notify(player, "IGUI_DelHeat_SiteSkill", tostring(skill[2]), "IGUI_perks_" .. skill[1])
			end
		end
		if plan.mask and not hasMask(player) then return notify(player, "IGUI_DelHeat_SiteNeedMask") end
	end
	local cells = structCells(ax, ay, az, size)
	s.sites[anchor] = nil
	for _, cell in ipairs(cells) do
		local ckey = DelHeat.key(cell.x, cell.y, cell.z)
		s.nodes[ckey], s.cells[ckey] = nil, nil
	end
	putStructure(s, site.name, anchor, site.facing, cells, player:getUsername())
	if who == "player" then
		for _, xp in ipairs(plan.xp or {}) do
			addXp(player, Perks.FromString(xp[1]), xp[2])
		end
	end
	redrawAround(s, cells)
	changed(s)
	if site.name == "turbine" and DelHeat.powerChanged then DelHeat.powerChanged() end
	notify(player, "IGUI_DelHeat_SiteBuilt")
	log(string.format("Site finished: %s (%s) %s at %s", player:getUsername(), who, site.name, anchor))
end

-- ---------------------------------------------------------------------------
-- A petrol tank filled from a vehicle
-- ---------------------------------------------------------------------------

-- { x, y, z (any cell of a petrol tank), vehicle (id), part (id), litres,
-- quiet }: pumps the petrol of the vehicle's tank (a tanker's storage or its
-- own fuel tank) over - litres of it (the client's DH_PumpAction sends it
-- litre by litre, as a gas pump fills a car), all with no litres - until
-- the store is full or the tank empty. quiet: no "pumped" message, the
-- client shows the sum. Anybody may do it, as anybody may load fuel; the
-- vehicle stands within VEHICLE_REACH.
function Commands.pumpVehicle(player, args)
	local s = state()
	local x, y, z = coords(args)
	if not x then return end
	local anchor = s.cells[DelHeat.key(x, y, z)]
	local store = anchor and s.stores[anchor]
	if not store or store.type ~= "petrol" then return end
	local ax, ay, az = DelHeat.unkey(anchor)
	local size = DelHeat.sizeOf(STORE, store.facing)
	if not near(player, ax, ay, az, size) then return notify(player, "IGUI_DelHeat_ComeCloser") end
	local vehicle = getVehicleById(tonumber(args.vehicle) or -1)
	local part = vehicle and vehicle:getPartById(tostring(args.part))
	if not part or not part:isContainer() or not DelHeat.VEHICLE_FUEL[part:getContainerContentType()] then
		return notify(player, "IGUI_DelHeat_PumpNoVehicle")
	end
	if DelHeat.distanceTo(ax, ay, size, vehicle:getX(), vehicle:getY()) > DelHeat.VEHICLE_REACH then
		return notify(player, "IGUI_DelHeat_PumpNoVehicle")
	end
	local perLitre = DelHeat.petrolPerLitre()
	if perLitre <= 0 then return end
	local room = DelHeat.storeCapacity() - (tonumber(store.fuel) or 0)
	local inTank = part:getContainerContentAmount()
	local litres = math.min(inTank, room / perLitre)
	local asked = tonumber(args.litres)
	if asked then litres = math.min(litres, math.max(0, asked)) end
	if room <= 0.01 then return notify(player, "IGUI_DelHeat_PumpFull") end
	if inTank < 0.05 then return notify(player, "IGUI_DelHeat_PumpEmpty") end
	if litres < 0.01 then return end
	part:setContainerContentAmount(inTank - litres)
	vehicle:transmitPartModData(part)
	store.fuel = (tonumber(store.fuel) or 0) + litres * perLitre
	pushStatus(s)
	if not args.quiet then
		notify(player, "IGUI_DelHeat_PumpDone", tostring(round1(litres)), tostring(round1(store.fuel)))
	end
	log(string.format("Pumped: %s %.1f l from vehicle %s (%s) into the store at %s, now %.1f", player:getUsername(),
		litres, tostring(args.vehicle), tostring(args.part), anchor, store.fuel))
end

-- The client asks for the picture after it connects.
function Commands.sync(player)
	local s = state()
	reply(player, "heat", { levels = levels(s) })
	reply(player, "status", statusOf(s))
end

-- ---------------------------------------------------------------------------
-- Time
-- ---------------------------------------------------------------------------

local function everyMinute()
	local s = state()
	local n = network(s)
	local loads = boilerLoads(s, n)
	local waterCapacity, intakeRate = DelHeat.waterCapacity(), DelHeat.intakeRate()
	local heatUp, coolDown = DelHeat.heatUpPerMinute(), DelHeat.coolDownPerMinute()
	local air = ambient()
	local any = false
	local fuelCapacity = DelHeat.fuelCapacity()
	for key, boiler in pairs(s.boilers) do
		any = true
		-- A station boiler takes from the fuel stores it touches when its own
		-- furnace runs low (below a tenth).
		if boiler.model == "steam" and (tonumber(boiler.fuel) or 0) < fuelCapacity * 0.1 then
			for _, store in ipairs(storesOf(s, key, boiler)) do
				local room = fuelCapacity - (tonumber(boiler.fuel) or 0)
				local take = math.min(room, tonumber(store.fuel) or 0)
				if take > 0 then
					store.fuel = (tonumber(store.fuel) or 0) - take
					boiler.fuel = (tonumber(boiler.fuel) or 0) + take
				end
			end
		end
		local fuel, water = tonumber(boiler.fuel) or 0, tonumber(boiler.water) or 0
		local temp = tonumber(boiler.temp) or air
		local gives = loads[key] and loads[key].gives or 0
		water = math.min(waterCapacity, water + (n.supply[key] or 0) * intakeRate / 60)
		if boiler.on and fuel > 0 and water > 0 then
			fuel = math.max(0, fuel - DelHeat.burnFor(gives) / 60)
			water = math.max(0, water - DelHeat.waterFor(gives) / 60)
			temp = math.min(DelHeat.WATER_MAX, temp + heatUp)
		elseif temp > air then
			temp = math.max(air, temp - coolDown)
		else
			temp = air
		end
		boiler.fuel, boiler.water, boiler.temp = fuel, water, temp
	end
	if any then pushHeat(s, false, loads) end
	-- A turbine runs while a working boiler hot enough feeds it; it gives
	-- its full power while that boiler raises all the steam its network
	-- would take (share, DelHeat.checkLoad in DH_Power.lua).
	local switched, reshared = false, false
	for key, turbine in pairs(s.turbines) do
		local runs, share = false, 0
		for _, bkey in ipairs(n.turbines[key] or {}) do
			local boiler = s.boilers[bkey]
			if boiler and boiler.on and (tonumber(boiler.fuel) or 0) > 0 and (tonumber(boiler.water) or 0) > 0
				and (tonumber(boiler.temp) or 0) >= DelHeat.TURBINE_TEMP then
				runs = true
				share = math.max(share, loads[bkey] and loads[bkey].fullShare or 1)
			end
		end
		share = runs and math.floor(share * 100 + 0.5) / 100 or 1
		if share ~= (tonumber(turbine.share) or 1) then
			turbine.share = share < 1 and share or nil
			reshared = true
		end
		if runs ~= (turbine.running == true) then
			turbine.running = runs
			switched = true
			log("Turbine at " .. key .. (runs and " started" or " stopped"))
		end
	end
	if switched then
		pushStatus(s)
		if DelHeat.powerChanged then DelHeat.powerChanged() end
	elseif reshared and DelHeat.checkLoad then
		DelHeat.checkLoad()
	end
end

-- The power lines changed (DH_Power.lua): the turbines' load goes with them.
function DelHeat.heatChanged()
	dirty = true
end

-- Power is read only where the square is loaded; elsewhere a pump or an
-- intake keeps the state it was last seen in.
-- ---------------------------------------------------------------------------
-- Water units
-- ---------------------------------------------------------------------------

-- Litres a fixture holds when neither its sprite nor its modData says.
local FIXTURE_LITRES = 20

local function spriteNumber(props, name)
	if not props:has(name) then return nil end
	return tonumber(props:get(name))
end

-- A sink, a toilet, a bath, a shower: what vanilla lets a player plumb
-- (sprite flag waterPiped). Tops it up from `water`; returns the litres it
-- took and whether it takes water at all. One plumbed to a barrel upstairs is
-- left to its barrel, one on the mains (still on) needs nothing.
--
-- Where the water of a fixture lives (javap IsoObject, 2026-11-20): a fluid
-- container if it has one (rare); otherwise its "reserve" - modData
-- waterAmount / waterMaxAmount, falling back to the sprite's properties of the
-- same names. The game reads and spends the reserve itself (getFluidAmount,
-- useFluid -> setReserveWaterAmount), but only of an "unmoved" fixture:
-- modData canBeWaterPiped not true. A fixture a player has carried has it
-- true (ISMoveableSpriteProps) and takes no reserve until plumbed; the unit
-- plumbs it, as vanilla's ISPlumbItem does, by setting it false. Reserve water
-- is always clean (getInfiniteWaterType), TapClean only reaches a container.
local function fillFixture(object, props, water, fluid)
	if object:getUsesExternalWaterSource() then return 0, false end
	if object:getFluidCapacity() >= 9999 then return 0, false end
	local tank = object:getFluidContainer()
	if tank and tank:getCapacity() > 0 then
		local before = tank:getAmount()
		local give = math.min(tank:getCapacity() - before, water)
		if give < 0.5 then return 0, true end
		object:emptyFluid()
		object:addFluid(fluid, before + give)
		object:transmitModData()
		return math.max(0, tank:getAmount() - before), true
	end
	local md = object:getModData()
	local moved = md.canBeWaterPiped == true
	local amount = tonumber(md.waterAmount) or spriteNumber(props, "waterAmount") or 0
	local max = tonumber(md.waterMaxAmount) or spriteNumber(props, "waterMaxAmount")
		or tonumber(md.waterAmount) or spriteNumber(props, "waterAmount") or 0
	if max <= 0 then max = FIXTURE_LITRES end
	amount = math.max(0, math.min(max, amount))
	local give = math.min(max - amount, water)
	if give < 0.5 and not moved and md.waterMaxAmount ~= nil then return 0, true end
	if give < 0.5 then give = 0 end
	md.canBeWaterPiped = false
	md.waterMaxAmount = max
	md.waterAmount = amount + give
	object:transmitModData()
	return give, true
end

-- Every ten game minutes: the tank takes in what the intake's water brings,
-- then tops up the plumbing within the radius. What a fixture really took is
-- measured on its tank, so one the game would not fill costs nothing.
local function serveTap(s, n, key, tap)
	local capacity = DelHeat.tapCapacity()
	local water = math.min(capacity, tonumber(tap.water) or 0)
	if n.water[key] ~= nil then water = math.min(capacity, water + DelHeat.intakeRate() / 6) end
	local x, y, z = DelHeat.unkey(key)
	local radius, floors = DelHeat.tapRadius(), DelHeat.INLET_FLOORS
	local fluid = DelHeat.tapClean() and FluidType.Water or FluidType.TaintedWater
	local fixtures, fillable = 0, 0
	local cell = getCell()
	for fz = z - floors, z + floors do
		for fy = y - radius, y + radius do
			for fx = x - radius, x + radius do
				local square = cell:getGridSquare(fx, fy, fz)
				if square then
					local objects = square:getObjects()
					for i = 0, objects:size() - 1 do
						local object = objects:get(i)
						local sprite = object:getSprite()
						local props = sprite and sprite:getProperties()
						if props and props:has(IsoFlagType.waterPiped) then
							fixtures = fixtures + 1
							local took, takes = fillFixture(object, props, water, fluid)
							if takes then fillable = fillable + 1 end
							water = math.max(0, water - took)
						end
					end
				end
			end
		end
	end
	local changed = math.floor(water) ~= math.floor(tonumber(tap.water) or 0)
		or fixtures ~= tap.fixtures or fillable ~= tap.fillable
	tap.water, tap.fixtures, tap.fillable = water, fixtures, fillable
	return changed
end

local function everyTenMinutes()
	local s = state()
	local any = false
	local n = network(s)
	for key, tap in pairs(s.taps) do
		any = true
		local x, y, z = DelHeat.unkey(key)
		-- An unloaded unit waits: there is nobody near to use the water.
		if x and getCell():getGridSquare(x, y, z) then serveTap(s, n, key, tap) end
	end
	for key, was in pairs(s.pumps) do
		any = true
		local x, y, z = DelHeat.unkey(key)
		local square = x and getCell():getGridSquare(x, y, z)
		if square then
			local now = hasPower(square)
			if now ~= was then
				s.pumps[key] = now
				dirty = true
			end
		end
	end
	for key, _ in pairs(s.panels) do
		keepPanel(s, key)
	end
	-- The houses read again, for an overload to trip or clear soon.
	readPanels(s)
	if DelHeat.checkLoad then DelHeat.checkLoad() end
	checkHeatCut(s)
	for key, intake in pairs(s.intakes) do
		any = true
		local x, y, z = DelHeat.unkey(key)
		local square = x and getCell():getGridSquare(x, y, z)
		if square then
			local now = hasPower(square)
			if now ~= intake.powered then
				intake.powered = now
				dirty = true
			end
		end
	end
	for _, _ in pairs(s.boilers) do
		any = true
		break
	end
	if not any then return end
	pushHeat(s, false)
	pushStatus(s)
end

local function onInitGlobalModData()
	state()
	dirty = true
end

Events.OnInitGlobalModData.Add(onInitGlobalModData)
Events.EveryOneMinute.Add(everyMinute)
Events.EveryTenMinutes.Add(everyTenMinutes)

local function onClientCommand(module, command, player, args)
	if module ~= MODULE then return end
	local handler = Commands[command]
	if not handler then return end
	handler(player, args or {})
end
Events.OnClientCommand.Add(onClientCommand)
