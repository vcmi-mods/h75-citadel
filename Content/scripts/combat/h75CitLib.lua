--- Small helpers shared by the Heroes VII 7.5 Citadel (h75-citadel) battle scripts. Only loaded with require("h75-citadel:combat/h75CitLib"), not registered as a script.
--- Built on the bundled h7AttackLib / h7StatusLib (hexes, damage, chances, marks, states lasting until the end of the next action).
---
---   X.A / X.S                      h7AttackLib / h7StatusLib
---   X.isCit(u)                     Citadel unit (hidden bonus H75_CIT_H75CT)
---   X.poisonable(src, t)           can be poisoned: hostile, living (not undead, constructs, mechanical, war machines), not a reptile, no full negative-effect or poison immunity
---   X.poison(server, battle, src, t, kind, opt)   applies one poison (table X.POISON), opt = { val, turns, amount }; returns whether it took hold
---   X.poisons(t)                   number of poisons on t
---   X.tickPoisons(server, battle, t)              round start: damage, heal the hydras, one round less (called by combat/h75CitTick)
---   X.spread(server, battle, t)    Volatile Poison spreads to adjacent allies at the end of the poisoned stack's action (not to those already poisoned; rounds left are copied)
---   X.ensureTracker(server, battle, unit)         attaches h75CitTick to the whole battlefield once
---   X.roll / X.healLevel / X.realDeath / X.heroStat / X.negImmune / X.schoolDamage / X.resists / X.magicHit   same as the Xel h75XelLib
---   X.waitHook / X.castHook / X.turnEnded         "end of own action" (waiting and free casts do not count); key is per script
---   X.log(server, battle, n, strings, numbers)    battle log (texts in the valueDescriptions of H75CIT_LOG_H75CT)
---   X.mark / X.unmark(server, battle, unit, shown bonus, rounds, level)  status icon: adds an empty bonus whose source is a "marker spell" (table X.ST),
---                                                  only show the icon and rounds left; X.add and X.drop add them automatically for shown bonuses in the table
---   X.once(server, battle, unit, key)             true for the first triggering stack of the side, false for the rest (reported once per army)

local A = require("h75-citadel:cith7/h7AttackLib")
local S = require("h75-citadel:cith7/h7StatusLib")
local X = { A = A, S = S }

X.MOD, X.CIT, X.LOG = "h75-citadel", "H75_CIT_H75CT", "H75CIT_LOG_H75CT"
X.TRACKER = "h75CitTick"

local function has(u, t, sub)
	local ok, r = pcall(function()
		if sub then return u:hasBonuses({ type = t, subtype = sub }) end
		return u:hasBonuses({ type = t })
	end)
	return ok and r == true
end
X.has = has

function X.isCit(u) return u ~= nil and has(u, X.CIT) end
function X.living(u)
	return not has(u, "NON_LIVING") and not has(u, "UNDEAD") and not has(u, "SIEGE_WEAPON")
		and not has(u, "MECHANICAL") and not has(u, "GARGOYLE")
end
function X.src(u) return u:getCreature():getJsonKey() end
function X.name(u) return u:getCreature():getNameTextID(math.max(1, u:getCount())) end

function X.log(server, battle, n, strings, numbers)
	server:appendLog(battle, {
		append = { "core.bonus." .. X.LOG .. ".description." .. n },
		replaceStrings = strings or {},
		replaceNumbers = numbers or {}
	})
end

--- Ability effect (not played during AI simulation)
function X.anim(server, battle, unit, name)
	if not server:describeChanges() then return end
	server:showBattleAnimation(battle, { { unit = unit } }, "h75/fx/" .. name, "", 1.0, true)
end

--- Play for all targets at once: stacks at the same moment must not be played one by one, the client would queue them one after another
function X.animAll(server, battle, list, name)
	if #list == 0 or not server:describeChanges() then return end
	local fx = {}
	for _, u in ipairs(list) do table.insert(fx, { unit = u }) end
	server:showBattleAnimation(battle, fx, "h75/fx/" .. name, "", 1.0, true)
