-- Delirium Heating - the window of a thing of the heating.
--
-- One window, opened from the context menu of the thing; what it shows
-- depends on the kind. A boiler house: the state of the furnace, bars for
-- fuel, water and water temperature, the fire button, the fuel the player
-- carries with a button per kind. The rest: whether it works and what it
-- does. Device data comes from the server ("info" in DH_Server.lua), asked
-- for when the window opens, every game minute and after every change the
-- server announces. Rights shown here are only a convenience: the server
-- checks every command.
--
-- The look is Delirium Economy's (DelEcon.Skin, shared with Shops): a header
-- box with the name and the status, a body box with captioned sections and
-- bars, button plates; under the box who built it and dismantle.

if isServer() then return end

require "ISUI/ISCollapsableWindow"
require "ISUI/ISButton"
require "DH_Shared"
-- The look of Delirium Economy and Shops windows (Heating requires Economy).
require "ISUI/DE_Skin"

DH_Window = ISCollapsableWindow:derive("DH_Window")
DH_Window.instance = nil

local K = DelEcon.Skin
local FONT_H = K.FONT_H
local PAD = 10
-- Text inside the body box.
local INNER = PAD + 10
local ROW = FONT_H + 4
local BAR_HGT = FONT_H + 8
local BTN_HGT = K.BTN_H
local FUEL_ROW = BTN_HGT + 6
local WIDTH = 440
local FUEL_ROWS = 8
local REFRESH_TICKS = 60
-- The window closes when the player walks this far away.
local CLOSE_DISTANCE = 25

local WHITE = K.TEXT
local GREY = K.DIM
local GREEN = K.GOOD
local RED = K.BAD
local FUEL_COLOUR = { r = 0.80, g = 0.45, b = 0.12 }
local WATER_COLOUR = { r = 0.20, g = 0.45, b = 0.78 }
local TEMP_COLOUR = { r = 0.78, g = 0.26, b = 0.18 }

local function number1(value)
	return tostring(math.floor((tonumber(value) or 0) * 10 + 0.5) / 10)
end

-- node: what DelHeat.nodeAt() read off the clicked square.
function DH_Window.open(player, node, square)
	if DH_Window.instance then DH_Window.instance:close() end
	local x = (getCore():getScreenWidth() - WIDTH) / 2
	local y = getCore():getScreenHeight() / 2 - 220
	local ui = DH_Window:new(x, y, WIDTH, 160, player, node, square)
	ui:initialise()
	ui:instantiate()
	ui.pinButton:setVisible(false)
	ui.collapseButton:setVisible(false)
	ui:addToUIManager()
	DH_Window.instance = ui
	DH_Window.ask()
	return ui
end

-- Asks the server about the thing of the open window.
function DH_Window.ask()
	local ui = DH_Window.instance
	if not ui then return end
	DelHeat.send("info", { x = ui.node.x, y = ui.node.y, z = ui.node.z })
end

function DH_Window.onInfo(args)
	local ui = DH_Window.instance
	if not ui or args.key ~= ui.node.key then return end
	ui.data = args
	ui:refresh()
end

local function buttonWidth(title)
	return getTextManager():MeasureStringX(UIFont.Small, title) + 28
end

-- kind: "primary" (the main action, an accent plate) or "normal".
function DH_Window:addButton(title, onclick, kind)
	local button = ISButton:new(0, 0, buttonWidth(title), BTN_HGT, title, self, onclick)
	button:initialise()
	button:instantiate()
	K.button(button, kind or "normal")
	self:addChild(button)
	return button
end

function DH_Window:createChildren()
	ISCollapsableWindow.createChildren(self)
	self.toggleBtn = self:addButton(getText("IGUI_DelHeat_SwitchOn"), DH_Window.onToggle, "primary")
	self.fillFuelBtn = self:addButton(getText("IGUI_DelHeat_FillFuel"), DH_Window.onFill)
	self.fillFuelBtn.what = "fuel"
	self.fillWaterBtn = self:addButton(getText("IGUI_DelHeat_FillWater"), DH_Window.onFill)
	self.fillWaterBtn.what = "water"
	self.loadAllBtn = self:addButton(getText("IGUI_DelHeat_LoadAllBtn"), DH_Window.onLoadAll, "primary")
	self.fuelBtns = {}
	for i = 1, FUEL_ROWS do
		local button = self:addButton(getText("IGUI_DelHeat_LoadBtn"), DH_Window.onLoadRow)
		button.index = i
		self.fuelBtns[i] = button
	end
	self.millBtns = {}
	for _, name in ipairs({ "pipe", "coldpipe" }) do
		local button = self:addButton("", DH_Window.onMill, "primary")
		button.pipe = name
		table.insert(self.millBtns, button)
	end
	self.deliverBtn = self:addButton(getText("IGUI_DelHeat_SiteDeliverBtn"), DH_Window.onDeliver)
	self.finishBtn = self:addButton(getText("IGUI_DelHeat_SiteFinishBtn"), DH_Window.onFinish, "primary")
	self.removeBtn = self:addButton(getText("IGUI_DelHeat_Dismantle"), DH_Window.onRemove)
	self:refresh()
end

local function place(button, x, y, visible)
	button:setX(x)
	button:setY(y)
	button:setVisible(visible)
