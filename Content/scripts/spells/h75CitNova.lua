local Base = require("spells/spellEffect")
local X = require("h75-citadel:combat/h75CitLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII 7.5 Citadel: active abilities against enemies (uses are counted by citH7AbUse in the same spell), none needs a target, kind:
---   paralyze  Paralytic Poison (Ancient Wyvern): all enemies with Volatile Poison (except commanders and capital guardians) cannot act or retaliate until the end of its next action
---   tornado   Storm Tornado (Furious Terradon): lands on the hex with the most enemies; enemies on it and within radius take min-max x count air damage
---   vibrate   Poisonous Vibration (Reptilian Hydra): all enemies take min-max x count air damage, once more for each poison on them

--- Bosses: commanders and capital guardians are immune to "incapacitate"
local function boss(u)
	local ok, c = pcall(function() return u:isCommander() end)
	if ok and c then return true end
	return X.has(u, "KING")
end

function Script:victims(mechanics, caster, hex)
	return X.enemies(mechanics:getBattle(), caster, function(u)
		if X.immuneTo(u, mechanics) then return false end
		if self.kind == "paralyze" then return X.left(u, "volatile") > 0 and not boss(u) end
		if self.kind == "tornado" and hex ~= nil then return X.A.unitHexDistance(u, hex) <= (self.radius or 1) end
		return true
	end)
end

--- Tornado landing hex: covering the most enemies; on a tie, the one that can take the most health
function Script:spot(mechanics, caster)
	local list = self:victims(mechanics, caster)
	if #list == 0 then return nil end
	local avg = math.floor(((self.min or 25) + (self.max or 35)) / 2 * caster:getCount())
	local worth, best, bn, bh = {}, nil, 0, -1
	for i, u in ipairs(list) do worth[i] = math.min(u:getAvailableHealth(), X.schoolDamage(u, avg, "air")) end
	for _, h in pairs(X.A.hexTable(mechanics:getBattle())) do
		local n, hp = 0, 0
		for i, u in ipairs(list) do
			if X.A.unitHexDistance(u, h) <= (self.radius or 1) then n = n + 1; hp = hp + worth[i] end
		end
		local closer = best ~= nil and (h:getY() < best:getY() or (h:getY() == best:getY() and h:getX() < best:getX()))
		if n > bn or (n == bn and n > 0 and (hp > bh or (hp == bh and closer))) then best, bn, bh = h, n, hp end
	end
	return best
end

function Script:applicableGeneral(mechanics, problem)
	local caster = mechanics:getUnitCaster()
	if caster ~= nil and #self:victims(mechanics, caster) > 0 then return true end
	problem:addStandard(mechanics, ENUM.SpellCastProblem.noAppropriateTarget)
	return false
end

function Script:applicableTarget(mechanics, problem, target) return true end
function Script:transformTarget(mechanics, aimPoint, spellTarget) return {} end
function Script:filterTarget(mechanics, target) return target end
function Script:adjustAffectedHexes(mechanics, hexes, spellTarget) return hexes end

function Script:apply(mechanics, server, target)
	local battle = mechanics:getBattle()
	local caster = mechanics:getUnitCaster()
	if caster == nil or not caster:isAlive() then return end

	if self.kind == "paralyze" then
		if server:describeChanges() then X.S.ensureTracker(server, battle, caster) end
		X.log(server, battle, 19, { X.name(caster) }, {})
		for _, u in ipairs(self:victims(mechanics, caster)) do X.S.incapacitate(server, battle, caster, u, { anim = "h75/fx/h75CitParalyze" }) end
		return
	end

	local n, hex = caster:getCount(), nil
	if self.kind == "tornado" then
		hex = self:spot(mechanics, caster)
		if hex == nil then return end
		if server:describeChanges() then
			server:showBattleAnimation(battle, { { hex = hex } }, "h75/fx/h75CitTornado", "", 1.0, true)
		end
	else
		X.anim(server, battle, caster, "h75CitVibrate")
	end
	for _, u in ipairs(self:victims(mechanics, caster, hex)) do
		local times = self.kind == "vibrate" and 1 + X.poisons(u) or 1
		for _ = 1, times do
			if not u:isAlive() then break end
			X.strike(server, battle, u, server:rngInt(self.min or 5, self.max or 8) * n, "air", nil, self.kind == "vibrate" and 23 or 22)
		end
	end
	X.refresh(server, battle)
end

--- Estimate: average damage and air reduction (without magic resistance); summed over all targets
Script.getHealthChange = X.preview(function(self, mechanics, spellTarget)
	local zero = { hpDelta = 0, unitsDelta = 0 }
	local caster = mechanics:getUnitCaster()
	if caster == nil or self.kind == "paralyze" then return zero end
	local hex = nil
	if self.kind == "tornado" then
		hex = self:spot(mechanics, caster)
		if hex == nil then return zero end
	end
	local hp, dead = 0, 0
	for _, u in ipairs(self:victims(mechanics, caster, hex)) do
		local times = self.kind == "vibrate" and 1 + X.poisons(u) or 1
		local avg = math.floor(((self.min or 5) + (self.max or 8)) / 2 * caster:getCount())
		local v = X.schoolDamage(u, avg, "air") * times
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