end

function X.refresh(server, battle)
	if server:describeChanges() then server:refreshBattleUnits(battle) end
end

-- ---- Chances, healing, hero stats --------------------------------------------------------------

--- Chance abilities: raised by Fortune-telling (CHANGECHANCE_BOOST) before rolling
function X.roll(server, battle, unit, pct)
	local b = A.boost(unit)
	if b > 0 then pct = math.floor(pct * (100 + b) / 100) end
	return A.roll(server, battle, unit, pct)
end

--- With the Ring of Oblivion on the battlefield, resurrection becomes healing only
function X.healLevel(unit)
	if has(unit, "HOTA_RING_OF_OBLIVION") then return ENUM.HealLevel.heal end
	return ENUM.HealLevel.resurrect
end

--- Real death of a normal stack (not ghosts, clones, summons or war machines)
function X.realDeath(unit)
	if unit == nil or unit:isAlive() then return false end
	local ok, g = pcall(function() return unit:isGhost() end)
	if ok and g then return false end
	if unit:isClone() or has(unit, "SIEGE_WEAPON") then return false end
	local ok2, s = pcall(function() return unit:copy():isSummoned() end)
	if ok2 and s then return false end
	return true
end

--- Primary stat of the owning hero = total on the stack minus the creature's own base
function X.heroStat(unit, skill, base)
	local ok, v = pcall(function()
		return unit:getBonusesValue({ type = "PRIMARY_SKILL", subtype = "primarySkill." .. skill })
	end)
	if not ok or type(v) ~= "number" then return 0 end
	return math.max(0, v - (base or 0))
end

-- ---- Spell-like damage ------------------------------------------------------------------------

function X.negImmune(u)
	return has(u, "NEGATIVE_EFFECTS_IMMUNITY", "any") or has(u, "NEGATIVE_EFFECTS_IMMUNITY", "spellSchool.any")
end

local SUB = { fire = "spellSchool.fire", water = "spellSchool.water", air = "spellSchool.air", earth = "spellSchool.earth" }
--- School reduction: 0 when immune to the school, then SPELL_DAMAGE_REDUCTION for that school and for all magic
function X.schoolDamage(t, amount, school)
	if SUB[school] == nil then return A.schoolDamage(t, amount, school) end
	if amount <= 0 or t:isInvincible() or X.negImmune(t) then return 0 end
	for _, id in ipairs({ school, SUB[school] }) do
		if has(t, "SPELL_SCHOOL_IMMUNITY", id) or has(t, "NEGATIVE_EFFECTS_IMMUNITY", id) then return 0 end
	end
	local own, any = 0, 0
	pcall(function() own = t:getBonusesValue({ type = "SPELL_DAMAGE_REDUCTION", subtype = SUB[school] }) or 0 end)
	pcall(function() any = t:getBonusesValue({ type = "SPELL_DAMAGE_REDUCTION", subtype = "spellSchool.any" }) or 0 end)
	local v = amount * (100 - math.min(100, own)) / 100 * (100 - math.min(100, any)) / 100
	return math.max(0, math.floor(v))
end

--- Level immunity (ability damage counts as level 3) and magic resistance (chance cancels the whole hit)
function X.resists(server, t, level)
	local lv, mr = 0, 0
	pcall(function() lv = t:getBonusesValue({ type = "LEVEL_SPELL_IMMUNITY" }) or 0 end)
	if lv >= (level or 3) then return true end
	pcall(function() mr = t:getBonusesValue({ type = "MAGIC_RESISTANCE" }) or 0 end)
	return mr > 0 and server:rngInt(1, 100) <= mr
end

function X.magicHit(server, battle, t, amount, school, anim)
	if X.resists(server, t) then return 0, 0 end
	local v = X.schoolDamage(t, amount, school)
	if v <= 0 then return 0, 0 end
	return A.hit(server, battle, t, v, server:describeChanges() and anim and ("h75/fx/" .. anim) or nil)
