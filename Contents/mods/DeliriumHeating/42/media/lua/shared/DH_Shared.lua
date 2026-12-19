-- Delirium Heating - definitions shared by client and server.
--
-- District heating. A water intake (2x2 cells, by a river or a lake) pumps
-- water into the pipes; a boiler house (2x3) takes it, burns fuel and heats
-- it; pipes laid on the ground carry it, pump stations push it further; at
-- a house the pipe ends in a heat unit, and the radiators within its radius
-- warm the rooms the way a vanilla fireplace does (IsoHeatSource, made by
-- the server and each client for loaded radiators).
--
-- The network lives in the server's ModData as cells, "x,y,z" -> kind:
--   "p" pipe, "u" pump, "i" heat unit, "b" boiler cell, "w" intake cell,
--   "r" radiator (takes its cell but joins no pipe).
-- The world objects are only its picture. A pump and a heat unit stand on a
-- pipe of their own: their cell shows a pipe sprite (by its neighbours) and
-- the device sprite on top of it.
--
-- Pipes in the air: above the ground a pipe needs no floor. It is laid
-- from a floor of its level out into the air, or from the level below (the
-- cursor lifted a level). A pipe joins the pipe right above or below it, and
-- the lower one shows a riser.
--
-- Tiles: tileset delheat_01,
--   0..15   pipe by neighbour mask (N = 1, E = 2, S = 4, W = 8),
--   16, 42  pump along an east-west pipe, along a north-south one,
--   17, 38..40  heat unit at the north, west, south, east edge of its cell,
--   18..21  radiator at the same four edges,
--   22..27  boiler with its front to the south, 3 wide x 2 deep (dy * 3 + dx),
--   28..33  boiler with its front to the east, 2 wide x 3 deep (dy * 2 + dx),
--   34..37  water intake, 2 x 2 (dy * 2 + dx),
--   41      riser: the pipe going up to the cell above,
--   43      pipe support: a steel lattice post one level high, only for the look,
--   44..47  water unit at the north, west, south, east edge of its cell,
--   48..63  cold water pipe by neighbour mask, 64 its riser,
--   65, 66  pallets of 50 heating / cold water pipes (moveable tiles),
--   67..70  pipe mill with its front to the south, 2 x 2 (dy * 2 + dx),
--   71..74  pipe mill with its front to the east,
--   75..78  house power panel at the north, west, south, east edge of its cell,
--   80..95  transformers with a lamp for the connected utility poles,
--   96..107 power station boiler, front to the south 3 x 2, to the east 2 x 3,
--   108..127 turbine set, generator to the east 5 x 2, to the south 2 x 5;
--   128..163 fuel stores: petrol, gas, coal, each as the boiler (S, then E),
--   168..203 construction sites: as a boiler (S 3 x 2, E 2 x 3), as a
--            turbine set (E 5 x 2, S 2 x 5), as an intake (2 x 2);
-- (dx, dy) counted from the structure's north-west cell, its anchor.
--
-- Where things join. Every side of a cell either takes no pipe or takes one
-- of a medium: "h" the heating pipe (hot water), "c" the cold water pipe,
-- "*" either. A heating pipe and a heat unit are "h" on all four sides, a
-- cold water pipe and a water unit "c"; a pump is "*" along its axis only
-- (its sprite carries its own length of pipe, there is no pipe sprite under
-- it); a boiler and an intake only at their outlets (PORTS below: the
-- boiler takes the cold water in at one and gives the hot out at the other,
-- the intake gives cold water). Two cells join when both sides they share
-- take a pipe and neither medium excludes the other; the water of a medium
-- passes only sides of its own medium or "*", so a pump between a cold and a
-- hot pipe joins both on the picture but mixes nothing. Up and down, pipes
-- join the same way, by the medium of the whole cell.
--
-- Who builds: an admin anything; any player the radiators and the pipe
-- mill; the head and staff of an organization with the heat supply activity
-- (Delirium Economy) the rest - pipes, heat units, pumps, intakes, boiler
-- houses.
--
-- The house power panel (prototype, 2026-11-28) is a vanilla IsoGenerator
-- built from a hidden item (DelHeat.PanelGen_<facing>): it powers the house
-- around it the way a generator does (GeneratorTileRange, three floors), and
-- the server keeps it full and switched on. It stands outside: a generator
-- on an inside square makes the building toxic (IsoGenerator.update).
--
-- The pipe mill (2x2) is no part of the network: a workshop machine that,
-- with power, makes MILL_PIPES pipes of either kind out of a sheet of metal
-- (welding by hand gives 2).

require "DE_Shared"

DelHeat = DelHeat or {}
DelHeat.MODULE = "DelHeat"
DelHeat.STATE_KEY = "DelHeat_State"
DelHeat.TILESET = "delheat_01_"

DelHeat.PIPE, DelHeat.PUMP, DelHeat.INLET = "p", "u", "i"
DelHeat.RADIATOR, DelHeat.BOILER, DelHeat.INTAKE = "r", "b", "w"
DelHeat.SUPPORT = "s"
-- Water unit: the heat unit's twin for the intake's cold water. It keeps a
-- tank filled from the pipe and tops up the sinks, toilets and baths around.
DelHeat.TAP = "t"
-- The cold water pipe: from an intake to the boilers and the water units.
DelHeat.COLD = "c"
DelHeat.MILL = "m"
DelHeat.PANEL = "e"
-- Power station: the turbine set (turbine and generator on one foundation,
-- 5 x 2). Its boiler is a boiler house of another look (boiler.model =
-- "steam"): the same kind, water, fuel and heat.
DelHeat.TURBINE = "n"
-- Fuel stores of the power station's boiler (3 x 2 as a boiler): a petrol
-- tank, a gas tank, a coal feeder. A store touching a station boiler tops
-- its furnace up as it burns. store.type = "petrol" | "gas" | "coal".
DelHeat.STORE = "q"
-- A construction site of a big structure (SITE_PLANS below): the frame on
-- its footprint, the materials carried in so far. site.name = the part.
DelHeat.SITE = "k"
DelHeat.HOT_WATER, DelHeat.COLD_WATER, DelHeat.ANY_WATER = "h", "c", "*"

