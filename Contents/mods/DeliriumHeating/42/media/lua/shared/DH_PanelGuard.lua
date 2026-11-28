-- Delirium Heating - a house power panel is a vanilla IsoGenerator under the
-- hood (DH_Server.lua, keepPanel), so vanilla offers its generator actions on
-- it: take it, switch it, plug it, fix it, fill it. Taking it would hand the
-- player its hidden item - a silent generator. Those actions are refused for
-- a panel: isValid runs on the client and again on the server.

require "TimedActions/ISTakeGenerator"
require "TimedActions/ISActivateGenerator"
require "TimedActions/ISPlugGenerator"
require "TimedActions/ISFixGenerator"
require "TimedActions/ISAddFuel"
require "DH_Shared"

local function guard(class)
	if not class or not class.isValid then return end
	local isValid = class.isValid
	class.isValid = function(self, ...)
		if DelHeat.isPanelObject(self.generator) then return false end
		return isValid(self, ...)
	end
end

guard(ISTakeGenerator)
guard(ISActivateGenerator)
guard(ISPlugGenerator)
guard(ISFixGenerator)
guard(ISAddFuel)