end

--- One spell-like damage: write the log first (logN arguments are {target name}, {damage}), then resolve deaths. Returns the damage actually dealt
function X.strike(server, battle, t, amount, school, anim, logN)
	local name = X.name(t)
	local v, killed = X.magicHit(server, battle, t, amount, school, anim)
	if (v or 0) > 0 then
		if logN then X.log(server, battle, logN, { name }, { v }) end
		if (killed or 0) > 0 then A.perish(server, battle, t, killed) end
	end
	return v or 0
end

--- Immune to this spell itself (SPELL_IMMUNITY naming it)
function X.immuneTo(u, mechanics)
	local ok, key = pcall(function() return mechanics:getSpell():getJsonKey() end)
	return ok and key ~= nil and S.spellImmune(u, key)
end

--- An error in the hover estimate must not break the interface; treat it as no estimate
function X.preview(f)
	return function(self, mechanics, spellTarget)
		local ok, r = pcall(f, self, mechanics, spellTarget)
		return ok and r or { hpDelta = 0, unitsDelta = 0 }
	end
end

function X.enemies(battle, unit, pred)
	return battle:getUnitsIf(function(o) return S.canHit(battle, unit, o) and (pred == nil or pred(o)) end)
end

--- Enemies hit by this attack (not self, not unhurt ones)
function X.hitTargets(battle, unit, payload)
	local out = {}
	for _, e in ipairs(payload.targets or {}) do
		if e.unit ~= nil and e.unit:unitID() ~= unit:unitID() and (e.damage or 0) > 0
			and e.unit:isAlive() and battle:isHostile(unit, e.unit) then table.insert(out, e.unit) end
	end
	return out
end

-- ---- End of action ------------------------------------------------------------------------------

function X.waitHook(server, battle, unit, key) A.setMark(server, battle, unit, key, 1, 1) end
function X.castHook(server, battle, unit, key) A.noteNoSkipCast(server, battle, unit, key) end
function X.turnEnded(server, battle, unit, other, key) return A.ownTurnEnded(server, battle, unit, other, key) end

-- ---- Status icons -----------------------------------------------------------------------------
--- Shown bonus -> marker spell (config/h75citadel/spells.json, only description and iconEffect, persistent: cannot be dispelled, so the icon never disappears while the effect stays)
X.ST = {
	H75CIT_MOLT_H75CT = "h75CitStMolt", H75CIT_SWAMP_H75CT = "h75CitStSwamp", H75CIT_MASTER_H75CT = "h75CitStMaster",
	H75CIT_GLORY_H75CT = "h75CitStGlory", H75CIT_SURVIVOR_H75CT = "h75CitStSurvivor", H75CIT_FIERCED_H75CT = "h75CitStFierce",
	H75CIT_TOTEM_H75CT = "h75CitStTotem", H75CIT_JUNGLE_H75CT = "h75CitStJungle", H75CIT_REBIRTH_H75CT = "h75CitStRebirth",
	H75CIT_RENEW_H75CT = "h75CitStRenew", H75CIT_STATIC_H75CT = "h75CitStStatic", H75CIT_WEAKEN_H75CT = "h75CitStWeaken",
	H75CIT_BRITTLE_H75CT = "h75CitStBrittle", H75CIT_FEAR_H75CT = "h75CitStFear", H75CIT_CORRODE_H75CT = "h75CitStCorrode",
	H75CIT_WRATH_H75CT = "h75CitStWrath", H75CIT_VOLATILE_H75CT = "h75CitStVolatile", H75CIT_REVITAL_H75CT = "h75CitStRevital",
}
local STM = "H75CIT_STATUS_H75CT"

function X.unmark(server, battle, unit, show)
	local id = X.ST[show]
	if id and server:describeChanges() then A.removeByStacking(server, battle, unit, STM, id) end
end

