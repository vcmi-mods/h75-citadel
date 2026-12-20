local Base = require("spells/spellEffect")
local X = require("h75-citadel:combat/h75CitLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII 7.5 Citadel: summoning effect of Summon Centaurs. Written in the same spell as the engine's summon, with a key sorted after it (the engine runs them in key order),
--- After summoning, play the animation once on the Saurian Centaurs summoned by this side. It cannot go in the spell's animation: a spell without a target has no impact point and fills the whole screen.

local CENTAUR = "h75-citadel:h75CitSaurianCentaur"

function Script:apply(mechanics, server, target)
	if not server:describeChanges() then return end
	local battle, side = mechanics:getBattle(), mechanics:getCasterSide()
	local list = battle:getUnitsIf(function(o)
		return o:isAlive() and not o:isGhost() and o:getSide() == side and o:getCreature():getJsonKey() == CENTAUR and o:copy():isSummoned()
	end)
	if #list == 0 then return end
	local n = 0
	for _, o in ipairs(list) do n = n + o:getCount() end
	X.log(server, battle, 43, {}, { math.max(1, mechanics:getEffectPower() or 1), n })
	X.animAll(server, battle, list, "h75CitSummon")
	X.refresh(server, battle)
end

function Script:describeTargetStep(mechanics, partialTarget, hoveredHex) return nil end

return Script
