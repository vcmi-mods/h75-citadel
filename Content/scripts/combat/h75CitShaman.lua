local Base = require("battleEvent/battleEvent")
local X = require("h75-citadel:combat/h75CitLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII 7.5 Citadel: "Renewal" of the Totem Bearer (war machine) (7.5 A_shaman_Support: heals one ally for several rounds; no effect on undead and constructs).
--- At each round start: first heal the allies with Renewal, then give Renewal to the most wounded living ally that lacks it (healed once right away). Heals only, no resurrection.
---   min base amount, max extra per point of hero Power, turns number of heals

local RENEW, KEY = "H75CIT_RENEW_H75CT", "h75CitRenew"

local function heal(server, battle, t, amount)
	if t:getMaxHealth() - t:getFirstHPleft() <= 0 then return end
	local healed = server:healUnit(battle, t, amount, ENUM.HealLevel.heal, ENUM.HealPower.permanent)
	if (healed or 0) > 0 then
		X.log(server, battle, 31, { X.name(t) }, { healed })
		X.anim(server, battle, t, "h75CitCare")
	end
end

function Script:onRoundStart(server, battle, unit, other)
	if not unit:isAlive() then return end
	local side, best, lack = unit:getSide(), nil, 0
	local amount = (self.min or 20) + (self.max or 5) * X.heroStat(unit, "spellpower", 0)
	for _, o in ipairs(battle:getUnitsIf(function(o)
		return o:isAlive() and not o:isGhost() and not o:isTurret() and o:getSide() == side and X.living(o)
	end)) do
		if X.has(o, RENEW) then heal(server, battle, o, amount)
		else
			local miss = o:getMaxHealth() - o:getFirstHPleft()
			if miss > lack then best, lack = o, miss end
		end
	end
	if best ~= nil then
		X.add(server, battle, best, { type = RENEW, val = amount }, KEY, self.turns or 3, X.src(unit))
		heal(server, battle, best, amount)
	end
	X.refresh(server, battle)
end

return Script