--- turns = nil: whole battle (status bar shows 99)
function X.mark(server, battle, unit, show, turns, level)
	local id = X.ST[show]
	if id == nil or not server:describeChanges() then return end   -- no icons needed during AI simulation
	A.removeByStacking(server, battle, unit, STM, id)
	server:addUnitBonus(battle, unit, { type = STM, val = 0, hidden = true, stacking = id, duration = ENUM.BonusDuration.nTurns, turns = turns or 99,
		sourceType = ENUM.BonusSource.spellEffect, sourceID = X.MOD .. ":" .. id, sourceSecondaryID = level or 1 }, false)
end

function X.once(server, battle, unit, key, turns)
	if A.markValue(unit, key) ~= nil then return false end
	local side = unit:getSide()
	for _, o in ipairs(battle:getUnitsIf(function(o) return o:isAlive() and o:getSide() == side end)) do A.setMark(server, battle, o, key, 1, turns) end
	return true
end

-- ---- Bonuses -----------------------------------------------------------------------------------

--- turns = nil: whole battle. duration can be given separately (sum of ENUM.BonusDuration)
function X.add(server, battle, unit, d, key, turns, srcKey, duration, level)
	d.stacking = key
	d.sourceType = ENUM.BonusSource.other
	d.sourceID = srcKey or X.src(unit)
	if duration then d.duration = duration; d.turns = turns or 0
	elseif turns then d.duration = ENUM.BonusDuration.nTurns; d.turns = turns
	else d.duration = ENUM.BonusDuration.oneBattle end
	server:addUnitBonus(battle, unit, d, false)
	if X.ST[d.type] then X.mark(server, battle, unit, d.type, turns, level) end
end

function X.drop(server, battle, unit, key, types)
	for _, t in ipairs(types) do
		A.removeByStacking(server, battle, unit, t, key)
		X.unmark(server, battle, unit, t)
	end
end

-- ---- Poisons -----------------------------------------------------------------------------------
--- the value of show = rounds left (minus 1 at each round start); dot = true ones are resolved at round start, get 1 extra engine round and are removed by tickPoisons.
--- effects(val): the actual effect (hidden bonuses), same stacking group as show; a repeated poisoning refreshes it (values given by the applier)

local PCT = ENUM.BonusValueType.percentToAll
X.POISON = {
	static  = { show = "H75CIT_STATIC_H75CT", key = "h75CitStatic", turns = 2, val = 2, log = 1, types = { "STACKS_SPEED" },
		effects = function(v) return { { type = "STACKS_SPEED", val = -v } } end },
	weaken  = { show = "H75CIT_WEAKEN_H75CT", key = "h75CitWeaken", turns = 4, val = 30, log = 2, types = { "GENERAL_ATTACK_REDUCTION" },
		effects = function(v) return { { type = "GENERAL_ATTACK_REDUCTION", val = v } } end },
	brittle = { show = "H75CIT_BRITTLE_H75CT", key = "h75CitBrittle", share = "kadPoisonHealth", turns = 4, val = 30, log = 3, types = { "STACK_HEALTH" },
		effects = function(v) return { { type = "STACK_HEALTH", val = -v, valueType = PCT } } end },
	fear    = { show = "H75CIT_FEAR_H75CT", key = "h75CitFear", turns = 3, val = 1, log = 4, types = { "MORALE" },
		effects = function(v) return { { type = "MORALE", val = -v } } end },
	corrode = { show = "H75CIT_CORRODE_H75CT", key = "h75CitCorrode", turns = 2, val = 30, log = 5, types = { "PRIMARY_SKILL" },
		effects = function(v) return {
			{ type = "PRIMARY_SKILL", subtype = "primarySkill.attack", val = -v, valueType = PCT },
			{ type = "PRIMARY_SKILL", subtype = "primarySkill.defence", val = -v, valueType = PCT } } end },
	volatile = { show = "H75CIT_VOLATILE_H75CT", key = "h75CitVolatile", turns = 2, log = 6, dot = true, school = "earth", hitLog = 8 },
	revital  = { show = "H75CIT_REVITAL_H75CT", key = "h75CitRevital", turns = 2, log = 7, dot = true },
	-- Faction skill "Swamp Venom" (venom in combat/h75CitHero): air damage at the start of each round
	swamp    = { show = "H75CIT_SWAMP_H75CT", key = "h75CitSwamp", turns = 2, log = 26, dot = true, school = "air", hitLog = 27 },
}
X.POISON_ORDER = { "volatile", "swamp", "revital", "static", "weaken", "brittle", "fear", "corrode" }

