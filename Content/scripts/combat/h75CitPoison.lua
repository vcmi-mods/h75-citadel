local Base = require("battleEvent/battleEvent")
local X = require("h75-citadel:combat/h75CitLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII 7.5 Citadel: poisons on attack (or when hit in melee). The poisons themselves are in X.POISON of h75CitLib. addInfo:
---   kind     poison: static / weaken / brittle / fear / volatile / revital / corrode
---   first    true: only the first hit on a living target per battle (Weakening and Debilitating Poison of the dragonfly line)
---   onHit    true: instead poisons the attacker after being hit in melee (Venomous Scales of the war lizard)
---   min, max  damage of Volatile Poison and healing of Revitalizing Poison: min-max per creature
---   turns    number of rounds (default if not set)
--- val: poison value (speed, percentage, morale; 0 or unset uses the default)

function Script:give(server, battle, unit, t)
	local amount = nil
	if (self.min or 0) > 0 then amount = server:rngInt(self.min, self.max or self.min) * unit:getCount() end
	local val = (self.val or 0) > 0 and self.val or nil
	return X.poison(server, battle, unit, t, self.kind, { val = val, turns = self.turns, amount = amount })
end

function Script:onAfterAttack(server, battle, unit, other, payload)
	if self.onHit or not unit:isAlive() then return end
	local key = "h75CitFirst_" .. self.kind
	if self.first and X.A.markValue(unit, key) ~= nil then return end
	local any = false
	for _, t in ipairs(X.hitTargets(battle, unit, payload)) do
		if self:give(server, battle, unit, t) then any = true end
	end
	if not any then return end
	if self.first then X.A.setMark(server, battle, unit, key, 1) end
	X.refresh(server, battle)
end

function Script:onAfterAttacked(server, battle, unit, other, payload)
	if not self.onHit or payload.ranged or other == nil or not other:isAlive() then return end
	local entry = self:ownEntry(unit, payload)
	if entry == nil then return end
	if self:give(server, battle, unit, other) then X.refresh(server, battle) end
end

return Script
