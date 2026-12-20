local Base = require("spells/spellEffect")
local X = require("h75-citadel:combat/h75CitLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII 7.5 Citadel: Toxin Explosion (A_Nova, the 7.5 molt ultimate; the faction skill Swamp Venom at expert gives it to the hero).
--- All enemies with a Citadel poison take Power x perPower + base air damage, and their Swamp Venom is used up.
--- Cannot be cast when no enemy is poisoned.

local function victims(mechanics)
	local side = mechanics:getCasterSide()
	return mechanics:getBattle():getUnitsIf(function(u)
		return u:isAlive() and not u:isGhost() and not u:isTurret() and not u:isInvincible() and u:getSide() ~= side and X.poisons(u) > 0
			and not X.immuneTo(u, mechanics)
	end)
end

local function amount(self, mechanics) return (mechanics:getEffectPower() or 0) * (self.perPower or 10) + (self.base or 30) end

function Script:applicableGeneral(mechanics, problem)
	if #victims(mechanics) > 0 then return true end
	problem:addStandard(mechanics, ENUM.SpellCastProblem.noAppropriateTarget)
	return false
end

function Script:applicableTarget(mechanics, problem, target) return true end

function Script:apply(mechanics, server, target)
	local battle = mechanics:getBattle()
	local dmg, list = amount(self, mechanics), victims(mechanics)
	X.animAll(server, battle, list, "h75CitPoison")
	for _, u in ipairs(list) do
		local P = X.POISON.swamp
		X.drop(server, battle, u, P.key, { P.show })
		X.A.clearMark(server, battle, u, P.key .. "Amount")
		X.strike(server, battle, u, dmg, "air", nil, 30)
	end
	X.refresh(server, battle)
end

--- Hover estimate: total over all poisoned enemies (without magic resistance)
Script.getHealthChange = X.preview(function(self, mechanics, spellTarget)
	local hp, dead, dmg = 0, 0, amount(self, mechanics)
	for _, u in ipairs(victims(mechanics)) do
		local v = X.schoolDamage(u, dmg, "air")
		if v > 0 then
			local first = u:getFirstHPleft()
			hp = hp + math.min(v, u:getAvailableHealth())
			if v >= first then dead = dead + math.min(u:getCount(), 1 + math.floor((v - first) / u:getMaxHealth())) end
		end
	end
	return { hpDelta = -hp, unitsDelta = -dead }
end)

function Script:describeTargetStep(mechanics, partialTarget, hoveredHex) return nil end

return Script