function X.left(t, kind)
	local P, v = X.POISON[kind], 0
	pcall(function() v = t:getBonusesValue({ type = P.show }) or 0 end)
	return v
end

function X.poisons(t)
	local n = 0
	for _, k in ipairs(X.POISON_ORDER) do if X.left(t, k) > 0 then n = n + 1 end end
	return n
end

--- Bodily conditions for poisoning (regardless of side)
function X.canBePoisoned(t)
	return t:isAlive() and not t:isGhost() and not t:isInvincible() and X.living(t) and not X.isCit(t)
		and not X.negImmune(t) and not S.spellImmune(t, "poison")
end

function X.poisonable(battle, src, t)
	return S.canHit(battle, src, t) and X.canBePoisoned(t)
end

local function put(server, battle, t, kind, val, turns, amount, srcKey)
	local P = X.POISON[kind]
	if P.effects then
		X.drop(server, battle, t, P.key, P.types)
		if P.share then   -- Weakening Poison shares a stacking group with other max-health poisons, only the strongest counts; on a repeat only its own is removed
			local mine = t:getBonuses({ type = "STACK_HEALTH" }):filter(function(b)
				return b:getStacking() == P.share and b:getSource() == ENUM.BonusSource.other
			end)
			if mine:size() > 0 then server:removeUnitBonuses(battle, t, mine) end
		end
		for _, d in ipairs(P.effects(val)) do d.hidden = true; X.add(server, battle, t, d, P.share or P.key, turns, srcKey) end
	end
	if P.dot then A.setMark(server, battle, t, P.key .. "Amount", amount, turns + 1) end
	S.setShow(server, battle, t, P.show, turns, P.dot and turns + 1 or turns, P.key, srcKey)
	X.mark(server, battle, t, P.show, turns)
end

function X.poison(server, battle, src, t, kind, opt)
	if not X.poisonable(battle, src, t) then return false end
	opt = opt or {}
	local P = X.POISON[kind]
	local fresh = X.left(t, kind) <= 0
	local amount = opt.amount
	if P.dot then   -- already has the same poison: keep the larger damage (healing), restart the rounds
		amount = math.max(amount or 1, fresh and 0 or (A.markValue(t, P.key .. "Amount") or 0))
	end
	put(server, battle, t, kind, opt.val or P.val, opt.turns or P.turns, amount, X.src(src))
	X.ensureTracker(server, battle, src)
	-- Specialty "Vicious Venom": enemies poisoned by this army deal -val% damage for 2 rounds
	local fierce = src:getBonusesValue({ type = "H75CIT_FIERCE_H75CT" }) or 0
	if fierce > 0 then
		X.drop(server, battle, t, "h75CitFierce", { "GENERAL_ATTACK_REDUCTION", "H75CIT_FIERCED_H75CT" })
		X.add(server, battle, t, { type = "GENERAL_ATTACK_REDUCTION", val = fierce, hidden = true }, "h75CitFierce", 2, X.src(src))
		X.add(server, battle, t, { type = "H75CIT_FIERCED_H75CT", val = fierce }, "h75CitFierce", 2, X.src(src))
	end
	if fresh then
		X.log(server, battle, P.log, { X.name(t) }, {})
		if fierce > 0 then X.log(server, battle, 41, { X.name(t) }, { fierce }) end
		X.anim(server, battle, t, "h75CitPoison")
	end
	return true
