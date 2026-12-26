local Base = require("battleEvent/battleEvent")
local X = require("h75-citadel:combat/h75CitLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII 7.5 Citadel: creature passive abilities, addInfo.kind selects one:
---   shake     Tremor (lizard beasts): after the first move of each round, adjacent enemies take min-max x count air damage at the end of the action
---   support   Military Support (wyvern line): own war machines deal +val% damage (several stacks do not add up)
---   carapace  Hardened Carapace (Sacred Lizard line): while defending, damage taken -val% and damage dealt -val% until its next action
---   shell     Reptilian Shell (Sarcosuchus line): damage taken -val% for each adjacent enemy stack, at most -max%
---   aura      Protective Aura (Sarcosuchus line): with hero Defense >= need, +hp% health; allies take -val% damage, which this stack takes instead
---   ward      the half of Protective Aura placed on allies: the damage they avoid goes to the nearest Sarcosuchus that is least wounded
---   trample   Trample (tyrant line, which also flies): enemies passed over on the way take min-max x count air damage.
---             in sieges with walls H75CIT_WALLED_H75CT is added; the limiter on the unit's FLYING then turns it off, so it walks like normal infantry and cannot cross the walls
---   disperse  Dispersed Venom (Terradon line): at the end of its action adjacent enemies take min-max x count air damage and get Corrosive Poison (Attack and Defense -val%)
---   reflex    Feline Reflexes (Saurian Centaur): chance% at the start of each round to be immune to the first damage of that round
---   protect   Protect the Reptiles (Saurian Centaur): at the end of the first round every ally regains val x count health (no resurrection)
---   request   the half of Ylath's Request placed on the ally: at the end of its action, if it did not attack this time, it shoots the nearest enemy for val% damage

---   reptile   Reptile (whole faction): attack damage taken -val% in the first `turns` rounds (poison immunity comes from the hidden bonus H75_CIT_H75CT)
---             Strategic Attack (Ironback line, hidden bonus H75CIT_STRATEGIC_H75CT) also hooks in here: before hitting a two-hex unit it plays the luck animation and sound and writes the battle log;
---             the damage doubling is in damage/h75CitStrategic; this strike gets NO_LUCK so real luck is not rolled and nothing plays twice
---   miasma    Swamp Miasma (Citadel guardian): at the start of each round enemies within radius hexes get Swamp Venom, val air damage per round
---   wrath     Wrath of the Brood (Citadel guardian): +val Attack for each allied stack wiped out, at most +max
---   care      secret ability of Wind Dragon's Care (lizard line): with hero Knowledge >= need, +hp health and the heal goes to all allies (spells/h75CitAid)

local A = X.A
local D = ENUM.BonusDuration

local function wait(self) return "h75CitWait_" .. self.kind end
local ENDS = { shake = true, disperse = true, request = true, trample = true }

-- ---- Carapace, auras, reflection --------------------------------------------------------------

local SHELL = "h75CitShell"
local function shell(self, server, battle, unit)
	if not unit:isAlive() then return end
	local n = #X.S.adjacentUnits(battle, unit, function(o) return X.S.canHit(battle, unit, o) end)
	local v = math.min(self.max or 50, n * (self.val or 10))
	local now = 0
	pcall(function() now = unit:getBonusesValue({ type = "H75CIT_SHELL_H75CT" }) or 0 end)
	if now == v then return end
	X.drop(server, battle, unit, SHELL, { "GENERAL_DAMAGE_REDUCTION", "SPELL_DAMAGE_REDUCTION", "H75CIT_SHELL_H75CT" })
	if v > 0 then
		X.add(server, battle, unit, { type = "GENERAL_DAMAGE_REDUCTION", subtype = "damageTypeAll", val = v, hidden = true }, SHELL)
		X.add(server, battle, unit, { type = "SPELL_DAMAGE_REDUCTION", subtype = "spellSchool.any", val = v, hidden = true }, SHELL)
		X.add(server, battle, unit, { type = "H75CIT_SHELL_H75CT", val = v }, SHELL)
	end
end

local WARD = "h75CitWard"
local WARD_TYPES = { "GENERAL_DAMAGE_REDUCTION", "BATTLE_EVENT_TRIGGER", "H75CIT_WARD_H75CT" }
local function guards(battle, side)
	return battle:getUnitsIf(function(o)
		return o:isAlive() and not o:isGhost() and o:getSide() == side and A.markValue(o, "h75CitGuard") ~= nil
	end)
end

local function aura(self, server, battle, unit)
	if X.heroStat(unit, "defence", self.base or 0) < (self.need or 10) then return end
	local side, v = unit:getSide(), self.val or 5
	A.setMark(server, battle, unit, "h75CitGuard", 1)
	X.add(server, battle, unit, { type = "STACK_HEALTH", val = self.hp or 10, valueType = ENUM.BonusValueType.percentToBase, hidden = true }, "h75CitGuardHp")
	X.add(server, battle, unit, { type = "H75CIT_SECRET_H75CT", val = 1 }, "h75CitSecret")
	for _, u in ipairs(battle:getUnitsIf(function(o)
		return o:isAlive() and o:getSide() == side and not o:isTurret() and not X.has(o, "SIEGE_WEAPON")
			and o:unitID() ~= unit:unitID() and not X.has(o, "H75CIT_GUARDIAN_H75CT")
	end)) do
		X.drop(server, battle, u, WARD, WARD_TYPES)
		X.add(server, battle, u, { type = "GENERAL_DAMAGE_REDUCTION", subtype = "damageTypeAll", val = v, hidden = true }, WARD)
		X.add(server, battle, u, { type = "BATTLE_EVENT_TRIGGER", subtype = X.MOD .. ":h75CitWard", val = v, hidden = true, addInfo = { kind = "ward" } }, WARD)
		X.add(server, battle, u, { type = "H75CIT_WARD_H75CT", val = v }, WARD)
	end
	X.log(server, battle, 11, { X.name(unit) }, {})
	X.refresh(server, battle)
end

local REFLEX = "h75CitReflex"
local REFLEX_TYPES = { "GENERAL_DAMAGE_REDUCTION", "SPELL_DAMAGE_REDUCTION", "H75CIT_REFLEX_H75CT" }
local function reflex(self, server, battle, unit)
	X.drop(server, battle, unit, REFLEX, REFLEX_TYPES)
	if not X.roll(server, battle, unit, self.chance or 30) then return end
	local dur = D.nTurns + D.untilBeingAttacked + D.untilTakingIndirectDamage
	X.add(server, battle, unit, { type = "GENERAL_DAMAGE_REDUCTION", subtype = "damageTypeAll", val = 100, hidden = true }, REFLEX, 1, nil, dur)
	X.add(server, battle, unit, { type = "SPELL_DAMAGE_REDUCTION", subtype = "spellSchool.any", val = 100, hidden = true }, REFLEX, 1, nil, dur)
	X.add(server, battle, unit, { type = "H75CIT_REFLEX_H75CT", val = 1 }, REFLEX, 1, nil, dur)
	X.log(server, battle, 12, { X.name(unit) }, {})
	X.refresh(server, battle)
end

local function miasma(self, server, battle, unit)
	local any = false
	for _, t in ipairs(X.enemies(battle, unit, function(o) return A.unitDistance(unit, o) <= (self.radius or 2) and X.canBePoisoned(o) end)) do
		if X.poison(server, battle, unit, t, "swamp", { amount = self.val or 60 }) then any = true end
	end
	if any then X.refresh(server, battle) end
end

local WALLED = "H75CIT_WALLED_H75CT"
local function walled(server, battle, unit)
	if X.has(unit, WALLED) or not battle:hasFortifications() then return end
	X.add(server, battle, unit, { type = WALLED, val = 1, hidden = true }, "h75CitWalled")
end

-- ---- Battle start, round start ----------------------------------------------------------------

function Script:onBattleStart(server, battle, unit, other, payload)
	if not unit:isAlive() then return end
	local kind = self.kind
	if kind == "shell" then shell(self, server, battle, unit)
	elseif kind == "aura" then aura(self, server, battle, unit)
	elseif kind == "reflex" then reflex(self, server, battle, unit)
	elseif kind == "miasma" then miasma(self, server, battle, unit)
	elseif kind == "trample" then walled(server, battle, unit)
	elseif kind == "reptile" then
		local v, K = self.val or 10, "h75CitReptile"
		X.add(server, battle, unit, { type = "GENERAL_DAMAGE_REDUCTION", subtype = "damageTypeAll", val = v, hidden = true }, K, self.turns or 3)
		X.add(server, battle, unit, { type = "H75CIT_REPTILE_H75CT", val = v }, K, self.turns or 3)
	elseif kind == "care" then
		if X.heroStat(unit, "knowledge", 0) < (self.need or 10) then return end
		A.setMark(server, battle, unit, "h75CitCare", 1)
		X.add(server, battle, unit, { type = "STACK_HEALTH", val = self.hp or 7, hidden = true }, "h75CitCareHp")
		X.add(server, battle, unit, { type = "H75CIT_SECRET_H75CT", val = 1 }, "h75CitSecret")
		X.refresh(server, battle)
	elseif kind == "support" then
		local side, v = unit:getSide(), self.val or 10
		for _, m in ipairs(battle:getUnitsIf(function(o)
			return o:isAlive() and o:getSide() == side and X.has(o, "SIEGE_WEAPON")
		end)) do
			X.drop(server, battle, m, "h75CitSupport", { "GENERAL_DAMAGE_PREMY", "H75CIT_SUPPORT_H75CT" })
			X.add(server, battle, m, { type = "GENERAL_DAMAGE_PREMY", val = v, hidden = true }, "h75CitSupport")
			X.add(server, battle, m, { type = "H75CIT_SUPPORT_H75CT", val = v }, "h75CitSupport")
		end
	end
end

local function wrath(self, server, battle, unit)
	local side, n = unit:getSide(), 0
	battle:getUnitsIf(function(o)   -- the result has no corpses, so count them in the condition
		if o:getSide() == side and not o:isAlive() and X.realDeath(o) then n = n + 1 end
		return false
	end)
	local v = math.min(self.max or 20, n * (self.val or 4))
	if v <= (A.markValue(unit, "h75CitWrath") or 0) then return end
	A.setMark(server, battle, unit, "h75CitWrath", v)
	X.drop(server, battle, unit, "h75CitWrath", { "PRIMARY_SKILL", "H75CIT_WRATH_H75CT" })
	X.add(server, battle, unit, { type = "PRIMARY_SKILL", subtype = "primarySkill.attack", val = v, hidden = true }, "h75CitWrath")
	X.add(server, battle, unit, { type = "H75CIT_WRATH_H75CT", val = v }, "h75CitWrath")
	X.log(server, battle, 44, { X.name(unit) }, { v })
	X.animAll(server, battle, { unit }, "h75CitSurvivor")
	X.refresh(server, battle)
end

function Script:onRoundStart(server, battle, unit, other, payload)
	if not unit:isAlive() then return end
	if self.kind == "miasma" then miasma(self, server, battle, unit); return end
	if self.kind == "trample" then walled(server, battle, unit); return end
	if self.kind == "wrath" then wrath(self, server, battle, unit); return end
	if self.kind == "shell" then shell(self, server, battle, unit)
	elseif self.kind == "reflex" then reflex(self, server, battle, unit)
	elseif self.kind == "protect" then
		if A.markValue(unit, "h75CitProtected") ~= nil then return end
		A.setMark(server, battle, unit, "h75CitProtected", 1)
		local side, amount, list, total = unit:getSide(), (self.val or 36) * unit:getCount(), {}, 0
		for _, u in ipairs(battle:getUnitsIf(function(o)
			return o:isAlive() and not o:isGhost() and not o:isTurret() and o:getSide() == side and not X.has(o, "SIEGE_WEAPON")
				and o:getFirstHPleft() < o:getMaxHealth()
		end)) do
			local healed = server:healUnit(battle, u, amount, ENUM.HealLevel.heal, ENUM.HealPower.permanent)
			if (healed or 0) > 0 then table.insert(list, u); total = total + healed end
		end
		if #list > 0 then
			X.animAll(server, battle, list, "h75CitProtect")
			X.log(server, battle, 13, { X.name(unit) }, { total })
			X.refresh(server, battle)
		end
	end
end

-- ---- Defend, move, end of action ----------------------------------------------------------------

function Script:onDefend(server, battle, unit, other, payload)
	if self.kind ~= "carapace" then return end
	local v, K = self.val or 75, "h75CitCarapace"
	X.drop(server, battle, unit, K, { "GENERAL_DAMAGE_REDUCTION", "SPELL_DAMAGE_REDUCTION", "GENERAL_ATTACK_REDUCTION", "H75CIT_CARAPACE_H75CT" })
	X.add(server, battle, unit, { type = "GENERAL_DAMAGE_REDUCTION", subtype = "damageTypeAll", val = v, hidden = true }, K, nil, nil, D.stackGetsTurn)
	X.add(server, battle, unit, { type = "SPELL_DAMAGE_REDUCTION", subtype = "spellSchool.any", val = v, hidden = true }, K, nil, nil, D.stackGetsTurn)
	X.add(server, battle, unit, { type = "GENERAL_ATTACK_REDUCTION", val = v, hidden = true }, K, nil, nil, D.stackGetsTurn)
	X.add(server, battle, unit, { type = "H75CIT_CARAPACE_H75CT", val = v }, K, nil, nil, D.stackGetsTurn)
	X.anim(server, battle, unit, "h75CitCarapace")
	X.refresh(server, battle)
end

function Script:onWait(server, battle, unit, other, payload)
	if ENDS[self.kind] then X.waitHook(server, battle, unit, wait(self)) end
end
function Script:onUnitSpellcast(server, battle, unit, other, payload)
	if ENDS[self.kind] then X.castHook(server, battle, unit, wait(self)) end
end

function Script:onBeforeMove(server, battle, unit, other, payload)
	if self.kind == "trample" then A.setMark(server, battle, unit, "h75CitFrom", A.hexIndex(unit:getPosition()), 1) end
end

function Script:onAfterMove(server, battle, unit, other, payload)
	if not unit:isAlive() then return end
	if self.kind == "shake" then
		if A.markValue(unit, "h75CitShook") == nil then A.setMark(server, battle, unit, "h75CitMoved", 1, 1) end
	elseif self.kind == "trample" then
		-- Draw a straight line from start to end and record the enemies standing on it (including the rear hex of 2-hex units); resolved at the end of the action, never killing targets during the attack
		local from = A.markValue(unit, "h75CitFrom")
		A.clearMark(server, battle, unit, "h75CitFrom")
		local start = from and A.hexTable(battle)[from]
		if start == nil then return end
		local dest = unit:getPosition()
		local n, line = A.hexDistance(start, dest), {}
		for k = 1, n - 1 do
			local i = A.lineIndex(start, dest, k)
			if i then line[i] = true; line[i + (unit:getSide() == ENUM.BattleSide.attacker and -1 or 1)] = true end
		end
		for _, t in ipairs(X.enemies(battle, unit)) do
			local hs = t:getHexes()
			for j = 1, hs:size() do
				if line[A.hexIndex(hs:at(j))] then A.setMark(server, battle, t, "h75CitTrampled", unit:unitID() + 1, 1); break end
			end
		end
	end
end

local function nearest(battle, unit)
	local best, bd, bh = nil, 1000, 0
	for _, t in ipairs(X.enemies(battle, unit)) do
		local d, h = A.unitDistance(unit, t), t:getAvailableHealth()
		if d < bd or (d == bd and h > bh) then best, bd, bh = t, d, h end
	end
	return best
end

function Script:onActionFinished(server, battle, unit, other, payload)
	local kind = self.kind
	if kind == "shell" then shell(self, server, battle, unit); return end
	if kind == "trample" and unit:isAlive() then walled(server, battle, unit) end   -- summoned or cloned mid-battle
	if not ENDS[kind] or other == nil or other:unitID() ~= unit:unitID() then return end
	local n = unit:getCount()
	if kind == "trample" then   -- waiting after moving still counts as trampling; waits are not checked
		local id = unit:unitID() + 1
		local list = X.enemies(battle, unit, function(o) return A.markValue(o, "h75CitTrampled") == id end)
		if unit:isAlive() then X.animAll(server, battle, list, "h75CitTrample") end
		for _, t in ipairs(list) do
			A.clearMark(server, battle, t, "h75CitTrampled")
			if unit:isAlive() then X.strike(server, battle, t, server:rngInt(self.min or 30, self.max or 30) * n, "air", nil, 14) end
		end
		X.turnEnded(server, battle, unit, other, wait(self))
		X.refresh(server, battle)
		return
	end
	if not X.turnEnded(server, battle, unit, other, wait(self)) or not unit:isAlive() then return end
	if kind == "shake" then
		if A.markValue(unit, "h75CitMoved") == nil then return end
		A.clearMark(server, battle, unit, "h75CitMoved")
		A.setMark(server, battle, unit, "h75CitShook", 1, 1)
		local list = X.S.adjacentUnits(battle, unit, function(o) return X.S.canHit(battle, unit, o) end)
		if #list == 0 then return end
		X.anim(server, battle, unit, "h75CitShake")
		for _, t in ipairs(list) do X.strike(server, battle, t, server:rngInt(self.min or 2, self.max or 2) * n, "air", nil, 15) end
		X.refresh(server, battle)
	elseif kind == "disperse" then
		local list = X.S.adjacentUnits(battle, unit, function(o) return X.S.canHit(battle, unit, o) end)
		if #list == 0 then return end
		X.anim(server, battle, unit, "h75CitDisperse")
		for _, t in ipairs(list) do
			X.strike(server, battle, t, server:rngInt(self.min or 15, self.max or 18) * n, "air", nil, 16)
			if t:isAlive() then X.poison(server, battle, unit, t, "corrode", { val = self.val or 30 }) end
		end
		X.refresh(server, battle)
	elseif kind == "request" then
		if A.markValue(unit, "h75CitStruck") ~= nil then A.clearMark(server, battle, unit, "h75CitStruck"); return end
		if (unit:getBonusesValue({ type = "FORGETFULL" }) or 0) >= 100 then return end   -- expert Forgetfulness: cannot shoot
		local t = nearest(battle, unit)
		if t == nil then return end
		local dmg = A.attackDamage(server, unit, t, self.val or 50, true)
		if dmg <= 0 then return end
		local names = { X.name(unit), X.name(t) }
		local v, killed = A.hit(server, battle, t, dmg, server:describeChanges() and "h75/fx/h75CitRequestShot" or nil)
		X.log(server, battle, 17, names, { v })
		if (killed or 0) > 0 then A.perish(server, battle, t, killed) end
		X.refresh(server, battle)
	end
end

-- ---- Attack, being hit, death -----------------------------------------------------------------

local SURE = "h75CitSureLuck"
function Script:onBeforeAttack(server, battle, unit, other, payload)
	if self.kind ~= "reptile" or not X.has(unit, "H75CIT_STRATEGIC_H75CT") then return end
	X.drop(server, battle, unit, SURE, { "NO_LUCK" })
	if other == nil or not unit:isAlive() or not other:getCreature():isDoubleWide() then return end
	X.add(server, battle, unit, { type = "NO_LUCK", val = 0, hidden = true }, SURE, 1)
	if server:describeChanges() then server:showBattleAnimation(battle, { { unit = unit } }, "C09SPA0", "GOODLUCK", 1.0, true) end
	X.log(server, battle, 45, { X.name(unit) }, {})
end

function Script:onAfterAttack(server, battle, unit, other, payload)
	if self.kind == "reptile" then X.drop(server, battle, unit, SURE, { "NO_LUCK" }); return end
	if self.kind == "request" and not payload.isCounter then A.setMark(server, battle, unit, "h75CitStruck", 1, 1) end
end

function Script:onBeforeAttacked(server, battle, unit, other, payload)
	if self.kind == "shell" then shell(self, server, battle, unit) end
end

function Script:onAfterAttacked(server, battle, unit, other, payload)
	if self.kind ~= "ward" then return end
	local entry = self:ownEntry(unit, payload)
	local v = self.val or 5
	local amount = math.floor((entry and entry.damage or 0) * v / (100 - v))
	if amount <= 0 then return end
	local best = nil
	for _, g in ipairs(guards(battle, unit:getSide())) do
		if best == nil or g:getAvailableHealth() > best:getAvailableHealth() then best = g end
	end
	if best == nil or not A.damageable(best) then return end
	local name = X.name(best)
	local dealt, killed = server:damageUnit(battle, best, amount)
	X.log(server, battle, 18, { name }, { dealt })
	if (killed or 0) > 0 then A.perish(server, battle, best, killed) end
end

function Script:onSpellHit(server, battle, unit, other, payload)
	if self.kind ~= "reflex" or payload.spell == nil then return end
	local ok, neg = pcall(function() return payload.spell:isNegative() end)
	if ok and neg then X.drop(server, battle, unit, REFLEX, REFLEX_TYPES) end
end

function Script:onDeath(server, battle, unit, other, payload)
	if self.kind ~= "aura" or A.markValue(unit, "h75CitGuard") == nil then return end
	local side = unit:getSide()
	if #guards(battle, side) > 0 then return end
	for _, u in ipairs(battle:getUnitsIf(function(o) return o:getSide() == side and X.has(o, "H75CIT_WARD_H75CT") end)) do
		X.drop(server, battle, u, WARD, WARD_TYPES)
	end
	X.refresh(server, battle)
end

return Script