-- Kind -> the name the commands, the items and the translations use.
DelHeat.NAME = { p = "pipe", u = "pump", i = "inlet", r = "radiator", b = "boiler", w = "intake", s = "support", t = "tap", c = "coldpipe", m = "mill", e = "panel", n = "turbine", q = "store", k = "site" }
-- What a player builds each of, and gets back when it is taken apart.
DelHeat.ITEM = {
	pipe = "DelHeat.Pipe", pump = "DelHeat.Pump", inlet = "DelHeat.Inlet",
	radiator = "DelHeat.Radiator", boiler = "DelHeat.Boiler", intake = "DelHeat.Intake",
	support = "DelHeat.Support", tap = "DelHeat.WaterUnit", coldpipe = "DelHeat.ColdPipe",
	mill = "DelHeat.PipeMill", panel = "DelHeat.PowerPanel",
	steamboiler = "DelHeat.SteamBoiler", turbine = "DelHeat.TurbineSet",
	petroltank = "DelHeat.PetrolTank", gastank = "DelHeat.GasTank", coalfeeder = "DelHeat.CoalFeeder",
}
-- Fuel stores: part name -> store type and back.
DelHeat.STORE_TYPES = { petroltank = "petrol", gastank = "gas", coalfeeder = "coal" }
DelHeat.STORE_NAMES = { petrol = "petroltank", gas = "gastank", coal = "coalfeeder" }
-- The tool a player needs on them to build or take apart.
DelHeat.TOOL = "Base.PipeWrench"

-- The organization activity (Delirium Economy) the admin ticks for a heat
-- supply company: only its head and staff build and take apart the network.
-- Also a metered service: the radiators of a safehouse are billed in Gcal.
DelHeat.ACTIVITY = "heating"
if DelEcon.METERED and DelEcon.addService then
	DelEcon.addService(DelHeat.ACTIVITY, "IGUI_DelHeat_Activity", false, "IGUI_DelHeat_GcalUnit")
elseif DelEcon.addActivity then
	DelEcon.addActivity(DelHeat.ACTIVITY, "IGUI_DelHeat_Activity")
end
-- The power supply company: connects the vanilla utility poles, puts up
-- house panels. It is also a metered service of the safehouses: a panel
-- meters its house in kWh, the month's bill is kWh x the company's price
-- (Delirium Economy, DelEcon.METERED; an older Economy only has the activity).
DelHeat.POWER_ACTIVITY = "power"
if DelEcon.METERED and DelEcon.addService then
	DelEcon.addService(DelHeat.POWER_ACTIVITY, "IGUI_DelHeat_PowerActivity", false, "IGUI_DelHeat_Kwh")
elseif DelEcon.addActivity then
	DelEcon.addActivity(DelHeat.POWER_ACTIVITY, "IGUI_DelHeat_PowerActivity")
end
-- The idle draw of a vanilla generator, in its own consumption units
-- (IsoGenerator.setSurroundingElectricity starts the sum with it): a house
-- panel does not bill it.
DelHeat.GENERATOR_IDLE = 0.02

-- ---------------------------------------------------------------------------
-- Power lines on the vanilla utility poles (appliances_com_01: base 88 or 94
-- on level 0, 89 / 95 on level 1, the crossarm 90..93 on level 2). A player
-- connects a pole; the connected poles wired to each other (the map's own
-- wires, server/DH_PoleData.lua) make a network, powered when it has a
-- source. A connected pole shows a transformer with a lamp on level 2:
-- green with power, dark without. A house panel takes the power of a
-- connected pole within PANEL_REACH cells.
-- ---------------------------------------------------------------------------

DelHeat.POLE_TILESET = "appliances_com_01_"
-- Sprites of a pole by level: what the player may click.
DelHeat.POLE_PARTS = { [88] = 0, [94] = 0, [89] = 1, [95] = 1, [90] = 2, [91] = 2, [92] = 2, [93] = 2 }
DelHeat.POLE_LAMP_Z = 2
-- Lamp transformers: LAMP_FIRST + 2 * (variant - 1) + (1 when lit); the
-- variants are crossarm + side (art/lamp_transformers.py).
DelHeat.LAMP_FIRST = 80
DelHeat.LAMP_VARIANTS = { "92a", "92b", "93a", "93b", "90a", "90b", "91a", "91b" }
DelHeat.POLE_WIRE = "Base.ElectricWire"
DelHeat.PANEL_REACH = 10
DelHeat.POLE_TIME = 300

-- Poles of our own, built of the vanilla pole sprites, for the places the
-- map has none. By the line they carry, as vanilla sets them: base, middle,
-- crossarm (levels 0, 1, 2) and the lamp variant.
--   x  along x (screen down-right)   y  along y (screen down-left)
--   se the diagonal x + 1, y + 1     ne the diagonal x + 1, y - 1
DelHeat.POLE_DIRS = {
	x = { base = 94, mid = 95, arm = 92, lamp = 1 },
	y = { base = 88, mid = 89, arm = 93, lamp = 3 },
	se = { base = 88, mid = 89, arm = 90, lamp = 5 },
	ne = { base = 88, mid = 89, arm = 91, lamp = 7 },
}
DelHeat.POLE_DIR_ORDER = { "x", "y", "se", "ne" }
DelHeat.POLE_ITEM = "DelHeat.PowerPole"
DelHeat.POWER_TOOL = "Base.Hammer"
DelHeat.POLE_BUILD_TIME = 600
-- A wire between two poles: along x, y or a diagonal, at most WIRE_SPAN
-- cells; one electric wire per WIRE_PER cells.
DelHeat.WIRE_SPAN = 50
DelHeat.WIRE_PER = 5
DelHeat.WIRE_TIME = 300

-- The direction from one pole to the other ("x", "y", "se", "ne") and the
-- length in cells, or nil when it is none of the eight.
function DelHeat.wireDir(ax, ay, bx, by)
	local dx, dy = bx - ax, by - ay
	if dx == 0 and dy == 0 then return nil end
	if dy == 0 then return "x", math.abs(dx) end
	if dx == 0 then return "y", math.abs(dy) end
	if math.abs(dx) ~= math.abs(dy) then return nil end
	return (dx > 0) == (dy > 0) and "se" or "ne", math.abs(dx)
end

function DelHeat.wiresFor(length)
	return math.max(1, math.ceil(length / DelHeat.WIRE_PER))
end

function DelHeat.lampSprite(variant, lit)
	return DelHeat.TILESET .. tostring(DelHeat.LAMP_FIRST + 2 * ((tonumber(variant) or 1) - 1) + (lit and 1 or 0))
end

