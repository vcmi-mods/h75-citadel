local Base = require("spells/spellEffect")
local X = require("h75-citadel:combat/h75CitLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII 7.5 Citadel: active abilities of the lizard line that help allies (uses are counted by citH7AbUse in the same spell), no target needed, kind:
---   request  Wind Dragon's Request (Ylath's Request): the Citadel ally with the most firepower (not war machines or the caster, unless the caster is alone) gets one extra shot this battle:
---            at the end of each of its actions, if it did not attack this time, it shoots the nearest enemy for val% damage (request in battle script h75CitElite)
---   care     Wind Dragon's Care (Ylath's Care): the most wounded ally regains min-max x caster count health (no resurrection);
---            when the hero's Knowledge is high enough (secret ability mark h75CitCare on the caster) it heals all allies

local function lack(u) return u:getMaxHealth() - u:getFirstHPleft() end
local function all(caster) return X.A.markValue(caster, "h75CitCare") ~= nil end
local function force(u) return u:getCount() * (u:getMinDamage(false) + u:getMaxDamage(false)) end

function Script:candidates(mechanics)
	local caster = mechanics:getUnitCaster()
	if caster == nil then return {} end
	local side = caster:getSide()
	return mechanics:getBattle():getUnitsIf(function(u)
		if not u:isAlive() or u:isGhost() or u:isTurret() or u:getSide() ~= side or X.has(u, "SIEGE_WEAPON") then return false end
		if self.kind == "request" then return X.isCit(u) and not X.has(u, "H75CIT_REQUEST_H75CT") end
		return lack(u) > 0
	end)
end

--- Stacks affected this time
function Script:chosen(mechanics)
	local caster, list = mechanics:getUnitCaster(), self:candidates(mechanics)
	if #list == 0 then return {} end
	if self.kind == "care" and all(caster) then return list end
	local best, bv = nil, -1
	for _, u in ipairs(list) do
		local v = self.kind == "care" and lack(u) or (u:unitID() ~= caster:unitID() and force(u) or 0)
		if v > bv then best, bv = u, v end
	end
	return { best }
end

function Script:applicableGeneral(mechanics, problem)
	if #self:candidates(mechanics) > 0 then return true end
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
	local list = self:chosen(mechanics)
	if #list == 0 then return end

	if self.kind == "request" then
		local unit, v, key = list[1], self.val or 50, "h75CitRequest"
		X.add(server, battle, unit, { type = "BATTLE_EVENT_TRIGGER", subtype = X.MOD .. ":h75CitRequest", val = v, hidden = true, addInfo = { kind = "request" } }, key, nil, X.src(caster))
		X.add(server, battle, unit, { type = "H75CIT_REQUEST_H75CT", val = v }, key, nil, X.src(caster))
		X.log(server, battle, 20, { X.name(caster), X.name(unit) }, {})
		X.anim(server, battle, unit, "h75CitRequest")
		X.refresh(server, battle)
		return
	end

	local n, done = caster:getCount(), {}
	for _, u in ipairs(list) do
		local healed = server:healUnit(battle, u, server:rngInt(self.min or 6, self.max or 10) * n, ENUM.HealLevel.heal, ENUM.HealPower.permanent)
		if (healed or 0) > 0 then
			table.insert(done, u)
			X.log(server, battle, 21, { X.name(caster), X.name(u) }, { healed })
		end
	end
	X.animAll(server, battle, done, "h75CitCare")
	X.refresh(server, battle)
end

--- Estimate: average healing, per stack no more than the top creature is missing; summed when healing everyone
Script.getHealthChange = X.preview(function(self, mechanics, spellTarget)
	local caster, hp = mechanics:getUnitCaster(), 0
	if self.kind ~= "care" or caster == nil then return { hpDelta = 0, unitsDelta = 0 } end
	local avg = math.floor(((self.min or 6) + (self.max or 10)) / 2 * caster:getCount())
	for _, u in ipairs(self:chosen(mechanics)) do hp = hp + math.min(avg, lack(u)) end
	return { hpDelta = hp, unitsDelta = 0 }
end)

function Script:describeTargetStep(mechanics, partialTarget, hoveredHex) return nil end

return Script
