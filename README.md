# Delirium Utilities (was Delirium Heating)

The mod id stays `DelHeat`; only the shown name changed (2026-11-28), saves are not touched.

Build 42 mod for the Delirium server. Requires **Delirium Economy** (and through it Delirium Shops).

District heating for a world without grid power: one boiler house heats a whole neighbourhood.

- **Water intake** (2x2 cells, next to a river or a lake): pumps water into the pipes. Every working intake whose water reaches a boiler house adds 200 l a game hour to its tank. Needs electricity.
- **Boiler house** (2x3 cells): burns fuel and heats the water. It does not burn without water in its tank (1000 l; a burning boiler loses 10 l an hour plus 0.5 per radiator). Anyone lights it or puts it out and loads fuel from its window: logs, firewood, planks, branches, charcoal, coke, a propane tank (drained, the empty tank stays) or petrol (poured out of its container). The water warms up by a degree a game minute and cools down slowly when the fire is out.
- **Pipes** lie on the ground and do not block the way. They join their neighbours by themselves. There are two kinds that never join each other: the **heating pipe** (bare steel) carries the hot water from a boiler house to the heat units, the **cold water pipe** (steel with a bluish-grey tint) carries the intake's water to the boiler houses and the water units.
- **Pipes in the air**, to cross a road: above the ground a pipe needs no floor. Lay it from the ground with the cursor lifted a level (**R**), or stand on an upper floor and drag the run out into the air. A pipe joins the pipe right above or below it, and the lower one shows a riser, so a run goes up, over and down again. A pipe one level up is taken apart from the ground below it.
- **Pump stations**: the water travels 60 cells of pipe from an intake and 40 from a boiler house; a pump station on the way sends it 80 cells further. A pump needs electricity (a generator in range); without it it is just a pipe. It is turned along the pipe it stands on, east-west or north-south.
- **Heat unit**: stands at a wall of a house (any of the four edges of its cell) on the end of a pipe. When hot water reaches it, every radiator within 10 cells of it works (three floors up and down; the radius is the sandbox option `InletRadius`) - no pipes inside the house.
- **Water unit**: the heat unit's twin for cold water. Stands at a wall of a house on a pipe the intake's water reaches. It keeps a tank (200 l) that the intake's water fills at the intake's rate, and every 10 game minutes tops up the sinks, toilets, baths and showers within 10 cells of it (three floors up and down) - nothing has to be plumbed. Clean water by default; sandbox `TapClean` off gives the river's water as it is, to be boiled - only to a fixture with a tank of its own: the ordinary sinks and toilets of the map keep their water as a reserve that the game always gives clean. A fixture a player has carried and set down is plumbed by the unit (it no longer needs a barrel); one plumbed to a barrel upstairs is left to its barrel; while the mains water is still on, nothing needs it. An ordinary fixture holds what its sprite says (baths 100 l), or 20 l.
- **Radiators** stand in the rooms, at any of the four walls. A working one warms the air around it the way a vanilla fireplace does (an `IsoHeatSource`): walls and closed doors stop the heat. They start to warm at 30 degrees of water and give full heat at 80.
- **Where things join.** A pipe joins the pipes of its own kind around it on all four sides, up and down too. A **pump station** carries its own length of pipe and joins only at its two ends, either kind: it is put into a line, turned along it; a pump turned across a line cuts it, and a pump between a cold and a heating pipe passes no water from one to the other. A **boiler house** has two outlets on the corner cell by its tank: the bluish-grey one takes the cold water pipe, the other gives the hot water to the heating pipe (front to the south: cold from the south, hot to the east; front to the east: cold from the east, hot to the north). A **water intake** takes a cold water pipe at the bluish-grey pipe end coming out of the south face of its pad, on its south-east cell. A heat unit stands on a heating pipe, a water unit on a cold water pipe. A pipe lying against any other cell of them joins nothing, neither on the picture nor for the water.
- **Pipe mill** (2x2 cells): a workshop machine, no part of the network. With electricity (a generator or the grid) it makes 4 pipes of either kind out of a sheet of metal, up to 10 sheets a run, with no torch, mask or skill; welding by hand gives 2. Anybody may build it and work it, from its window.
- **House power panel**: goes on the **outside** of a house wall in a **safehouse** and powers the house the way a vanilla generator does - everything within `GeneratorTileRange` cells (20) and `GeneratorVerticalPowerRange` floors (3) - with no fuel, a quiet hum instead of an engine and no noise for the zombies. It is on while a powered connected utility pole stands within 10 cells (see below). Craft it (1 sheet metal, 6 electric wire, 4 scrap electronics, 6 screws, a screwdriver; Electrical 3); the staff of a power supply organization put it up (the safehouse owner adds them to the safehouse for that), picking their organization when they work for several; admins too. **The meter**: every game hour the server goes over the safehouse's own cells its working panels reach and adds up what the appliances there draw, with vanilla's generator numbers (a fridge with a freezer 0.13, a stove 0.09, a lit lamp 0.002; an appliance turned off draws nothing) times `KwPerUnit` (10) - the house's draw in kW - onto the safehouse's power bill in Delirium Economy. Each appliance counts once however many panels reach it, so a big safehouse takes several panels overlapping as they like; the neighbours' appliances in reach get the power but are not on the bill. A house partly unloaded keeps its last reading. On the 1st of every game month the safehouse pays kWh x the organization's price per kWh, set by its head in the Organizations window. A house that owes the organization longer than its head allows (*debtors cut off after N days*, default 7) is cut off, and powered again once the debt is paid. One organization per house: another one's panels come down first; a panel comes down by its own organization's staff. Under the hood it is a vanilla generator the server keeps full and switches on and off; vanilla's generator actions (take, switch, plug, fix, refuel) do nothing on it.
- **Power station** (test version): a **Power Station Boiler** (3 x 2) works as a boiler house - cold water from an intake, fuel, heat - and its hot water goes by a heating pipe to the steam inlet of a **Turbine Set** (turbine and generator on one foundation, 5 x 2, inlet at the turbine's far end). The set runs while a working boiler at least 80 C feeds it and powers the network of the nearest connected utility pole within 10 cells - no admin source needed. Its load burns the boiler's fuel and water like `StationLoad` radiators (20) plus `PanelLoad` (4) for every house panel the network powers and `PanelLoadPerKw` (2) for every kW the houses draw. Both are built by the staff of a power supply organization.
- **Power lines on the vanilla utility poles** (test version): right-click a wooden utility pole - *Utility pole* - *Connect to the network* (the head and staff of an organization with the **Power supply** activity, one electric wire; admins free). The connected poles that the map's own wires join make one network: a pole wired only to unconnected ones starts a network of its own, so every town can have its own network, or one network can reach several towns. A connected pole gets a transformer with a lamp: green with power, dark without. Until the power station is made, an admin marks a connected pole as a power source (*Power source (admin)*); *Network* tells how many poles and sources the pole's network has. Where the map has no poles, the company puts up its own: craft a **Utility Pole** (2 logs, 2 planks, 8 nails, 3 electronics scrap, a hammer; Woodwork 2), right-click the ground - *Put up a utility pole* - the direction of the line (a hammer on you). Wires go between any two poles, the map's or our own: right-click a pole - *String a wire from here*, then the second pole - *String the wire here*; along a line or a diagonal, at most 50 cells, one electric wire per 5 cells, laid with the vanilla wire sprites. *Take down the wire between the poles* and *Take down the pole* give the wire and the pole back; a map pole stays. The poles and their wiring come from the map files (`tools/map_pylons.py`, `tools/pole_data.py` -> `server/DH_PoleData.lua`).
- **Pipe support**: a steel lattice post one level high, to stand on the ground under a pipe laid a level up. Only for the look - a pipe hangs without it too - and it does not block the way.
- Fuel: an idle boiler burns 1 unit a game hour, plus 0.05 for every radiator it feeds; a log is 6 units, the furnace holds 500.

## Building

A part is put down with a **placement cursor**: right-click the part in the inventory - **Place**, or right-click the ground - **Heating** - the part (an admin finds every part there without carrying it).

- The part is drawn on the ground under the mouse, a boiler house and a water intake with their whole footprint. Red means it cannot go there; a click on a red one says why.
- **R** turns it, and so does holding the button and dragging: a radiator and a heat unit to any of the four walls of the cell, a pump along either pipe, a boiler house with its front to the south or to the east.
- Left click places, right click cancels. The cursor stays for pipes, supports and radiators.
- **Pipes**: a click lays one, holding the button and dragging lays a run from the pressed cell to the mouse (along x, then along y; up to 200 cells; cells already taken are passed over, the pipes are drawn joined the way they will lie). *Heating - Remove pipes* is the same cursor taking a run off. A pipe has nothing to turn, so **R** lifts its cursor a level instead: the cell under the mouse is marked, the pipe is drawn above it and goes there, laid from below; R again brings it back. A run that ends where nobody can stand (in the air, over water) is laid from its start.

Who builds:

- **Players** craft the parts (crafting tab *Heating*, welding) and need a **pipe wrench** on them. Placing takes the part and a little time; taking a thing apart gives the part back. Nothing can be built or taken apart in somebody else's safehouse. Sandbox `PlayersBuild` turns this off.
- **Radiators** and the **pipe mill** are anybody's to put in and take out. **Everything else** - pipes, heat units, pump stations, water intakes, boiler houses - is built and taken apart only by the head and staff of an organization with the **Heat supply** activity. An admin ticks it in the organization window of Delirium Economy, the same way as *Road repair* of Delirium Roads. Other players see those parts greyed out in the menu with the reason. Lighting a boiler and loading fuel stay open to everyone.
- **Admins** build for free and at once, and can fill a boiler with fuel or water.

## Windows

Right-click a thing of the heating and pick its name: its window opens (the menu line itself shows the short state in a tooltip). The window is kept up to date by the server and closes when you walk away.

- **Boiler house**: the state of the furnace, bars for fuel, water and water temperature (with marks at 30 and 80 degrees), whether a water intake is connected, radiators fed, fuel and water used per hour and how long the fuel lasts. *Light the furnace / Put it out*. The fuel you carry is listed by kind with what it is worth and a **Load** button each, plus **Load everything**. Admins also get *fill with fuel* and *fill with water*.
- **Water intake**: working or without power, how many boiler houses its water reaches, its output and reach.
- **Pump station**: working or without power, how far it sends the water, whether the boiler's and the intake's water get to it.
- **Heat unit**: whether hot water reaches it and how hot it is, its radius, radiators in the radius.
- **Pipe mill**: working or without power, the sheet metal you carry, *Make heating pipes* and *Make cold water pipes* (a run takes up to 10 sheets; no pipe wrench needed).
- **Water unit**: whether the intake's water reaches it, a tank bar, clean or river water, its radius, the plumbing in the radius and how many of those take water.
- **Radiator**: a heat bar, the water temperature, the air temperature at it, how far the heat spreads.
- **Pipe**: whether the boiler's and the intake's water get here and how many cells further they would go.
- Every window has *Take apart* (greyed out with the reason for those who may not).

The objects cannot be picked up or broken with a sledgehammer.

| Recipe | Skill | Ingredients (plus a welding mask) |
|---|---|---|
| 2 heating pipes | Welding 2 | 1 sheet metal, 1 torch use |
| 2 cold water pipes | Welding 2 | 1 sheet metal, 1 torch use |
| Pipe support | Welding 2 | 4 metal bars, 1 torch use |
| Radiator | Welding 2 | 4 small sheet metal, 2 metal pipes, 2 torch uses |
| Heat unit | Welding 3 | 2 sheet metal, 4 metal pipes, 6 screws, 5 nuts and bolts, 3 torch uses |
| Water unit | Welding 3 | 2 sheet metal, 4 metal pipes, 6 screws, 5 nuts and bolts, a rubber hose, 3 torch uses |
| Pump station | Welding 4, Electrical 3 | 2 sheet metal, 2 metal pipes, 2 metal bars, engine parts, 4 electric wire, 10 scrap electronics, 10 screws, 4 torch uses |
| Pipe mill kit | Welding 4, Electrical 3 | 10 sheet metal, 6 metal pipes, 8 metal bars, 2 engine parts, 6 electric wire, 10 scrap electronics, 20 screws, 8 nuts and bolts, 8 torch uses |

**Electric wire** (vanilla Electrical tab, Electrical 2, pliers): 1 copper scrap or small copper sheet and 1 use of duct tape give 5 electric wire.

The boiler house, the water intake and the power station parts are built on construction sites (right-click the ground), not crafted.

**Pallets of pipes.** 50 heating pipes or 50 cold water pipes go on an empty pallet with 2 ropes (no skill, no mask); unloading gives back the pipes, the pallet and the ropes. A loaded pallet is put on the ground with *Place item* and picked up like any furniture.

## Sandbox options (page DelHeat)

| Option | Default | Meaning |
|---|---|---|
| `PlayersBuild` | true | players build with crafted parts (radiators anyone, the rest a heat supply organization); off - admins only |
| `FuelCapacity` | 500 | fuel units a boiler house holds; one unit is one game hour of an idle boiler |
| `BurnPerHour` | 1 | units a lit boiler burns each game hour |
| `BurnPerRadiator` | 0.05 | extra units per hour for every radiator fed |
| `HeatUpPerMinute` | 1 | water heats up, degrees per game minute |
| `CoolDownPerMinute` | 0.25 | water cools down, degrees per game minute |
| `WaterCapacity` | 1000 | litres in a boiler's tank |
| `WaterPerHour` | 10 | litres a burning boiler loses each game hour |
| `WaterPerRadiator` | 0.5 | extra litres per hour for every radiator fed |
| `IntakeRate` | 200 | litres a working intake adds to a boiler each game hour |
| `IntakeReach` | 60 | cells of pipe the water travels from an intake |
| `BoilerReach` | 40 | cells of pipe the hot water travels from a boiler house |
| `PumpReach` | 80 | cells a working pump sends it further |
| `PumpNeedsPower` | true | pumps and intakes work only on a powered square |
| `InletRadius` | 10 | cells around a heat unit in which radiators work |
| `TapClean` | true | water units give clean water; off - the river's water as it is |
| `TapRadius` | 10 | cells around a water unit in which the plumbing is topped up |
| `TapCapacity` | 200 | litres in a water unit's tank |
| `RadiatorTemp` | 35 | air temperature at a radiator at full heat (a fireplace is 35) |
| `RadiatorRadius` | 6 | cells at which the heat fades to nothing |
| `PetrolPerLitre` | 2 | units per litre of petrol, 0 to refuse petrol |
| `FuelTable` | `Base.Log:6; Base.Firewood:2; Base.Plank:2; ...; Base.PropaneTank:80` | item:units pairs |

Tiles: pack `delheat` (43 sprites), `tiledef=delheat 1919`. Art is modelled from primitives and rendered with the PZ camera: `art/render_heat.py` (Blender) -> `art/cut_heat.py` (frames, item icons, `art/tiles.json`) -> `tools/TilePack/build-tilepack.ps1`. Translations are written by `art/make_translations.py`.