end

-- A greyed out button says why in its tooltip.
local function enable(button, why)
	button:setEnable(why == nil)
	button:setTooltip(why)
end

local function retitle(button, title)
	button:setTitle(title)
	button:setWidth(buttonWidth(title))
end

-- The line under the name in the header: whether the thing works.
function DH_Window:setStatus(text, colour)
	self.status = { text = text, colour = colour or WHITE }
end

-- Returns the y under the text.
function DH_Window:addLine(y, text, colour)
	for _, part in ipairs(K.wrap(text, self.width - INNER * 2)) do
		table.insert(self.lines, { y = y, text = part, colour = colour or WHITE })
		y = y + ROW
	end
	return y
end

-- A section title with an accent bar; returns the y under it.
function DH_Window:addCaption(y, text)
	y = y + 6
	table.insert(self.captions, { y = y, text = text })
	return y + FONT_H + 6
end

-- marks: fractions of the bar to draw a tick at.
function DH_Window:addBar(y, text, fraction, colour, marks)
	fraction = math.max(0, math.min(1, tonumber(fraction) or 0))
	table.insert(self.bars, { y = y, text = text, fraction = fraction, colour = colour, marks = marks })
	return y + BAR_HGT + 4
end

-- How far the boiler's and the intake's water would still go from here.
function DH_Window:reachLines(d, y)
	y = self:addCaption(y, getText("IGUI_DelHeat_Sec_Pipes"))
	if d.heat then
		y = self:addLine(y, getText("IGUI_DelHeat_ProbeHeatYes", tostring(d.heat)), GREEN)
	else
		y = self:addLine(y, getText("IGUI_DelHeat_ProbeHeatNo"), GREY)
	end
	if d.water then
		y = self:addLine(y, getText("IGUI_DelHeat_ProbeWaterYes", tostring(d.water)), GREEN)
	else
		y = self:addLine(y, getText("IGUI_DelHeat_ProbeWaterNo"), GREY)
	end
	return y
end

function DH_Window:boiler(d, y)
	local right = self.width - INNER
	local admin = DelHeat.isAdmin(self.player)
	local fuel, litres, temp = tonumber(d.fuel) or 0, tonumber(d.litres) or 0, tonumber(d.temp) or 0
	local fuelCapacity, waterCapacity = DelHeat.fuelCapacity(), DelHeat.waterCapacity()
	local load = tonumber(d.load) or 0

	if not d.on then
		self:setStatus(getText("IGUI_DelHeat_Off"))
	elseif litres <= 0 then
		self:setStatus(getText("IGUI_DelHeat_OutOfWater"), RED)
	elseif fuel <= 0 then
		self:setStatus(getText("IGUI_DelHeat_OutOfFuel"), RED)
	else
		self:setStatus(getText("IGUI_DelHeat_Burning"), GREEN)
	end
	y = self:addBar(y, getText("IGUI_DelHeat_Fuel", number1(fuel), tostring(fuelCapacity)), fuel / fuelCapacity,
		FUEL_COLOUR)
	y = self:addBar(y, getText("IGUI_DelHeat_Water", tostring(litres), tostring(waterCapacity)),
		litres / waterCapacity, WATER_COLOUR)
	y = self:addBar(y, getText("IGUI_DelHeat_Temp", tostring(temp)), temp / DelHeat.WATER_MAX, TEMP_COLOUR,
		{ DelHeat.WATER_WARM / DelHeat.WATER_MAX, DelHeat.WATER_HOT / DelHeat.WATER_MAX })
	y = self:addLine(y, getText("IGUI_DelHeat_WarmHint", tostring(DelHeat.WATER_WARM), tostring(DelHeat.WATER_HOT)),
		GREY)

	if (tonumber(d.supply) or 0) > 0 then
		y = self:addLine(y, getText("IGUI_DelHeat_SupplyYes"), GREEN)
	else
		y = self:addLine(y, getText("IGUI_DelHeat_SupplyNo"), RED)
	end
	-- Heat: what is taken of it, Gcal per hour; over the maximum every
	-- radiator gets less.
	local max = tonumber(d.max) or DelHeat.boilerMaxGcal(d.model)
	local gives = math.min(load, max)
	y = self:addBar(y, getText("IGUI_DelHeat_BoilerLoad", number1(load), number1(max)), load / math.max(max, 0.01),
		load > max and RED or TEMP_COLOUR)
	if load > max then
		y = self:addLine(y, getText("IGUI_DelHeat_BoilerOver", tostring(math.floor(max * 100 / load + 0.5))), RED)
	end
	local perHour = DelHeat.burnFor(gives)
	if perHour > 0 then
		y = self:addLine(y, getText("IGUI_DelHeat_BurnRate", number1(perHour), number1(fuel / perHour)))
	end
	y = self:addLine(y, getText("IGUI_DelHeat_WaterRate", number1(DelHeat.waterFor(gives))))
	y = self:addLine(y, getText("IGUI_DelHeat_BoilerReachLine", tostring(DelHeat.boilerReach())), GREY)

	y = y + 4
	retitle(self.toggleBtn, getText(d.on and "IGUI_DelHeat_SwitchOff" or "IGUI_DelHeat_SwitchOn"))
	place(self.toggleBtn, INNER, y, true)
	place(self.fillWaterBtn, right - self.fillWaterBtn.width, y, admin)
	place(self.fillFuelBtn, right - self.fillWaterBtn.width - PAD - self.fillFuelBtn.width, y, admin)
	y = y + BTN_HGT + 4

	if d.model == "steam" then
		y = self:addLine(y, getText("IGUI_DelHeat_StationFuels"), GREY)
		y = self:addLine(y, getText("IGUI_DelHeat_Reserve", number1(tonumber(d.reserve) or 0), tostring(d.stores or 0)),
			(tonumber(d.stores) or 0) > 0 and WHITE or GREY)
	end
	return self:fuelRows(y, fuel, fuelCapacity, DelHeat.fuelAccept(DelHeat.BOILER, d.model))