-- nil, or { lit = bool } for a lamp transformer sprite.
function DelHeat.lampOf(name)
	if not name or string.sub(name, 1, #DelHeat.TILESET) ~= DelHeat.TILESET then return nil end
	local index = tonumber(string.sub(name, #DelHeat.TILESET + 1))
	if not index or index < DelHeat.LAMP_FIRST or index >= DelHeat.LAMP_FIRST + 2 * #DelHeat.LAMP_VARIANTS then
		return nil
	end
	return { lit = (index - DelHeat.LAMP_FIRST) % 2 == 1 }
end

-- The level of a vanilla pole part, or nil when the object is none.
function DelHeat.polePartLevel(object)
	local sprite = object and object.getSprite and object:getSprite()
	local name = sprite and sprite:getName()
	if not name or string.sub(name, 1, #DelHeat.POLE_TILESET) ~= DelHeat.POLE_TILESET then return nil end
	return DelHeat.POLE_PARTS[tonumber(string.sub(name, #DelHeat.POLE_TILESET + 1)) or -1]
end

-- The lamp on a pole as the client sees it: nil (not connected) or { lit }.
function DelHeat.poleLamp(x, y)
	local square = getCell():getGridSquare(x, y, DelHeat.POLE_LAMP_Z)
	if not square then return nil end
	local objects = square:getObjects()
	for i = 0, objects:size() - 1 do
		local sprite = objects:get(i):getSprite()
		local lamp = DelHeat.lampOf(sprite and sprite:getName())
		if lamp then return lamp end
	end
	return nil
end

-- By the pipe a pump stands along: "E" east-west, "S" north-south.
DelHeat.SPRITE_PUMP = { E = 16, S = 42 }
DelHeat.PUMP_FACINGS = { "E", "S" }
DelHeat.SPRITE_INLET = { N = 17, W = 38, S = 39, E = 40 }
DelHeat.SPRITE_RISER = 41
DelHeat.SPRITE_RADIATOR = { N = 18, W = 19, S = 20, E = 21 }
DelHeat.SPRITE_BOILER = { S = 22, E = 28 }
DelHeat.SPRITE_INTAKE = 34
DelHeat.SPRITE_SUPPORT = 43
DelHeat.SPRITE_TAP = { N = 44, W = 45, S = 46, E = 47 }
DelHeat.SPRITE_COLD = 48
DelHeat.SPRITE_COLD_RISER = 64
-- Pallets of 50 pipes: moveable tiles, not a part of the network.
DelHeat.SPRITE_PALLET = { pipe = 65, coldpipe = 66 }
DelHeat.SPRITE_MILL = { S = 67, E = 71 }
DelHeat.SPRITE_PANEL = { N = 75, W = 76, S = 77, E = 78 }
-- Power station: the boiler (as SPRITE_BOILER) and the turbine set, "E"
-- 5 wide x 2 deep (the generator at the east end), "S" 2 x 5 (at the south).
DelHeat.SPRITE_STEAM_BOILER = { S = 96, E = 102 }
DelHeat.SPRITE_TURBINE = { E = 108, S = 118 }
-- Fuel stores, as SPRITE_BOILER (front to the south 3 x 2, to the east 2 x 3).
DelHeat.SPRITE_STORE = { petrol = { S = 128, E = 134 }, gas = { S = 140, E = 146 }, coal = { S = 152, E = 158 } }
-- Construction sites by the footprint they take: as a boiler (both boilers
-- and the fuel stores), as a turbine set, as an intake.
DelHeat.SPRITE_SITE = { boiler = { S = 168, E = 174 }, turbine = { E = 180, S = 190 }, intake = { S = 200 } }
-- The power station's boiler burns only these (the boiler house anything
-- in FuelTable).
DelHeat.STATION_FUELS = { petrol = true, gas = true, coal = true }
DelHeat.COAL_TYPES = { ["Base.Charcoal"] = true, ["Base.CharcoalCrafted"] = true, ["Base.Coke"] = true }
DelHeat.GAS_TYPES = { ["Base.PropaneTank"] = true }
-- A petrol tank is filled from a vehicle standing by it: a tanker's storage
-- (tsarslib's TruckTank: the M967 trailer) or a vehicle's own fuel tank.
DelHeat.VEHICLE_FUEL = { ["Gasoline Storage"] = true, ["Gasoline"] = true }
-- Cells from the tank's footprint to the vehicle's centre.
DelHeat.VEHICLE_REACH = 8
DelHeat.TURBINE_FACINGS = { "E", "S" }
DelHeat.TURBINE_SIZE = { E = { w = 5, h = 2 }, S = { w = 2, h = 5 } }
-- A turbine runs on the hot water ("steam") of a working boiler at least
-- this hot.
DelHeat.TURBINE_TEMP = 80
-- A pole within this many cells of the set's footprint takes its power.
DelHeat.STATION_REACH = 10
-- The hidden generator item of a panel at this edge.
DelHeat.PANEL_GEN = "DelHeat.PanelGen_"
-- The four edges of a cell a radiator or a heat unit stands at.
DelHeat.RADIATOR_FACINGS = { "N", "W", "S", "E" }
DelHeat.BOILER_FACINGS = { "S", "E" }
DelHeat.BOILER_SIZE = { S = { w = 3, h = 2 }, E = { w = 2, h = 3 } }
DelHeat.INTAKE_SIZE = { w = 2, h = 2 }
DelHeat.MILL_SIZE = { w = 2, h = 2 }
-- Pipe mill: pipes out of one sheet of metal, sheets one run takes at most,
-- game ticks of work per sheet.
DelHeat.MILL_SHEET = "Base.SheetMetal"
DelHeat.MILL_PIPES = 4
DelHeat.MILL_BATCH = 10
DelHeat.MILL_TIME = 60

-- ---------------------------------------------------------------------------
-- Construction sites. The big structures are not made in the hands: the
-- staff lay a site out on the structure's footprint, anybody carries the
-- materials in by parts, and when all are in a builder with the skills (the
-- organization, a pipe wrench, a welding mask where `mask`) finishes it into
-- the structure. A site taken apart drops what was carried in on the ground.
--   needs: { types (any of them), count, uses = true: counted in uses of a
--            drainable (a blowtorch, a bucket of concrete), label: the
--            translation key when the item's own name will not do }
--   time: game ticks of the finishing work; skills / xp: { perk, level }.
-- ---------------------------------------------------------------------------

DelHeat.CONCRETE = { "Base.BucketConcreteFull", "Base.BucketCarvedConcreteFull", "Base.BucketClayCement",
	"Base.BucketCarvedClayCement" }

local function need(fullType, count, uses)
	return { types = { fullType }, count = count, uses = uses == true }
end

-- A bucket of concrete holds 4 uses.
local function concrete(count)
	return { types = DelHeat.CONCRETE, count = count, uses = true, label = "IGUI_DelHeat_SiteConcrete" }
end

-- The parts built on a site, in the order the menu shows them.
DelHeat.SITE_PARTS = { "boiler", "intake", "steamboiler", "turbine", "petroltank", "gastank", "coalfeeder" }
DelHeat.SITE_PLANS = {
	boiler = { time = 1000, mask = true, skills = { { "MetalWelding", 7 } }, xp = { { "MetalWelding", 100 } }, needs = {
		need("Base.SheetMetal", 20), need("Base.MetalPipe", 10), need("Base.MetalBar", 10), need("Base.ClayBrick", 60),
		need("Base.Screws", 20), need("Base.NutsBolts", 8), need("Base.BlowTorch", 10, true) } },
	intake = { time = 600, mask = true, skills = { { "MetalWelding", 5 }, { "Electricity", 4 } },
		xp = { { "MetalWelding", 50 }, { "Electricity", 30 } }, needs = {
		need("Base.SheetMetal", 6), need("Base.MetalPipe", 6), need("Base.MetalBar", 4), need("Base.EngineParts", 2),
		need("Base.RubberHose", 2), need("Base.ElectricWire", 6), need("Base.ElectronicsScrap", 15),
		need("Base.Screws", 20), need("Base.BlowTorch", 8, true) } },
	steamboiler = { time = 1000, mask = true, skills = { { "MetalWelding", 7 } }, xp = { { "MetalWelding", 100 } }, needs = {
		need("Base.SheetMetal", 20), need("Base.MetalPipe", 10), need("Base.MetalBar", 10), need("Base.ClayBrick", 60),
		need("Base.Screws", 20), need("Base.NutsBolts", 8), need("Base.BlowTorch", 10, true) } },
	turbine = { time = 1200, mask = true, skills = { { "MetalWelding", 6 }, { "Electricity", 5 } },
		xp = { { "MetalWelding", 80 }, { "Electricity", 80 } }, needs = {
		need("Base.SheetMetal", 80), need("Base.MetalPipe", 25), need("Base.MetalBar", 25), need("Base.EngineParts", 40),
		need("Base.ElectricWire", 50), need("Base.ElectronicsScrap", 50), need("Base.Screws", 120), need("Base.NutsBolts", 10),
		need("Base.BlowTorch", 50, true), concrete(40) } },
	petroltank = { time = 800, mask = true, skills = { { "MetalWelding", 4 } }, xp = { { "MetalWelding", 50 } }, needs = {
		need("Base.SheetMetal", 20), need("Base.MetalPipe", 4), need("Base.Screws", 12), need("Base.NutsBolts", 6), need("Base.BlowTorch", 6, true) } },
	gastank = { time = 900, mask = true, skills = { { "MetalWelding", 5 } }, xp = { { "MetalWelding", 60 } }, needs = {
		need("Base.SheetMetal", 24), need("Base.MetalPipe", 4), need("Base.Screws", 12), need("Base.NutsBolts", 6), need("Base.BlowTorch", 8, true) } },
	coalfeeder = { time = 900, mask = true, skills = { { "MetalWelding", 4 }, { "Electricity", 2 } },
		xp = { { "MetalWelding", 50 }, { "Electricity", 20 } }, needs = {
		need("Base.SheetMetal", 16), need("Base.MetalPipe", 6), need("Base.MetalBar", 6), need("Base.EngineParts", 1),
		need("Base.ElectricWire", 4), need("Base.Screws", 12), need("Base.NutsBolts", 6), need("Base.BlowTorch", 6, true) } },
}
-- Ticks of carrying the materials in: a base and a bit per item.
DelHeat.SITE_START_TIME = 300
DelHeat.SITE_DELIVER_TIME = 60

-- The footprint shape of a part built on a site: "boiler", "turbine" or
-- "intake".
function DelHeat.siteShape(name)
	if name == "turbine" or name == "intake" then return name end
	return "boiler"
end

function DelHeat.siteSize(shape, facing)
	if shape == "turbine" then return DelHeat.TURBINE_SIZE[facing] or DelHeat.TURBINE_SIZE.E end
	if shape == "intake" then return DelHeat.INTAKE_SIZE end
	return DelHeat.BOILER_SIZE[facing] or DelHeat.BOILER_SIZE.S
end

function DelHeat.siteSprite(shape, facing, dx, dy)
	local firsts = DelHeat.SPRITE_SITE[shape] or DelHeat.SPRITE_SITE.boiler
	local size = DelHeat.siteSize(shape, facing)
	local first = firsts[facing] or firsts.S or firsts.E
	return DelHeat.TILESET .. tostring(first + dy * size.w + dx)
end

-- The item does for the need: one of its types, and for a need in uses a
-- drainable with uses left.
function DelHeat.needTakes(entry, item)
	local fullType = item:getFullType()
	local match = false
	for _, t in ipairs(entry.types) do
		if t == fullType then match = true end
	end
	if not match then return false end
	if entry.uses then return item:IsDrainable() and item:getCurrentUses() > 0 end
	return true
end

-- Items (uses) of the need on the player, bags included.
function DelHeat.needOnPlayer(player, entry)
	local items = player:getInventory():getAllEvalRecurse(function(item)
		return DelHeat.needTakes(entry, item)
	end)
	if not entry.uses then return items:size() end
	local count = 0
	for i = 0, items:size() - 1 do
		count = count + items:get(i):getCurrentUses()
	end
	return count
end

-- Neighbours in the plane, with their bit in a pipe's sprite mask and the
-- bit of the side that faces back.
DelHeat.DIRS = {
	{ dx = 0, dy = -1, bit = 1, back = 4 },
	{ dx = 1, dy = 0, bit = 2, back = 8 },
	{ dx = 0, dy = 1, bit = 4, back = 1 },
	{ dx = -1, dy = 0, bit = 8, back = 2 },
}

-- The sides of a pump's axis.
DelHeat.PUMP_AXIS = { E = { [2] = true, [8] = true }, S = { [1] = true, [4] = true } }
-- Outlets of the structures by cell ("dx,dy" from the anchor), side bit ->
-- medium: the boiler's two at its tank (hot out, cold in), the intake's
-- discharge out of the south face of its pad.
DelHeat.BOILER_PORTS = { S = { ["2,1"] = { [2] = "h", [4] = "c" } }, E = { ["1,0"] = { [1] = "h", [2] = "c" } } }
DelHeat.INTAKE_PORTS = { ["1,1"] = { [4] = "c" } }
-- The turbine's steam inlet: the west end of an "E" set, the north end of
-- an "S" one (the same set turned).
DelHeat.TURBINE_PORTS = { E = { ["0,0"] = { [8] = "h" } }, S = { ["1,0"] = { [1] = "h" } } }

-- The medium of a whole cell of this kind, for joining up and down and for
-- the pipe sprite under a device; nil when it carries no water.
function DelHeat.kindMedium(kind)
	if kind == DelHeat.PIPE or kind == DelHeat.INLET then return DelHeat.HOT_WATER end
	if kind == DelHeat.COLD or kind == DelHeat.TAP then return DelHeat.COLD_WATER end
	if kind == DelHeat.PUMP then return DelHeat.ANY_WATER end
	return nil
end

-- What one side of a cell takes: nil, "h", "c" or "*". kind, and for a pump
-- or a boiler its facing, for a boiler or an intake the cell (dx, dy from
-- the anchor), bit the side.
function DelHeat.sideMedium(kind, facing, dx, dy, bit)
	if kind == DelHeat.PUMP then
		local axis = DelHeat.PUMP_AXIS[facing] or DelHeat.PUMP_AXIS.E
		return axis[bit] and DelHeat.ANY_WATER or nil
	end
	if kind == DelHeat.BOILER then
		local ports = DelHeat.BOILER_PORTS[facing] or DelHeat.BOILER_PORTS.S
		local port = ports[tostring(dx) .. "," .. tostring(dy)]
		return port and port[bit] or nil
	end
	if kind == DelHeat.INTAKE then
		local port = DelHeat.INTAKE_PORTS[tostring(dx) .. "," .. tostring(dy)]
		return port and port[bit] or nil
	end
	if kind == DelHeat.TURBINE then
		local ports = DelHeat.TURBINE_PORTS[facing] or DelHeat.TURBINE_PORTS.E
		local port = ports[tostring(dx) .. "," .. tostring(dy)]
		return port and port[bit] or nil
	end
	return DelHeat.kindMedium(kind)
end

-- The same for what nodeAt() read off the square at (x, y).
function DelHeat.sideMediumOfNode(node, x, y, bit)
	if not node then return nil end
	return DelHeat.sideMedium(node.kind, node.facing, x - node.x, y - node.y, bit)
end

-- Two sides join: both take a pipe, and neither medium excludes the other.
function DelHeat.joins(a, b)
	if not a or not b then return false end
	return a == b or a == DelHeat.ANY_WATER or b == DelHeat.ANY_WATER
end

-- The water of `medium` gets through a side of medium `side`.
function DelHeat.lets(side, medium)
	return side == medium or side == DelHeat.ANY_WATER
end

function DelHeat.isPipeName(name)
	return name == "pipe" or name == "coldpipe"
end

function DelHeat.isPipeKind(kind)
	return kind == DelHeat.PIPE or kind == DelHeat.COLD
end

-- Water temperature, Celsius: radiators start to warm at WARM and give
-- their full heat at HOT; the boiler stops at MAX.
DelHeat.WATER_WARM = 30
DelHeat.WATER_HOT = 80
DelHeat.WATER_MAX = 90
-- Radiator heat is sent to the clients as a level 0..LEVELS.
DelHeat.LEVELS = 10
-- The longest pipe run laid or removed by one command.
DelHeat.MAX_LINE = 200
-- How far from a boiler a player may stand to work it, and from a cell to
-- build on it or take it apart.
DelHeat.REACH = 2.5
DelHeat.BUILD_REACH = 4
-- A heat unit serves the radiators this many floors above and below it.
DelHeat.INLET_FLOORS = 3
-- An intake wants water within this many cells of its footprint.
DelHeat.WATER_RANGE = 3

DelHeat.DEFAULT_FUEL = "Base.Log:6; Base.Firewood:2; Base.Plank:2; Base.LargeBranch:1.5; Base.TreeBranch2:1; "
	.. "Base.UnusableWood:1; Base.Charcoal:3; Base.CharcoalCrafted:3; Base.Coke:4; Base.PropaneTank:80"

-- ---------------------------------------------------------------------------
-- Sandbox: read at the point of use, never at file scope (see E:\mods\CLAUDE.md).
-- ---------------------------------------------------------------------------

local function sandbox()
	return SandboxVars and SandboxVars.DelHeat or {}
end

local function number(value, default, min)
	return math.max(min, tonumber(value) or default)
end

function DelHeat.playersBuild() return sandbox().PlayersBuild ~= false end
function DelHeat.fuelCapacity() return number(sandbox().FuelCapacity, 500, 1) end
-- Heat is counted in Gcal per game hour. A burning boiler gives what its
-- radiators (and turbines) take, up to its maximum, plus its own losses; a
-- fuel unit is worth GcalPerFuel of it.
function DelHeat.gcalPerFuel() return number(sandbox().GcalPerFuel, 10, 0.01) end
function DelHeat.boilerIdleGcal() return number(sandbox().BoilerIdleGcal, 5, 0) end
function DelHeat.radiatorGcal() return number(sandbox().RadiatorGcal, 1, 0) end
-- The most a boiler house and a station boiler give, Gcal per hour.
function DelHeat.boilerMaxGcal(model)
	if model == "steam" then return number(sandbox().SteamBoilerMaxGcal, 100, 0.1) end
	return number(sandbox().BoilerMaxGcal, 50, 0.1)
end
-- A running turbine set takes TurbineIdleGcal of steam, and GcalPerKw more
-- for every kW the houses of its network draw; it gives at most TurbineMaxKw.
function DelHeat.turbineIdleGcal() return number(sandbox().TurbineIdleGcal, 10, 0) end
function DelHeat.gcalPerKw() return number(sandbox().GcalPerKw, 1, 0) end
function DelHeat.turbineMaxKw() return number(sandbox().TurbineMaxKw, 50, 0.1) end
-- Fuel units a boiler burns in a game hour giving `gcal`.
function DelHeat.burnFor(gcal) return (DelHeat.boilerIdleGcal() + math.max(0, gcal)) / DelHeat.gcalPerFuel() end
-- Fuel units a petrol tank, a gas tank or a coal feeder holds.
function DelHeat.storeCapacity() return number(sandbox().StoreCapacity, 2000, 1) end
-- kW per vanilla generator consumption unit (a fridge with a freezer is
-- 0.13, a lit lamp 0.002, a stove 0.09).
function DelHeat.kwPerUnit() return number(sandbox().KwPerUnit, 10, 0) end
function DelHeat.heatUpPerMinute() return number(sandbox().HeatUpPerMinute, 1, 0.01) end
function DelHeat.coolDownPerMinute() return number(sandbox().CoolDownPerMinute, 0.25, 0.01) end
-- Water: litres in a boiler's tank, lost per game hour while it burns, and
-- pumped in per game hour by every working intake that reaches the boiler.
function DelHeat.waterCapacity() return number(sandbox().WaterCapacity, 1000, 1) end
function DelHeat.waterPerHour() return number(sandbox().WaterPerHour, 10, 0) end
-- Litres more for every Gcal the boiler gives.
function DelHeat.waterPerGcal() return number(sandbox().WaterPerGcal, 0.5, 0) end
function DelHeat.waterFor(gcal) return DelHeat.waterPerHour() + DelHeat.waterPerGcal() * math.max(0, gcal) end
function DelHeat.intakeRate() return number(sandbox().IntakeRate, 200, 0) end
-- Cells of pipe the water travels from an intake, from a boiler, and from a
-- working pump.
function DelHeat.intakeReach() return math.floor(number(sandbox().IntakeReach, 60, 1)) end
function DelHeat.boilerReach() return math.floor(number(sandbox().BoilerReach, 40, 1)) end
function DelHeat.pumpReach() return math.floor(number(sandbox().PumpReach, 80, 1)) end
function DelHeat.pumpNeedsPower() return sandbox().PumpNeedsPower ~= false end
-- Cells around a heat unit in which radiators work.
function DelHeat.inletRadius() return math.floor(number(sandbox().InletRadius, 10, 1)) end
-- Water unit: the plumbing it serves (same floors as a heat unit), its tank,
-- and whether it gives clean water or the river's as it is.
function DelHeat.tapRadius() return math.floor(number(sandbox().TapRadius, 10, 1)) end
function DelHeat.tapCapacity() return number(sandbox().TapCapacity, 200, 1) end
function DelHeat.tapClean() return sandbox().TapClean ~= false end
-- A vanilla fireplace is a heat source of 35 degrees.
function DelHeat.radiatorTemp() return math.floor(number(sandbox().RadiatorTemp, 35, 1)) end
function DelHeat.radiatorRadius() return math.floor(number(sandbox().RadiatorRadius, 6, 1)) end
function DelHeat.petrolPerLitre() return number(sandbox().PetrolPerLitre, 2, 0) end

-- "Base.Log:6; Base.Plank:2" -> { ["Base.Log"] = 6, ... }. A table without
-- a single good entry falls back to the default one.
local function parseFuel(text)
	local out, any = {}, false
	for entry in string.gmatch(tostring(text or ""), "[^;]+") do
		local fullType, units = string.match(entry, "^%s*([%w_]+%.[%w_]+)%s*:%s*([%d%.]+)%s*$")
		units = tonumber(units)
		if fullType and units and units > 0 then
			out[fullType] = units
			any = true
		end
	end
	return out, any
end

function DelHeat.fuelTable()
	local list, any = parseFuel(sandbox().FuelTable)
	if not any then list = parseFuel(DelHeat.DEFAULT_FUEL) end
	return list
end

-- ---------------------------------------------------------------------------
-- Fuel
-- ---------------------------------------------------------------------------

-- The class of a fuel item: "petrol" (in its container), "gas" (a propane
-- tank), "coal" (charcoal, coke) or "wood" (everything else in FuelTable).
function DelHeat.fuelClass(item)
	local fullType = item:getFullType()
	if DelHeat.GAS_TYPES[fullType] then return "gas" end
	if DelHeat.COAL_TYPES[fullType] then return "coal" end
	local fluid = item:getFluidContainer()
	if fluid and fluid:contains(Fluid.Petrol) then return "petrol" end
	return "wood"
end

-- The fuel classes a thing takes (nil: all): a station boiler petrol, gas
-- and coal, a store its own.
function DelHeat.fuelAccept(kind, model)
	if kind == DelHeat.BOILER and model == "steam" then return DelHeat.STATION_FUELS end
	if kind == DelHeat.STORE then return { [model or "petrol"] = true } end
	return nil
end

-- What the item is worth in the boiler: units, how it is taken
-- ("item" - the whole item goes, "drain" - a drainable is emptied,
-- "fluid" - petrol is poured out of its container). nil when it is no fuel
-- (or not of a class in accept).
function DelHeat.fuelValue(item, fuelTable, accept)
	if not item then return nil end
	if accept and not accept[DelHeat.fuelClass(item)] then return nil end
	local units = (fuelTable or DelHeat.fuelTable())[item:getFullType()]
	if units then
		if item:IsDrainable() then
			local left = item:getCurrentUsesFloat()
			if left <= 0 then return nil end
			return units * left, "drain"
		end
		return units, "item"
	end
	local fluid = item:getFluidContainer()
	if fluid and fluid:contains(Fluid.Petrol) and fluid:getAmount() >= 0.099 then
		local perLitre = DelHeat.petrolPerLitre()
		if perLitre <= 0 then return nil end
		return fluid:getAmount() * perLitre, "fluid"
	end
	return nil
end

-- ---------------------------------------------------------------------------
-- Items of the builder
-- ---------------------------------------------------------------------------

-- Items of this full type on the player, bags included (a Java list).
function DelHeat.itemsOf(player, fullType)
	return player:getInventory():getAllEvalRecurse(function(item)
		return item:getFullType() == fullType
	end)
end

function DelHeat.countOf(player, fullType)
	return DelHeat.itemsOf(player, fullType):size()
end

function DelHeat.hasTool(player)
	return DelHeat.countOf(player, DelHeat.TOOL) > 0
end

-- ---------------------------------------------------------------------------
-- Geometry
-- ---------------------------------------------------------------------------

function DelHeat.key(x, y, z)
	return tostring(math.floor(x)) .. "," .. tostring(math.floor(y)) .. "," .. tostring(math.floor(z))
end

-- "x,y,z" -> x, y, z.
function DelHeat.unkey(key)
	local x, y, z = string.match(tostring(key), "^(-?%d+),(-?%d+),(-?%d+)$")
	return tonumber(x), tonumber(y), tonumber(z)
end

-- Footprint of a boiler (by its facing) or an intake.
function DelHeat.sizeOf(kind, facing)
	if kind == DelHeat.INTAKE then return DelHeat.INTAKE_SIZE end
	if kind == DelHeat.MILL then return DelHeat.MILL_SIZE end
	if kind == DelHeat.TURBINE then return DelHeat.TURBINE_SIZE[facing] or DelHeat.TURBINE_SIZE.E end
	-- A fuel store is as big as a boiler.
	return DelHeat.BOILER_SIZE[facing] or DelHeat.BOILER_SIZE.S
end

-- medium: "c" for the cold water pipe, otherwise the heating pipe.
function DelHeat.pipeSprite(mask, medium)
	if medium == DelHeat.COLD_WATER then return DelHeat.TILESET .. tostring(DelHeat.SPRITE_COLD + mask) end
	return DelHeat.TILESET .. tostring(mask)
end

function DelHeat.pumpSprite(facing)
	return DelHeat.TILESET .. tostring(DelHeat.SPRITE_PUMP[facing] or DelHeat.SPRITE_PUMP.E)
end

function DelHeat.inletSprite(facing)
	return DelHeat.TILESET .. tostring(DelHeat.SPRITE_INLET[facing] or DelHeat.SPRITE_INLET.N)
end

function DelHeat.tapSprite(facing)
	return DelHeat.TILESET .. tostring(DelHeat.SPRITE_TAP[facing] or DelHeat.SPRITE_TAP.N)
end

function DelHeat.supportSprite()
	return DelHeat.TILESET .. tostring(DelHeat.SPRITE_SUPPORT)
end

function DelHeat.riserSprite(medium)
	if medium == DelHeat.COLD_WATER then return DelHeat.TILESET .. tostring(DelHeat.SPRITE_COLD_RISER) end
	return DelHeat.TILESET .. tostring(DelHeat.SPRITE_RISER)
end

function DelHeat.radiatorSprite(facing)
	return DelHeat.TILESET .. tostring(DelHeat.SPRITE_RADIATOR[facing] or DelHeat.SPRITE_RADIATOR.N)
end

-- model "steam": the power station's boiler.
function DelHeat.boilerSprite(facing, dx, dy, model)
	local size = DelHeat.sizeOf(DelHeat.BOILER, facing)
	local first = model == "steam" and DelHeat.SPRITE_STEAM_BOILER or DelHeat.SPRITE_BOILER
	return DelHeat.TILESET .. tostring((first[facing] or first.S) + dy * size.w + dx)
end

function DelHeat.storeSprite(storeType, facing, dx, dy)
	local size = DelHeat.sizeOf(DelHeat.STORE, facing)
	local first = DelHeat.SPRITE_STORE[storeType] or DelHeat.SPRITE_STORE.petrol
	return DelHeat.TILESET .. tostring((first[facing] or first.S) + dy * size.w + dx)
end

function DelHeat.turbineSprite(facing, dx, dy)
	local size = DelHeat.sizeOf(DelHeat.TURBINE, facing)
	return DelHeat.TILESET .. tostring((DelHeat.SPRITE_TURBINE[facing] or DelHeat.SPRITE_TURBINE.E) + dy * size.w + dx)
end

function DelHeat.intakeSprite(dx, dy)
	return DelHeat.TILESET .. tostring(DelHeat.SPRITE_INTAKE + dy * DelHeat.INTAKE_SIZE.w + dx)
end

function DelHeat.panelSprite(facing)
	return DelHeat.TILESET .. tostring(DelHeat.SPRITE_PANEL[facing] or DelHeat.SPRITE_PANEL.N)
end

function DelHeat.millSprite(facing, dx, dy)
	return DelHeat.TILESET .. tostring((DelHeat.SPRITE_MILL[facing] or DelHeat.SPRITE_MILL.S) + dy * DelHeat.MILL_SIZE.w + dx)
end

-- Sprite name -> { kind, facing, dx, dy, pipe = true for the pipe sprites };
-- nil when it is not ours.
function DelHeat.parseSprite(name)
	if not name or string.sub(name, 1, #DelHeat.TILESET) ~= DelHeat.TILESET then return nil end
	local index = tonumber(string.sub(name, #DelHeat.TILESET + 1))
	if not index or index < 0 then return nil end
	if index <= 15 or index == DelHeat.SPRITE_RISER then return { kind = DelHeat.PIPE, pipe = true } end
	if (index >= DelHeat.SPRITE_COLD and index < DelHeat.SPRITE_COLD + 16) or index == DelHeat.SPRITE_COLD_RISER then
		return { kind = DelHeat.COLD, pipe = true }
	end
	if index == DelHeat.SPRITE_SUPPORT then return { kind = DelHeat.SUPPORT } end
	for facing, sprite in pairs(DelHeat.SPRITE_PUMP) do
		if index == sprite then return { kind = DelHeat.PUMP, facing = facing } end
	end
	for facing, sprite in pairs(DelHeat.SPRITE_INLET) do
		if index == sprite then return { kind = DelHeat.INLET, facing = facing } end
	end
	for facing, sprite in pairs(DelHeat.SPRITE_PANEL) do
		if index == sprite then return { kind = DelHeat.PANEL, facing = facing } end
	end
	for facing, sprite in pairs(DelHeat.SPRITE_TAP) do
		if index == sprite then return { kind = DelHeat.TAP, facing = facing } end
	end
	for facing, sprite in pairs(DelHeat.SPRITE_RADIATOR) do
		if index == sprite then return { kind = DelHeat.RADIATOR, facing = facing } end
	end
	for facing, first in pairs(DelHeat.SPRITE_BOILER) do
		local size = DelHeat.BOILER_SIZE[facing]
		if index >= first and index < first + size.w * size.h then
			local cell = index - first
			return { kind = DelHeat.BOILER, facing = facing, dx = cell % size.w, dy = math.floor(cell / size.w) }
		end
	end
	for facing, first in pairs(DelHeat.SPRITE_STEAM_BOILER) do
		local size = DelHeat.BOILER_SIZE[facing]
		if index >= first and index < first + size.w * size.h then
			local cell = index - first
			return { kind = DelHeat.BOILER, facing = facing, dx = cell % size.w, dy = math.floor(cell / size.w), model = "steam" }
		end
	end
	for storeType, firsts in pairs(DelHeat.SPRITE_STORE) do
		for facing, first in pairs(firsts) do
			local size = DelHeat.BOILER_SIZE[facing]
			if index >= first and index < first + size.w * size.h then
				local cell = index - first
				return { kind = DelHeat.STORE, facing = facing, dx = cell % size.w, dy = math.floor(cell / size.w),
					model = storeType }
			end
		end
	end
	for facing, first in pairs(DelHeat.SPRITE_TURBINE) do
		local size = DelHeat.TURBINE_SIZE[facing]
		if index >= first and index < first + size.w * size.h then
			local cell = index - first
			return { kind = DelHeat.TURBINE, facing = facing, dx = cell % size.w, dy = math.floor(cell / size.w) }
		end
	end
	for shape, firsts in pairs(DelHeat.SPRITE_SITE) do
		for facing, first in pairs(firsts) do
			local size = DelHeat.siteSize(shape, facing)
			if index >= first and index < first + size.w * size.h then
				local cell = index - first
				return { kind = DelHeat.SITE, facing = facing, dx = cell % size.w, dy = math.floor(cell / size.w),
					model = shape }
			end
		end
	end
	for facing, first in pairs(DelHeat.SPRITE_MILL) do
		local w = DelHeat.MILL_SIZE.w
		if index >= first and index < first + w * DelHeat.MILL_SIZE.h then
			local cell = index - first
			return { kind = DelHeat.MILL, facing = facing, dx = cell % w, dy = math.floor(cell / w) }
		end
	end
	local size = DelHeat.INTAKE_SIZE
	if index >= DelHeat.SPRITE_INTAKE and index < DelHeat.SPRITE_INTAKE + size.w * size.h then
		local cell = index - DelHeat.SPRITE_INTAKE
		return { kind = DelHeat.INTAKE, dx = cell % size.w, dy = math.floor(cell / size.w) }
	end
	return nil
end

-- The world object is the generator of a house power panel.
function DelHeat.isPanelObject(object)
	if not object or not object.getSprite then return false end
	local sprite = object:getSprite()
	local info = DelHeat.parseSprite(sprite and sprite:getName())
	return info ~= nil and info.kind == DelHeat.PANEL
end

-- What stands on this square, read off its sprites:
-- { kind, facing, x, y, z (a structure's anchor, otherwise the square), key }.
-- A device wins over the pipe under it.
function DelHeat.nodeAt(square)
	if not square then return nil end
	local objects = square:getObjects()
	local found
	for i = 0, objects:size() - 1 do
		local sprite = objects:get(i):getSprite()
		local info = DelHeat.parseSprite(sprite and sprite:getName())
		if info and (not found or found.pipe) then found = info end
	end
	if not found then return nil end
	local x, y, z = square:getX(), square:getY(), square:getZ()
	if found.dx then x, y = x - found.dx, y - found.dy end
	return { kind = found.kind, facing = found.facing, model = found.model, x = x, y = y, z = z, key = DelHeat.key(x, y, z) }
end

-- The part's name of a node read off the square (nodeAt): the station's
-- boiler is a boiler of another name.
function DelHeat.nodeName(node)
	if node.kind == DelHeat.BOILER and node.model == "steam" then return "steamboiler" end
	if node.kind == DelHeat.STORE then return DelHeat.STORE_NAMES[node.model] or "petroltank" end
	return DelHeat.NAME[node.kind]
end

-- Where a part clicked at (x, y) goes: its north-west cell and its size.
-- A boiler and an intake are clicked on the cell next to the anchor's
-- south-east: the middle of a boiler's front, the near corner of an intake.
function DelHeat.anchorOf(name, facing, x, y)
	if name == "boiler" or name == "steamboiler" or DelHeat.STORE_TYPES[name] then
		return x - 1, y - 1, DelHeat.sizeOf(DelHeat.BOILER, facing)
	end
	if name == "turbine" then
		local size = DelHeat.sizeOf(DelHeat.TURBINE, facing)
		return x - math.floor(size.w / 2), y - math.floor(size.h / 2), size
	end
	if name == "intake" then return x - 1, y - 1, DelHeat.INTAKE_SIZE end
	if name == "mill" then return x - 1, y - 1, DelHeat.MILL_SIZE end
	return x, y, { w = 1, h = 1 }
end

-- Cells from (x1, y1) to (x2, y2): along x first, then along y.
function DelHeat.path(x1, y1, x2, y2, z)
	local out = {}
	local x, y = x1, y1
	table.insert(out, { x = x, y = y, z = z })
	while x ~= x2 do
		x = x + (x2 > x and 1 or -1)
		table.insert(out, { x = x, y = y, z = z })
	end
	while y ~= y2 do
		y = y + (y2 > y and 1 or -1)
		table.insert(out, { x = x, y = y, z = z })
	end
	return out
end

-- A pipe lies on a floor on the ground and below it; higher up it hangs in
-- the air. Everything else stands on a floor.
function DelHeat.needsFloor(name, z)
	return not DelHeat.isPipeName(name) or z <= 0
end

function DelHeat.isWater(square)
	local floor = square and square:getFloor()
	local sprite = floor and floor:getSprite()
	local props = sprite and sprite:getProperties()
	return props ~= nil and props:has(IsoFlagType.water)
end

-- Distance from a point to a footprint at (x, y), 0 inside it.
function DelHeat.distanceTo(x, y, size, px, py)
	local dx = math.max(math.max(x - px, px - (x + size.w)), 0)
	local dy = math.max(math.max(y - py, py - (y + size.h)), 0)
	return math.sqrt(dx * dx + dy * dy)
end

-- Water temperature -> radiator heat level 0..LEVELS.
function DelHeat.heatLevel(temp)
	local f = ((tonumber(temp) or 0) - DelHeat.WATER_WARM) / (DelHeat.WATER_HOT - DelHeat.WATER_WARM)
	f = math.max(0, math.min(1, f))
	return math.floor(f * DelHeat.LEVELS + 0.5)
end

-- ---------------------------------------------------------------------------
-- Rights
-- ---------------------------------------------------------------------------

function DelHeat.isAdmin(player)
	return DelShops.hasAdminRights(player)
end

-- Parts by their name in DelHeat.ITEM: a radiator and a pipe mill are
-- anybody's, the rest is the network and takes a heat supply company.
function DelHeat.needsService(name)
	return name ~= "radiator" and name ~= "mill"
end

-- The organization activity a part takes, or nil for anybody's: the power
-- station and the house panel are the power supply company's.
function DelHeat.activityOf(name)
	if not DelHeat.needsService(name) then return nil end
	if name == "steamboiler" or name == "turbine" or name == "panel" or DelHeat.STORE_TYPES[name] then
		return DelHeat.POWER_ACTIVITY
	end
	return DelHeat.ACTIVITY
end

function DelHeat.notServiceKey(name)
	return DelHeat.activityOf(name) == DelHeat.POWER_ACTIVITY and "IGUI_DelHeat_NotPowerService" or "IGUI_DelHeat_NotService"
end

-- Head or staff of an organization with the heat supply activity (or the
-- one given: DelHeat.POWER_ACTIVITY). Admin
-- rights are asked separately. The state is the server's own on the server
-- and Economy's read-only copy on a client.
function DelHeat.isService(player, activity)
	activity = activity or DelHeat.ACTIVITY
	if not player then return false end
	-- A Delirium Economy without activities: no filter.
	if not DelEcon.hasActivity then return true end
	local state = DelEcon.getState()
	for _, id in ipairs(DelEcon.hallIds(state)) do
		local hall = state.halls[id]
		if DelEcon.hasActivity(hall, activity)
			and (DelEcon.isMayorOf(hall, player) or DelEcon.isStaffOf(hall, player)) then
			return true
		end
	end
	return false
end

-- The power supply companies a house panel may be put up for: the ones the
-- player heads or works for, every one for an admin. { { id, hall } } in
-- Economy's order; empty without Economy's organizations.
function DelHeat.powerHalls(player, activity)
	local out = {}
	if not player or not DelEcon.hasActivity or not DelEcon.getState then return out end
	local state = DelEcon.getState()
	local admin = DelHeat.isAdmin(player)
	for _, id in ipairs(DelEcon.hallIds(state)) do
		local hall = state.halls[id]
		if DelEcon.hasActivity(hall, activity or DelHeat.POWER_ACTIVITY)
			and (admin or DelEcon.isMayorOf(hall, player) or DelEcon.isStaffOf(hall, player)) then
			table.insert(out, { id = id, hall = hall })
		end
	end
	return out
end

-- The company a panel is put up for out of the one asked (nil: the only
-- one the player may pick): id, or nil and why not (a translation key).
-- Nil and nil: no company at all - an admin's panel, not billed.
function DelHeat.panelHall(player, asked)
	local halls = DelHeat.powerHalls(player)
	if asked ~= nil then
		for _, entry in ipairs(halls) do
			if entry.id == asked then return asked, nil end
		end
		return nil, "IGUI_DelHeat_NotPowerService"
	end
	if #halls == 1 then return halls[1].id, nil end
	if #halls > 1 then return nil, "IGUI_DelHeat_PanelPickHall" end
	if DelHeat.isAdmin(player) then return nil, nil end
	return nil, "IGUI_DelHeat_NotPowerService"
end
