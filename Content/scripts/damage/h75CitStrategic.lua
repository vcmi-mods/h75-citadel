local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII 7.5 Citadel damage patch: Strategic Attack (Ironback, Steelback)
---   H75CIT_STRATEGIC_H75CT  attacks against 2-hex units are always lucky strikes (not counted twice with a real lucky strike; also shown in the damage estimate)
--- With HotA game balance installed, lucky strikes do not go through getLuckFactor (always 0); the total is multiplied by getHotALuckFactor instead (luck 2.0, bad luck 0.5),
--- so both are hooked; this mod soft-depends on hota.gamebalance so it loads after it

local STRATEGIC = "H75CIT_STRATEGIC_H75CT"

local function sure(self, info)
	return self:hasBonusOfType(info.attackerBonuses, STRATEGIC) and info.defender:getCreature():isDoubleWide()
end

function Script:getLuckFactor(info)
	if Base.getHotALuckFactor == nil and sure(self, info) then return 1.0 end
	return Base.getLuckFactor(self, info)
end

function Script:getHotALuckFactor(info)
	if sure(self, info) then return 2.0 end
	if Base.getHotALuckFactor == nil then return 1.0 end
	return Base.getHotALuckFactor(self, info)
end

Script:declareBonus(STRATEGIC)

return Script