end

-- The fuel on the player a thing takes (accept), a row and a button per kind.
function DH_Window:fuelRows(y, fuel, fuelCapacity, accept)
	local right = self.width - INNER - 4
	self.fuel, self.fuelAll = DelHeat.fuelGroups(self.player, accept)
	local full = fuelCapacity - fuel <= 0.01
	local why = full and getText("IGUI_DelHeat_Full") or nil
	y = self:addCaption(y, getText("IGUI_DelHeat_FuelOnYou"))
	if #self.fuel == 0 then return self:addLine(y, getText("IGUI_DelHeat_NoFuelItems"), GREY) end
	for i = 1, math.min(FUEL_ROWS, #self.fuel) do
		local group = self.fuel[i]
		local button = self.fuelBtns[i]
		table.insert(self.rows, { y = y, index = i, colour = WHITE,
			text = getText("IGUI_DelHeat_LoadGroup", group.name, tostring(#group.ids), number1(group.units)) })
		place(button, right - button.width, y + (FUEL_ROW - BTN_HGT) / 2, true)
		enable(button, why)
		y = y + FUEL_ROW
	end
	if #self.fuel > FUEL_ROWS then
		y = self:addLine(y, getText("IGUI_DelHeat_MoreFuel", tostring(#self.fuel - FUEL_ROWS)), GREY)
	end
	if #self.fuel > 1 then
		y = y + 4
		place(self.loadAllBtn, right - self.loadAllBtn.width, y, true)
		enable(self.loadAllBtn, why)
		y = y + BTN_HGT + 4
	end
	return y
end

function DH_Window:intake(d, y)
	if d.works then
		self:setStatus(getText("IGUI_DelHeat_Works"), GREEN)
	else
		self:setStatus(getText("IGUI_DelHeat_IntakeNoPower"), RED)
	end
	local boilers = tonumber(d.boilers) or 0
	y = self:addLine(y, getText("IGUI_DelHeat_IntakeBoilers", tostring(boilers)), boilers > 0 and GREEN or RED)
	y = self:addLine(y, getText("IGUI_DelHeat_IntakeOutput", tostring(DelHeat.intakeRate())))
	y = self:addLine(y, getText("IGUI_DelHeat_IntakeReachLine", tostring(DelHeat.intakeReach())), GREY)
	return y
end

-- A house's bill for a metered service (power, heating) from Delirium
-- Economy's copy of the state: the month's units x price, the debt. billKey
-- takes the units, the price and the sum.
function DH_Window:houseBill(d, y, service, billKey)
	local state = DelEcon.getState and DelEcon.getState()
	local safehouse = d.house and DelEcon.findSafehouse and DelEcon.findSafehouse(d.house)
	if not safehouse or not DelEcon.serviceUsage then return y end
	local id, provider, charged = DelEcon.houseService(state, safehouse, service)
	if not provider then return y end
	if not charged then return self:addLine(y, getText("IGUI_DelHeat_PanelNoCharge"), GREY) end
	local used = DelEcon.serviceUsage(state, safehouse, service)
	local price = DelEcon.servicePrice(provider, service)
	y = self:addLine(y, getText(billKey, string.format("%.1f", used), Currency.format(price),
		Currency.format(DelShops.round(used * price))))
	local debt = DelEcon.debtTo(DelEcon.houseEntry(state, safehouse), id)
	if debt > 0 and not d.cut then
		local _, left = DelEcon.isServiceCut(state, safehouse, service)
		y = self:addLine(y, getText("IGUI_DelHeat_PanelDebt", Currency.format(debt), tostring(left or 0)), RED)
	end
	return y
end

-- The power company of a panel and the house's bill.
function DH_Window:panelBill(d, y)
	local state = DelEcon.getState and DelEcon.getState()
	y = self:addCaption(y, getText("IGUI_DelHeat_Sec_Bill"))
	local hall = d.hall and DelEcon.getHall and DelEcon.getHall(state, d.hall)
	if hall then
		y = self:addLine(y, getText("IGUI_DelHeat_PanelHall", DelEcon.hallName(hall)))
	elseif not d.hall then
		y = self:addLine(y, getText("IGUI_DelHeat_PanelFree"), GREY)
	end
	y = self:addLine(y, getText("IGUI_DelHeat_PanelKw", string.format("%.2f", tonumber(d.kw) or 0)))
	return self:houseBill(d, y, DelHeat.POWER_ACTIVITY, "IGUI_DelHeat_PanelBill")
end

-- The heat company of a house (bound in Economy), what its radiators take
-- now and the month's bill.
function DH_Window:heatBill(d, y)
	y = self:addCaption(y, getText("IGUI_DelHeat_Sec_Bill"))
	if not d.house then return self:addLine(y, getText("IGUI_DelHeat_HeatNoHouse"), GREY) end
	if d.cut then y = self:addLine(y, getText("IGUI_DelHeat_HeatCut"), RED) end
	local state = DelEcon.getState and DelEcon.getState()
	local safehouse = DelEcon.findSafehouse and DelEcon.findSafehouse(d.house)
	local id, provider = nil, nil
	if safehouse and DelEcon.houseService then id, provider = DelEcon.houseService(state, safehouse, DelHeat.ACTIVITY) end
	if provider then
		y = self:addLine(y, getText("IGUI_DelHeat_HeatHall", DelEcon.hallName(provider)))
	else
		y = self:addLine(y, getText("IGUI_DelHeat_HeatFree"), GREY)
	end
	y = self:addLine(y, getText("IGUI_DelHeat_HouseGcal", string.format("%.2f", tonumber(d.houseGcal) or 0)))
	return self:houseBill(d, y, DelHeat.ACTIVITY, "IGUI_DelHeat_HeatBill")
end

-- House power panel: on or off, the company and the bill, how far it
-- powers the house.
function DH_Window:panel(d, y)
	if d.cut then
		self:setStatus(getText("IGUI_DelHeat_PanelCut"), RED)
	elseif d.tripped then
		self:setStatus(getText("IGUI_DelHeat_PanelTripped"), RED)
	elseif d.on then
		self:setStatus(getText("IGUI_DelHeat_PanelOn"), GREEN)
	else
		self:setStatus(getText("IGUI_DelHeat_PanelOff"), RED)
	end
	y = self:panelBill(d, y)
	-- The pole it takes the power from.
	y = self:addCaption(y, getText("IGUI_DelHeat_Sec_Network"))
	if not d.pole then
		y = self:addLine(y, getText("IGUI_DelHeat_PanelNoPole", tostring(d.reach or DelHeat.PANEL_REACH)), RED)
	elseif d.polePowered then
		y = self:addLine(y, getText("IGUI_DelHeat_PanelPoleOn", tostring(d.poleDist or 0), tostring(d.netPoles or 1)), GREEN)
	else
		y = self:addLine(y, getText("IGUI_DelHeat_PanelPoleOff", tostring(d.poleDist or 0), tostring(d.netPoles or 1)), RED)
	end
	if d.limited and d.netCapacity and (d.polePowered or d.tripped) then
		y = self:addLine(y, getText("IGUI_DelHeat_NetLoad", number1(d.netKw or 0), number1(d.netCapacity)),
			d.tripped and RED or WHITE)
	end
	y = self:addLine(y, getText("IGUI_DelHeat_PanelRange", tostring(d.range or 20), tostring(d.floors or 3)))
	return y
end

-- A fuel store of the power station: its stock, the boilers it feeds, the
-- fuel of its kind on the player.
function DH_Window:store(d, y)
	local right = self.width - INNER
	local admin = DelHeat.isAdmin(self.player)
	local fuel, capacity = tonumber(d.fuel) or 0, tonumber(d.capacity) or DelHeat.storeCapacity()
	y = self:addBar(y, getText("IGUI_DelHeat_StoreFuel", number1(fuel), tostring(capacity)), fuel / capacity, FUEL_COLOUR)
	local boilers = tonumber(d.boilers) or 0
	y = self:addLine(y, getText("IGUI_DelHeat_StoreBoilers", tostring(boilers)), boilers > 0 and GREEN or RED)
	y = self:addLine(y, getText("IGUI_DelHeat_StoreHint"), GREY)
	y = y + 4
	if admin then
		place(self.fillFuelBtn, right - self.fillFuelBtn.width, y, true)
		y = y + BTN_HGT + 4
	end
	return self:fuelRows(y, fuel, capacity, DelHeat.fuelAccept(DelHeat.STORE, d.model))
end

-- The turbine set: running or why not, its boilers, the pole and the
-- network it powers, the load it puts on the boilers.
function DH_Window:turbine(d, y)
	if d.running then
		self:setStatus(getText("IGUI_DelHeat_TurbineRuns"), GREEN)
	elseif (tonumber(d.boilers) or 0) < 1 then
		self:setStatus(getText("IGUI_DelHeat_TurbineNoSteam"), RED)
	else
		self:setStatus(getText("IGUI_DelHeat_TurbineCold"), RED)
	end
	y = self:addLine(y, getText("IGUI_DelHeat_TurbineBoilers", tostring(d.boilers or 0), tostring(d.temp or 0),
		tostring(d.need or DelHeat.TURBINE_TEMP)))
	y = self:addCaption(y, getText("IGUI_DelHeat_Sec_Network"))
	if d.pole then
		y = self:addLine(y, getText("IGUI_DelHeat_TurbinePole", tostring(d.poleDist or 0), tostring(d.netPoles or 1),
			tostring(d.netPanels or 0)), GREEN)
	else
		y = self:addLine(y, getText("IGUI_DelHeat_TurbineNoPole", tostring(d.reach or DelHeat.STATION_REACH)), RED)
	end
	if d.pole and d.limited then
		local capacity = tonumber(d.capacity) or 0
		if d.running then
			y = self:addLine(y, getText("IGUI_DelHeat_NetLoad", number1(d.kw or 0), number1(capacity)),
				d.tripped and RED or WHITE)
		end
		if d.tripped then y = self:addLine(y, getText("IGUI_DelHeat_NetTripped"), RED) end
	end
	y = self:addLine(y, getText("IGUI_DelHeat_TurbineMax", number1(DelHeat.turbineMaxKw())), GREY)
	if (tonumber(d.share) or 1) < 1 then
		y = self:addLine(y, getText("IGUI_DelHeat_TurbineShort", tostring(math.floor((tonumber(d.share) or 1) * 100 + 0.5))), RED)
	end
	y = self:addLine(y, getText("IGUI_DelHeat_TurbineSteam", number1(d.gcal or 0)), GREY)
	return y
end

local function hasMask(player)
	return player:getInventory():getAllEvalRecurse(function(item)
		return item:hasTag(ItemTag.WELDING_MASK) or item:getType() == "WeldingMask"
	end):size() > 0
end

-- A construction site: what it is for, every material carried in of what it
-- needs (and how many the player has on them), the skills of the finishing;
-- carry in, finish.
function DH_Window:site(d, y)
	local plan = d.name and DelHeat.SITE_PLANS[d.name]
	if not plan then return self:addLine(y, getText("IGUI_DelHeat_NoRecord"), RED) end
	local right = self.width - INNER
	local admin = DelHeat.isAdmin(self.player)
	self:setStatus(getText("IGUI_DelHeat_SiteOf", getText("IGUI_DelHeat_Kind_" .. d.name)))
	y = self:addCaption(y, getText("IGUI_DelHeat_Sec_Materials"))
	local have = type(d.have) == "table" and d.have or {}
	local complete, moving = true, 0
	for i, entry in ipairs(plan.needs) do
		local got = tonumber(have[i]) or 0
		local label = entry.label and getText(entry.label) or getItemNameFromFullType(entry.types[1])
		if entry.uses then label = getText("IGUI_DelHeat_SiteUses", label) end
		local text = getText("IGUI_DelHeat_SiteNeed", label, tostring(got), tostring(entry.count))
		if got < entry.count then
			complete = false
			local onYou = DelHeat.needOnPlayer(self.player, entry)
			if onYou > 0 then
				text = text .. "   " .. getText("IGUI_DelHeat_SiteOnYou", tostring(onYou))
				moving = moving + math.min(onYou, entry.count - got)
			end
		end
		y = self:addLine(y, text, got >= entry.count and GREEN or WHITE)
	end
	y = y + 4
	local names, skillWhy = {}, nil
	for _, skill in ipairs(plan.skills or {}) do
		local perkName = getText("IGUI_perks_" .. skill[1])
		table.insert(names, perkName .. " " .. tostring(skill[2]))
		if not skillWhy and self.player:getPerkLevel(Perks.FromString(skill[1])) < skill[2] then
			skillWhy = getText("IGUI_DelHeat_SiteSkill", tostring(skill[2]), perkName)
		end
	end
	y = self:addLine(y, getText("IGUI_DelHeat_SiteSkills", table.concat(names, ", ")), skillWhy and RED or GREY)
	local noMask = plan.mask and not hasMask(self.player)
	if plan.mask then y = self:addLine(y, getText("IGUI_DelHeat_SiteMask"), noMask and RED or GREY) end
	y = self:addLine(y, getText("IGUI_DelHeat_SiteHint"), GREY)

	y = y + 4
	self.siteMoving = moving
	place(self.deliverBtn, INNER, y, true)
	enable(self.deliverBtn, moving < 1 and getText("IGUI_DelHeat_SiteNothing") or nil)
	local why
	if not admin then
		local rights = DelHeat.whyNotDismantle(self.player, d.name)
		if rights then
			why = getText(rights)
		elseif not complete then
			why = getText("IGUI_DelHeat_SiteMissing")
		elseif skillWhy then
			why = skillWhy
		elseif noMask then
			why = getText("IGUI_DelHeat_SiteNeedMask")
		end
	end
	place(self.finishBtn, right - self.finishBtn.width, y, true)
	enable(self.finishBtn, why)
	return y + BTN_HGT + 4
end

-- The pipe mill: power, the sheets the player carries, a button per pipe.
function DH_Window:mill(d, y)
	if d.powered then
		self:setStatus(getText("IGUI_DelHeat_Works"), GREEN)
	else
		self:setStatus(getText("IGUI_DelHeat_MillNoPower"), RED)
	end
	y = self:addLine(y, getText("IGUI_DelHeat_MillRate", tostring(DelHeat.MILL_PIPES)))
	local have = DelHeat.countOf(self.player, DelHeat.MILL_SHEET)
	local sheets = math.min(have, DelHeat.MILL_BATCH)
	y = self:addLine(y, getText("IGUI_DelHeat_MillSheets", tostring(have), tostring(DelHeat.MILL_BATCH)),
		have > 0 and WHITE or RED)
	local why
	if not d.powered then
		why = getText("IGUI_DelHeat_MillNoPower")
	elseif sheets < 1 then
		why = getText("IGUI_DelHeat_MillNoSheets")
	end
	y = self:addCaption(y, getText("IGUI_DelHeat_Sec_Work"))
	for _, button in ipairs(self.millBtns) do
		retitle(button, getText("IGUI_DelHeat_MillMake_" .. button.pipe, tostring(sheets * DelHeat.MILL_PIPES),
			tostring(sheets)))
		place(button, INNER, y, true)
		enable(button, why)
		button.sheets = sheets
		y = y + BTN_HGT + 4
	end
	return y
end

function DH_Window:pump(d, y)
	if d.works then
		self:setStatus(getText("IGUI_DelHeat_Works"), GREEN)
	else
		self:setStatus(getText("IGUI_DelHeat_PumpNoPower"), RED)
	end
	y = self:addLine(y, getText("IGUI_DelHeat_PumpPush", tostring(DelHeat.pumpReach())), GREY)
	return self:reachLines(d, y)
end

function DH_Window:inlet(d, y)
	if d.fed then
		self:setStatus(getText("IGUI_DelHeat_InletFed"), GREEN)
		y = self:addBar(y, getText("IGUI_DelHeat_Temp", tostring(d.temp or 0)), (tonumber(d.temp) or 0) / DelHeat.WATER_MAX,
			TEMP_COLOUR, { DelHeat.WATER_WARM / DelHeat.WATER_MAX, DelHeat.WATER_HOT / DelHeat.WATER_MAX })
	else
		self:setStatus(getText("IGUI_DelHeat_InletDry"), RED)
	end
	y = self:addLine(y, getText("IGUI_DelHeat_InletRadius", tostring(DelHeat.inletRadius())))
	y = self:addLine(y, getText("IGUI_DelHeat_InletRads", tostring(d.rads or 0)))
	y = self:heatBill(d, y)
	return self:reachLines(d, y)
end

function DH_Window:tap(d, y)
	if d.fed then
		self:setStatus(getText("IGUI_DelHeat_TapFed"), GREEN)
	else
		self:setStatus(getText("IGUI_DelHeat_TapDry"), RED)
	end
	local capacity = tonumber(d.capacity) or 1
	y = self:addBar(y, getText("IGUI_DelHeat_TapTank", tostring(d.litres or 0), tostring(math.floor(capacity))),
		(tonumber(d.litres) or 0) / capacity, WATER_COLOUR)
	y = self:addLine(y, getText(d.clean and "IGUI_DelHeat_TapClean" or "IGUI_DelHeat_TapTainted"), d.clean and WHITE or RED)
	y = self:addLine(y, getText("IGUI_DelHeat_TapRadius", tostring(DelHeat.tapRadius())))
	y = self:addLine(y, getText("IGUI_DelHeat_TapFixtures", tostring(d.fixtures or 0), tostring(d.fillable or 0)))
	y = self:addLine(y, getText("IGUI_DelHeat_TapRate", tostring(math.floor(DelHeat.intakeRate()))), GREY)
	return self:reachLines(d, y)
end

function DH_Window:radiator(d, y)
	local level = tonumber(d.level) or 0
	if d.closed then
		self:setStatus(getText("IGUI_DelHeat_ValveIsClosed"), GREY)
	elseif d.cut then
		self:setStatus(getText("IGUI_DelHeat_HeatCut"), RED)
	elseif not d.fed then
		self:setStatus(getText("IGUI_DelHeat_RadiatorDry"), RED)
	elseif level <= 0 then
		self:setStatus(getText("IGUI_DelHeat_RadiatorCold"))
	else
		self:setStatus(getText("IGUI_DelHeat_RadiatorWarm"), GREEN)
	end
	local percent = math.floor(level * 100 / DelHeat.LEVELS + 0.5)
	y = self:addBar(y, getText("IGUI_DelHeat_RadiatorHot", tostring(percent)), level / DelHeat.LEVELS, TEMP_COLOUR)
	if d.fed then y = self:addLine(y, getText("IGUI_DelHeat_Temp", tostring(d.temp or 0))) end
	local climate = getClimateManager()
	if climate and self.player:getCurrentSquare() then
		local air = climate:getAirTemperatureForCharacter(self.player, true)
		y = self:addLine(y, getText("IGUI_DelHeat_RadiatorAir", string.format("%.1f", air)))
	end
	y = self:addLine(y, getText("IGUI_DelHeat_RadiatorGcal", string.format("%.2f", tonumber(d.gcal) or 0),
		number1(DelHeat.radiatorGcal())))
	y = self:addLine(y, getText("IGUI_DelHeat_RadiatorReach", tostring(DelHeat.radiatorRadius())), GREY)
	y = self:addLine(y, getText("IGUI_DelHeat_WarmHint", tostring(DelHeat.WATER_WARM), tostring(DelHeat.WATER_HOT)),
		GREY)
	if d.house then y = self:heatBill(d, y) end
	return y
end

-- Builds the lines and the bars and places the buttons for what the server
-- told last; the height follows what is shown.
function DH_Window:refresh(again)
	local d = self.data
	local kind = self.node.kind
	local name = DelHeat.nodeName(self.node)
	-- The header (name and status), the body box under it, the footer (who
	-- built it, dismantle) under the box.
	self.headerY = self:titleBarHeight() + PAD
	self.headerH = K.MEDIUM_H + FONT_H * math.max(1, #(self.statusLines or {})) + 20
	self.bodyY = self.headerY + self.headerH + PAD
	local y = self.bodyY + 6
	self.lines, self.bars, self.captions, self.rows = {}, {}, {}, {}
	self.status = nil
	place(self.toggleBtn, 0, 0, false)
	place(self.fillFuelBtn, 0, 0, false)
	place(self.fillWaterBtn, 0, 0, false)
	place(self.loadAllBtn, 0, 0, false)
	for _, button in ipairs(self.fuelBtns) do
		place(button, 0, 0, false)
	end
	for _, button in ipairs(self.millBtns) do
		place(button, 0, 0, false)
	end
	place(self.deliverBtn, 0, 0, false)
	place(self.finishBtn, 0, 0, false)
	-- A site takes the rights of the part it is built for.
	if kind == DelHeat.SITE and d and d.name then name = d.name end

	if not d then
		self:setStatus(getText("IGUI_DelHeat_NoData"), GREY)
	elseif d.kind ~= kind then
		-- Sprites the state knows nothing of, or the thing is gone.
		self:setStatus(getText("IGUI_DelHeat_NoRecord"), RED)
	elseif kind == DelHeat.BOILER then
		y = self:boiler(d, y)
	elseif kind == DelHeat.INTAKE then
		y = self:intake(d, y)
	elseif kind == DelHeat.PUMP then
		y = self:pump(d, y)
	elseif kind == DelHeat.INLET then
		y = self:inlet(d, y)
	elseif kind == DelHeat.RADIATOR then
		y = self:radiator(d, y)
	elseif kind == DelHeat.TAP then
		y = self:tap(d, y)
	elseif kind == DelHeat.MILL then
		y = self:mill(d, y)
	elseif kind == DelHeat.PANEL then
		y = self:panel(d, y)
	elseif kind == DelHeat.TURBINE then
		y = self:turbine(d, y)
	elseif kind == DelHeat.STORE then
		y = self:store(d, y)
	elseif kind == DelHeat.SITE then
		y = self:site(d, y)
	elseif kind == DelHeat.SUPPORT then
		y = self:addLine(y, getText("IGUI_DelHeat_SupportInfo"), GREY)
	else
		y = self:reachLines(d, y)
	end

	-- A long status wraps and the header grows: build again under it.
	local statusLines = self.status and K.wrap(self.status.text, self.width - PAD * 2 - 28) or {}
	local before = #(self.statusLines or {})
	self.statusLines = statusLines
	if not again and math.max(1, #statusLines) ~= math.max(1, before) then return self:refresh(true) end
	-- An empty body (only the status) is not drawn.
	self.bodyH = y + 2 - self.bodyY
	if #self.lines + #self.bars + #self.captions + #self.rows == 0 then self.bodyH = 0 end
	y = self.bodyH > 0 and (self.bodyY + self.bodyH + PAD) or self.bodyY

	self.builtBy = d and d.kind == kind and d.by and getText("IGUI_DelHeat_BuiltBy", tostring(d.by)) or nil
	local admin = DelHeat.isAdmin(self.player)
	local footer = self.builtBy ~= nil
	if admin or DelHeat.playersBuild() then
		retitle(self.removeBtn, getText(admin and "IGUI_DelHeat_Remove" or "IGUI_DelHeat_Dismantle"))
		place(self.removeBtn, self.width - PAD - self.removeBtn.width, y, true)
		local why = DelHeat.whyNotDismantle(self.player, name)
		enable(self.removeBtn, why and getText(why) or nil)
		footer = true
	else
		place(self.removeBtn, 0, 0, false)
	end
	self.footerY = y + (BTN_HGT - FONT_H) / 2
	if footer then y = y + BTN_HGT + PAD end
	self:setHeight(y)
end

function DH_Window:update()
	ISCollapsableWindow.update(self)
	self.tick = self.tick + 1
	if self.tick < REFRESH_TICKS then return end
	self.tick = 0
	local dx, dy = self.node.x - self.player:getX(), self.node.y - self.player:getY()
	if dx * dx + dy * dy > CLOSE_DISTANCE * CLOSE_DISTANCE then
		self:close()
		return
	end
	-- The fuel in the inventory and the rights change without the server.
	self:refresh()
end

-- The boxes; the text and the bars go on top in render().
function DH_Window:prerender()
	ISCollapsableWindow.prerender(self)
	if not self.headerY then return end
	local w = self.width - PAD * 2
	K.panel(self, PAD, self.headerY, w, self.headerH, 0.7)
	self:drawRect(PAD, self.headerY, 4, self.headerH, 1, K.ACCENT.r, K.ACCENT.g, K.ACCENT.b)
	if (self.bodyH or 0) > 0 then K.panel(self, PAD, self.bodyY, w, self.bodyH) end
end

function DH_Window:render()
	ISCollapsableWindow.render(self)
	if not self.headerY then return end
	local hy = self.headerY
	K.text(self, getText("IGUI_DelHeat_Kind_" .. DelHeat.nodeName(self.node)), PAD + 14, hy + 7, K.TEXT, UIFont.Medium)
	if self.status then
		for i, text in ipairs(self.statusLines or {}) do
			K.text(self, text, PAD + 14, hy + 11 + K.MEDIUM_H + (i - 1) * FONT_H, self.status.colour)
		end
	end

	local width = self.width - INNER * 2
	for _, bar in ipairs(self.bars or {}) do
		local c = bar.colour
		self:drawRect(INNER, bar.y, width, BAR_HGT, 0.8, 0.03, 0.03, 0.03)
		if bar.fraction > 0 then
			self:drawRect(INNER + 1, bar.y + 1, (width - 2) * bar.fraction, BAR_HGT - 2, 0.85, c.r, c.g, c.b)
			-- A lighter top edge, like the plates of the buttons.
			self:drawRect(INNER + 1, bar.y + 1, (width - 2) * bar.fraction, 2, 0.25, 1, 1, 1)
		end
		for _, mark in ipairs(bar.marks or {}) do
			self:drawRect(INNER + width * mark, bar.y + 2, 1, BAR_HGT - 4, 0.8, K.TEXT.r, K.TEXT.g, K.TEXT.b)
		end
		self:drawRectBorder(INNER, bar.y, width, BAR_HGT, 0.9, K.RIM.r, K.RIM.g, K.RIM.b)
		self:drawTextCentre(bar.text, self.width / 2, bar.y + (BAR_HGT - FONT_H) / 2, K.TEXT.r, K.TEXT.g, K.TEXT.b, 1,
			UIFont.Small)
	end
	-- Fuel rows: zebra with a line under each, the button on the right.
	for _, row in ipairs(self.rows or {}) do
		if row.index % 2 == 0 then
			self:drawRect(INNER - 4, row.y, width + 8, FUEL_ROW, 0.18, 0, 0, 0)
		else
			self:drawRect(INNER - 4, row.y, width + 8, FUEL_ROW, 0.05, 1, 1, 1)
		end
		self:drawRect(INNER - 4, row.y + FUEL_ROW - 1, width + 8, 1, 0.5, K.LINE.r, K.LINE.g, K.LINE.b)
		K.text(self, row.text, INNER + 4, row.y + (FUEL_ROW - FONT_H) / 2, row.colour)
	end
	for _, caption in ipairs(self.captions or {}) do
		K.caption(self, caption.text, INNER - 4, caption.y)
	end
	for _, line in ipairs(self.lines or {}) do
		K.text(self, line.text, INNER, line.y, line.colour)
	end
	if self.builtBy then K.text(self, self.builtBy, PAD + 4, self.footerY, K.DIM) end
end

-- ---------------------------------------------------------------------------
-- Buttons
-- ---------------------------------------------------------------------------

function DH_Window:coords()
	return { x = self.square:getX(), y = self.square:getY(), z = self.square:getZ() }
end

function DH_Window:onToggle()
	DelHeat.send("toggle", self:coords())
end

function DH_Window:onFill(button)
	local args = self:coords()
	args.what = button.what
	DelHeat.send("fill", args)
end

function DH_Window:onLoadRow(button)
	local group = self.fuel and self.fuel[button.index]
	if group then DelHeat.loadFuel(self.player, self.node, self.square, group.ids) end
end

function DH_Window:onLoadAll()
	if self.fuelAll and #self.fuelAll > 0 then
		DelHeat.loadFuel(self.player, self.node, self.square, self.fuelAll)
	end
end

-- Walks up to the mill and works it: no pipe wrench needed.
function DH_Window:onMill(button)
	local sheets = button.sheets or 0
	if sheets < 1 then return end
	local at = self:coords()
	local args = { x = at.x, y = at.y, z = at.z, kind = button.pipe, count = sheets }
	DelHeat.act(self.player, { { x = at.x, y = at.y, z = at.z } }, "mill", args,
		DelHeat.MILL_TIME * (sheets + 1), true)
end

-- Carries the materials in: no pipe wrench needed.
function DH_Window:onDeliver()
	local at = self:coords()
	local moving = self.siteMoving or 0
	if moving < 1 then return end
	DelHeat.act(self.player, { at }, "siteDeliver", at,
		math.min(900, DelHeat.SITE_DELIVER_TIME + 4 * moving), true)
end

function DH_Window:onFinish()
	local plan = self.data and self.data.name and DelHeat.SITE_PLANS[self.data.name]
	if not plan then return end
	local at = self:coords()
	DelHeat.act(self.player, { at }, "siteFinish", at, plan.time)
end

function DH_Window:onRemove()
	local name = DelHeat.nodeName(self.node)
	local at = self:coords()
	DelHeat.act(self.player, { { x = at.x, y = at.y, z = at.z } }, "remove", at, DelHeat.TIME[name] or 200)
	self:close()
end

function DH_Window:close()
	ISCollapsableWindow.close(self)
	self:removeFromUIManager()
	if DH_Window.instance == self then DH_Window.instance = nil end
end

function DH_Window:new(x, y, width, height, player, node, square)
	local o = ISCollapsableWindow:new(x, y, width, height)
	setmetatable(o, self)
	self.__index = self
	o.player = player
	o.node = node
	o.square = square
	-- The name of the mod: the name of the thing is in the header.
	o.title = "Delirium Utilities"
	o.resizable = false
	o.tick = 0
	o.lines = {}
	o.bars = {}
	return o
end
