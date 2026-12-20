local Base = require("battleEvent/battleEvent")
local X = require("h75-citadel:combat/h75CitLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII 7.5 Citadel: faction skills and hero specialties (hero BATTLE_EVENT_TRIGGER, one copy runs on every stack of the army), addInfo.kind selects one:
---   molt      Molt (7.5 Reptilian Molt): at the start of rounds 2, 3 and 4 regains H75CIT_MOLTPCT_H75CT% of the previous round's losses (can resurrect; living units only).
---             vigor Renewed Strength: for the first vigor rounds 1-hex stacks get +1 base damage, +2 after acting again (high morale) until the end of the next round; luck Fleeting Luck: +luck Luck in the first round;
---             ouro Ouroboros: after the molt, when the stack acts again in the same round it regains ouro% of this battle's losses (specialty H75CIT_OURO_H75CT adds val%);
---             specialty H75CIT_SOLID_H75CT (Solid Molt): +val Attack and Defense while molting
---             grail H75CIT_MOLTTURNS_H75CT: the molt lasts val more rounds
---   moltbase  grail "Eternal Fire of Arkath": when the hero lacks the molt skill, Citadel stacks molt at H75CIT_MOLTBASE_H75CT% (no effect with the skill, so it is not counted twice)
---   venom     Swamp Venom: skin Poisonous Skin (poisons the attacker the first time it is hit in melee each battle); shooter Venomous Missiles (chance for shooters and war machines);
---             all Swamp Creature (chance for the whole army to attack); need Master of Poisons (from this hero level, at the start of each round every enemy with Swamp Venom gives this stack +1 Attack, at most +max)
---             damage = (5 + 3 x hero level H75CIT_LEVEL_H75CT) x (100 + H75CIT_VENOMPCT_H75CT)%
---   glory     Warrior Glory: after a melee attack, val% chance each for the whole army to get +1 Attack and +1 Defense (whole battle, at most +max each)
---   brazier   Brazier: at battle start all enemies take 10 + 5 x hero level (H75CIT_BRAZIER_H75CT) fire damage, once per battle
---   survivor  Survivalist: when an allied stack is wiped out, the other allies get +val% health until the end of the next round (not stacking)
---   fanatic   Fanatic: after a ranged hit, dispels one random positive spell on the target (checked like Dispel)

local A = X.A
local PCT = ENUM.BonusValueType.percentToAll

local function bv(u, t) return u:getBonusesValue({ type = t }) or 0 end
local function machine(u) return X.has(u, "SIEGE_WEAPON") end

--- Stacks of own side (not arrow towers or war machines)
local function friends(battle, unit)
	local side = unit:getSide()
	return battle:getUnitsIf(function(o)
		return o:isAlive() and not o:isGhost() and not o:isTurret() and o:getSide() == side and not machine(o)
	end)
end

-- ---- Molt -------------------------------------------------------------------------------------

local HP, TOP, ROUND, ACTED, WAIT = "h75CitMoltHp", "h75CitMoltTop", "h75CitMoltRound", "h75CitActed", "h75CitMoltWait"

local function canMolt(u)
	if not u:isAlive() or u:isGhost() or u:isTurret() or u:isClone() or not X.living(u) then return false end
	local ok, s = pcall(function() return u:copy():isSummoned() end)
	return not (ok and s)
end

local function heal(server, battle, unit, lost, pct, logN)
	local amount = math.floor(lost * pct / 100)
	if amount <= 0 then return false end
	local healed = server:healUnit(battle, unit, amount, X.healLevel(unit), ENUM.HealPower.permanent)
	if (healed or 0) <= 0 then return false end
	X.log(server, battle, logN or 25, { X.name(unit) }, { healed })
	return true
end

--- How many rounds the molt lasts (grail adds 2) and the restored share (without the skill only the base the grail gives Citadel stacks)
local function moltTurns(unit) return 3 + bv(unit, "H75CIT_MOLTTURNS_H75CT") end
local function moltPct(unit) return math.max(bv(unit, "H75CIT_MOLTPCT_H75CT"), bv(unit, "H75CIT_MOLTBASE_H75CT")) end
local function learned(unit) return bv(unit, "H75CIT_MOLTPCT_H75CT") > 0 end

local function moltStart(self, server, battle, unit)
	if not canMolt(unit) then return end
	local turns = moltTurns(unit)
	local src = X.src(unit)
	A.setMark(server, battle, unit, HP, unit:getAvailableHealth())
	A.setMark(server, battle, unit, TOP, unit:getAvailableHealth())
	A.setMark(server, battle, unit, ROUND, 1)
	-- Status icon description by skill level: not learned 0, basic 1, advanced (Fleeting Luck) 2, expert (Ouroboros) 3
	local level = self.kind ~= "molt" and 0 or (self.ouro or 0) > 0 and 3 or (self.luck or 0) > 0 and 2 or 1
	X.add(server, battle, unit, { type = "H75CIT_MOLT_H75CT", val = moltPct(unit) }, "h75CitMolt", turns, src, nil, level)
	if X.once(server, battle, unit, "h75CitMoltSaid") then X.log(server, battle, 33, { X.name(unit) }, { turns, moltPct(unit) }) end
	if (self.vigor or 0) > 0 and not unit:getCreature():isDoubleWide() then
		X.add(server, battle, unit, { type = "CREATURE_DAMAGE", subtype = "creatureDamageBoth", val = 1, hidden = true }, "h75CitVigor", self.vigor, src)
	end
	if (self.luck or 0) > 0 then
		X.add(server, battle, unit, { type = "LUCK", val = self.luck, hidden = true }, "h75CitLuck", 1, src)
	end
	local solid = bv(unit, "H75CIT_SOLID_H75CT")
	if solid > 0 then
		X.add(server, battle, unit, { type = "PRIMARY_SKILL", subtype = "primarySkill.attack", val = solid, hidden = true }, "h75CitSolidA", turns, src)
		X.add(server, battle, unit, { type = "PRIMARY_SKILL", subtype = "primarySkill.defence", val = solid, hidden = true }, "h75CitSolidD", turns, src)
	end
	X.refresh(server, battle)
end

local function moltOne(server, battle, unit)
	local n = A.markValue(unit, ROUND)
	A.setMark(server, battle, unit, ROUND, n + 1)
	if n > moltTurns(unit) then return false end
	local lost = (A.markValue(unit, HP) or 0) - unit:getAvailableHealth()
	local any = lost > 0 and heal(server, battle, unit, lost, moltPct(unit))
	A.setMark(server, battle, unit, HP, unit:getAvailableHealth())
	return any
end

--- The first own stack to fire resolves it for the whole army; the animation is played once for all healed stacks (one by one would queue for seven or eight seconds)
local function moltRound(self, server, battle, unit)
	local side, list = unit:getSide(), {}
	for _, u in ipairs(battle:getUnitsIf(function(o)   -- processed stacks carry the mark; war machines also trigger but have no mark, so check here
		return o:isAlive() and o:getSide() == side and A.markValue(o, ROUND) ~= nil and A.markValue(o, "h75CitMoltDone") == nil
	end)) do
		A.setMark(server, battle, u, "h75CitMoltDone", 1, 1)
		if moltOne(server, battle, u) then table.insert(list, u) end
	end
	if #list > 0 then
		X.animAll(server, battle, list, "h75CitMolt")
		X.refresh(server, battle)
	end
end

--- Second end of action in the same round = high morale (or another extra action)
local function moltAgain(self, server, battle, unit)
	local n = A.markValue(unit, ROUND)
	if n == nil or not unit:isAlive() then return end
	if A.markValue(unit, ACTED) == nil then A.setMark(server, battle, unit, ACTED, 1, 1); return end
	local any = false
	if (self.vigor or 0) > 0 and not unit:getCreature():isDoubleWide() then
		X.drop(server, battle, unit, "h75CitVigor2", { "CREATURE_DAMAGE" })
		X.add(server, battle, unit, { type = "CREATURE_DAMAGE", subtype = "creatureDamageBoth", val = 2, hidden = true }, "h75CitVigor2", 2)
		X.log(server, battle, 40, { X.name(unit) }, { 2 })
		any = true
	end
	if (self.ouro or 0) > 0 and n > moltTurns(unit) then
		local lost = (A.markValue(unit, TOP) or 0) - unit:getAvailableHealth()
		if lost > 0 and heal(server, battle, unit, lost, self.ouro * (100 + bv(unit, "H75CIT_OURO_H75CT")) / 100, 39) then
			X.anim(server, battle, unit, "h75CitMolt")
			any = true
		end
	end
	if any then X.refresh(server, battle) end
end

-- ---- Swamp Venom ------------------------------------------------------------------------------

local function inject(server, battle, unit, t)
	local amount = math.floor((5 + 3 * math.max(1, bv(unit, "H75CIT_LEVEL_H75CT"))) * (100 + bv(unit, "H75CIT_VENOMPCT_H75CT")) / 100)
	return X.poison(server, battle, unit, t, "swamp", { amount = amount })
end

local function venomMaster(self, server, battle, unit)
	if (self.need or 0) <= 0 or bv(unit, "H75CIT_LEVEL_H75CT") < self.need or machine(unit) or unit:isTurret() then return end
	X.drop(server, battle, unit, "h75CitMaster", { "PRIMARY_SKILL", "H75CIT_MASTER_H75CT" })
	local n = math.min(self.max or 5, #X.enemies(battle, unit, function(o) return X.left(o, "swamp") > 0 end))
	if n <= 0 then return end
	X.add(server, battle, unit, { type = "PRIMARY_SKILL", subtype = "primarySkill.attack", val = n, hidden = true }, "h75CitMaster", 1)
	X.add(server, battle, unit, { type = "H75CIT_MASTER_H75CT", val = n }, "h75CitMaster", 1)
	if X.once(server, battle, unit, "h75CitMasterSaid", 1) then X.log(server, battle, 36, {}, { n }) end
	X.refresh(server, battle)
end

-- ---- Specialties -------------------------------------------------------------------------------

local GLORY = { { "primarySkill.attack", "h75CitGloryA" }, { "primarySkill.defence", "h75CitGloryD" } }
local function glory(self, server, battle, unit)
	local any = false
	for _, g in ipairs(GLORY) do
		local now = A.markValue(unit, g[2]) or 0
		if now < (self.max or 5) and X.roll(server, battle, unit, self.val or 30) then
			for _, u in ipairs(friends(battle, unit)) do
				X.drop(server, battle, u, g[2] .. "Up", { "PRIMARY_SKILL" })
				X.add(server, battle, u, { type = "PRIMARY_SKILL", subtype = g[1], val = now + 1, hidden = true }, g[2] .. "Up")
				A.setMark(server, battle, u, g[2], now + 1)
			end
			any = true
		end
	end
	if not any then return end
	for _, u in ipairs(friends(battle, unit)) do
		X.drop(server, battle, u, "h75CitGlory", { "H75CIT_GLORY_H75CT" })
		X.add(server, battle, u, { type = "H75CIT_GLORY_H75CT", val = (A.markValue(u, GLORY[1][2]) or 0) + (A.markValue(u, GLORY[2][2]) or 0) }, "h75CitGlory")
	end
	X.log(server, battle, 28, {}, { A.markValue(unit, GLORY[1][2]) or 0, A.markValue(unit, GLORY[2][2]) or 0 })
	X.animAll(server, battle, friends(battle, unit), "h75CitGlory")
	X.refresh(server, battle)
end

local function brazier(self, server, battle, unit)
	if unit:isTurret() or A.markValue(unit, "h75CitBrazier") ~= nil then return end
	local side = unit:getSide()
	for _, o in ipairs(battle:getUnitsIf(function(o) return o:getSide() == side end)) do A.setMark(server, battle, o, "h75CitBrazier", 1) end
	local dmg = 10 + 5 * math.max(1, bv(unit, "H75CIT_BRAZIER_H75CT"))
	local foes = X.enemies(battle, unit, function(o) return not machine(o) end)
	X.animAll(server, battle, foes, "h75CitBrazier")
	for _, t in ipairs(foes) do X.strike(server, battle, t, dmg, "fire", nil, 29) end
	X.refresh(server, battle)
end

local function survivor(self, server, battle, unit)
	if not X.realDeath(unit) then return end
	local v, list = self.val or 15, friends(battle, unit)
	if #list == 0 then return end
	X.log(server, battle, 37, { X.name(unit) }, { v })
	X.animAll(server, battle, list, "h75CitSurvivor")
	for _, u in ipairs(list) do
		X.drop(server, battle, u, "h75CitSurvivor", { "STACK_HEALTH", "H75CIT_SURVIVOR_H75CT" })
		X.add(server, battle, u, { type = "STACK_HEALTH", val = v, valueType = PCT, hidden = true }, "h75CitSurvivor", 2)
		X.add(server, battle, u, { type = "H75CIT_SURVIVOR_H75CT", val = v }, "h75CitSurvivor", 2)
	end
	X.refresh(server, battle)
end

local function fanatic(self, server, battle, unit, payload)
	if not payload.ranged or payload.isCounter or not unit:isAlive() then return end
	local any = false
	for _, t in ipairs(X.hitTargets(battle, unit, payload)) do
		local seen, order = {}, {}
		local list = t:getBonuses({ sourceType = ENUM.BonusSource.spellEffect })
		for i = 1, list:size() do
			local id = list:getBonus(i):getSourceID()
			local spell = LIBRARY:getSpellByName(id)
			if spell and not seen[id] and not spell:isPersistent() and not spell:isAdventure() and spell:isPositive() then
				seen[id] = true
				table.insert(order, id)
			end
		end
		if #order > 0 then
			local pick = order[server:rngInt(1, #order)]
			server:removeUnitBonuses(battle, t, list:filter(function(b) return b:getSourceID() == pick end))
			X.log(server, battle, 38, { X.name(unit), X.name(t), LIBRARY:getSpellByName(pick):getNameTextID() }, {})
			if server:describeChanges() then server:showBattleAnimation(battle, { { unit = t } }, "C05SPW", "DISPELL", 0.5, true) end
			any = true
		end
	end
	if any then X.refresh(server, battle) end
end

-- ---- Events ------------------------------------------------------------------------------------

function Script:onBattleStart(server, battle, unit, other, payload)
	if not unit:isAlive() then return end
	if self.kind == "molt" or (self.kind == "moltbase" and not learned(unit)) then moltStart(self, server, battle, unit)
	elseif self.kind == "brazier" then brazier(self, server, battle, unit) end
end

function Script:onRoundStart(server, battle, unit, other, payload)
	if not unit:isAlive() then return end
	if self.kind == "molt" or (self.kind == "moltbase" and not learned(unit)) then moltRound(self, server, battle, unit)
	elseif self.kind == "venom" then venomMaster(self, server, battle, unit) end
end

function Script:onWait(server, battle, unit, other, payload)
	if self.kind == "molt" then X.waitHook(server, battle, unit, WAIT) end
end
function Script:onUnitSpellcast(server, battle, unit, other, payload)
	if self.kind == "molt" then X.castHook(server, battle, unit, WAIT) end
end

function Script:onActionFinished(server, battle, unit, other, payload)
	if self.kind ~= "molt" or other == nil or other:unitID() ~= unit:unitID() then return end
	if X.turnEnded(server, battle, unit, other, WAIT) then moltAgain(self, server, battle, unit) end
end

function Script:onAfterAttack(server, battle, unit, other, payload)
	if self.kind == "fanatic" then fanatic(self, server, battle, unit, payload); return end
	if not unit:isAlive() then return end
	if self.kind == "glory" then
		if not payload.ranged and not payload.isCounter and not machine(unit) and #X.hitTargets(battle, unit, payload) > 0 then glory(self, server, battle, unit) end
	elseif self.kind == "venom" then
		local pct = self.all or 0
		if (self.shooter or 0) > pct and (machine(unit) or (payload.ranged and X.has(unit, "SHOOTER"))) then pct = self.shooter end
		if pct <= 0 then return end
		local any = false
		for _, t in ipairs(X.hitTargets(battle, unit, payload)) do
			if X.poisonable(battle, unit, t) and X.roll(server, battle, unit, pct) and inject(server, battle, unit, t) then any = true end
		end
		if any then X.refresh(server, battle) end
	end
end

function Script:onAfterAttacked(server, battle, unit, other, payload)
	if self.kind ~= "venom" or (self.skin or 0) <= 0 or payload.ranged or not unit:isAlive() or other == nil or not other:isAlive() then return end
	if machine(unit) or unit:isTurret() or A.markValue(unit, "h75CitSkin") ~= nil or self:ownEntry(unit, payload) == nil then return end
	A.setMark(server, battle, unit, "h75CitSkin", 1)
	if inject(server, battle, unit, other) then X.refresh(server, battle) end
end

function Script:onDeath(server, battle, unit, other, payload)
	if self.kind == "survivor" then survivor(self, server, battle, unit) end
end

return Script
