local Base = require("spells/spellEffect")
local X = require("h75-citadel:combat/h75CitLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII 7.5 Citadel: Dragonfire Molt (the grail "Eternal Fire of Arkath" teaches it to Citadel heroes). Once per battle.
--- Every own living stack (not undead, constructs, war machines, summons or clones) regains base% + Power x perPower% of its losses this battle and can resurrect fallen creatures;
--- then for `turns` rounds carries the engine's Fire Shield trigger (core:fireShield) at shield%: enemies attacking it in melee take reflected fire damage.

local DONE = "h75CitRebirth"

local function own(mechanics, pred)
	local side = mechanics:getCasterSide()
	return mechanics:getBattle():getUnitsIf(function(u) return u:getSide() == side and not u:isGhost() and not u:isTurret() and pred(u) end)
end

local function hosts(mechanics)
	return own(mechanics, function(u)
		return u:isAlive() and not u:isClone() and X.living(u) and not u:copy():isSummoned()
	end)
end

local function used(mechanics) return #own(mechanics, function(u) return X.A.markValue(u, DONE) ~= nil end) > 0 end

--- How much to restore: total health at battle start minus now
local function amount(self, mechanics, u)
	local pct = math.min(100, (self.base or 30) + (mechanics:getEffectPower() or 0) * (self.perPower or 1))
	return math.floor(math.max(0, u:getBaseAmount() * u:getMaxHealth() - u:getAvailableHealth()) * pct / 100)
end

function Script:applicableGeneral(mechanics, problem)
	if not used(mechanics) and #hosts(mechanics) > 0 then return true end
	problem:addStandard(mechanics, ENUM.SpellCastProblem.noAppropriateTarget)
	return false
end

function Script:applicableTarget(mechanics, problem, target) return true end

function Script:apply(mechanics, server, target)
	if used(mechanics) then return end
	local battle, list = mechanics:getBattle(), hosts(mechanics)
	for _, u in ipairs(own(mechanics, function(o) return o:isAlive() end)) do X.A.setMark(server, battle, u, DONE, 1) end
	X.animAll(server, battle, list, "h75CitRebirth")   -- fire first (once for the whole army), then regrowth
	X.log(server, battle, 42, {}, { self.turns or 3 })
	for _, u in ipairs(list) do
		local v = amount(self, mechanics, u)
		if v > 0 then
			local healed = server:healUnit(battle, u, v, X.healLevel(u), ENUM.HealPower.permanent)
			if (healed or 0) > 0 then X.log(server, battle, 32, { X.name(u) }, { healed }) end
		end
		X.add(server, battle, u, { type = "BATTLE_EVENT_TRIGGER", subtype = "core:fireShield", val = self.shield or 30, hidden = true }, "fireShield", self.turns or 3)
		X.add(server, battle, u, { type = "H75CIT_REBIRTH_H75CT", val = self.shield or 30 }, "h75CitFlame", self.turns or 3)
	end
	X.refresh(server, battle)
end

--- Hover estimate: total healing of the whole army
Script.getHealthChange = X.preview(function(self, mechanics, spellTarget)
	local hp = 0
	for _, u in ipairs(hosts(mechanics)) do hp = hp + amount(self, mechanics, u) end
	return { hpDelta = hp, unitsDelta = 0 }
end)

function Script:describeTargetStep(mechanics, partialTarget, hoveredHex) return nil end

return Script