end

--- Beneficiary of Revitalizing Poison: the most wounded opposing stack with this ability
local function healHydra(server, battle, victim, amount)
	local best, lack = nil, 0
	for _, u in ipairs(battle:getUnitsIf(function(o)
		return o:isAlive() and not o:isGhost() and o:getSide() ~= victim:getSide() and has(o, "H75CIT_REVITAL_SRC_H75CT")
	end)) do
		local miss = u:getMaxHealth() - u:getFirstHPleft()
		if miss > lack then best, lack = u, miss end
	end
	if best == nil then return end
	local healed = server:healUnit(battle, best, amount, ENUM.HealLevel.heal, ENUM.HealPower.permanent)
	if (healed or 0) > 0 then X.log(server, battle, 9, { X.name(best) }, { healed }) end
end

--- At each round start the first stack to resolve plays one animation for all stacks on both sides with damage-over-time poisons; the mark stays one round so others do not play it again
local function tickFx(server, battle)
	local KEY = "h75CitTickFx"
	local list = battle:getUnitsIf(function(o)
		return o:isAlive() and not o:isGhost() and A.markValue(o, KEY) == nil and (X.left(o, "volatile") > 0 or X.left(o, "swamp") > 0)
	end)
	if #list == 0 then return end
	for _, o in ipairs(list) do A.setMark(server, battle, o, KEY, 1, 1) end
	X.animAll(server, battle, list, "h75CitPoison")
	X.refresh(server, battle)
end

function X.tickPoisons(server, battle, t)
	tickFx(server, battle)
	for _, kind in ipairs(X.POISON_ORDER) do
		if not t:isAlive() then return end
		local P, v = X.POISON[kind], X.left(t, kind)
		if v > 0 then
			local key = X.src(t)
			if P.dot then
				local amount = A.markValue(t, P.key .. "Amount") or 0
				if P.school then
					X.strike(server, battle, t, amount, P.school, nil, P.hitLog)
					if not t:isAlive() then X.refresh(server, battle); return end
				else
					healHydra(server, battle, t, amount)
				end
				if v > 1 then S.setShow(server, battle, t, P.show, v - 1, v, P.key, key)
				else
					X.drop(server, battle, t, P.key, { P.show })
					A.clearMark(server, battle, t, P.key .. "Amount")
				end
				X.refresh(server, battle)
			elseif v > 1 then
				S.setShow(server, battle, t, P.show, v - 1, v - 1, P.key, key)
			end
		end
	end
end

function X.spread(server, battle, t)
	local v = X.left(t, "volatile")
	if v <= 0 or not t:isAlive() then return end
	local amount = A.markValue(t, X.POISON.volatile.key .. "Amount") or 0
	if amount <= 0 then return end
	local any = false
	for _, o in ipairs(S.adjacentUnits(battle, t, function(o)
		return o:getSide() == t:getSide() and X.canBePoisoned(o) and X.left(o, "volatile") <= 0
	end)) do
		put(server, battle, o, "volatile", nil, v, amount, X.src(t))
		X.log(server, battle, 10, { X.name(o) }, {})
		X.anim(server, battle, o, "h75CitPoison")
		any = true
	end
	if any then X.refresh(server, battle) end
end

function X.ensureTracker(server, battle, unit)
	if not server:describeChanges() then return end   -- no field-wide bonuses during AI simulation
	local has1 = unit:getBonuses({ type = "BATTLE_EVENT_TRIGGER" }):filter(function(b) return b:getStacking() == X.TRACKER end)
	if has1:size() > 0 then return end
	server:addBattleBonus(battle, {
		type = "BATTLE_EVENT_TRIGGER", subtype = X.MOD .. ":" .. X.TRACKER, val = 0, hidden = true,
		duration = "ONE_BATTLE", sourceType = "OTHER", stacking = X.TRACKER
	})
end

return X
