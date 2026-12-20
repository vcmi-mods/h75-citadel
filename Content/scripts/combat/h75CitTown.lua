local Base = require("battleEvent/battleEvent")
local X = require("h75-citadel:combat/h75CitLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII 7.5 Citadel: battle effects of town buildings, addInfo.kind selects one.
--- Every own stack has the trigger (building -> hero / garrison -> stacks); the first one to fire resolves it for the whole army, the others skip via a mark.
---   totem    Protective Totem: for the first 3 rounds the whole army (not arrow towers) deals +val% damage (default 20)
---   jungle   Thick Jungle: in a siege, enemies get -val Speed and Morale (default 1) for the whole battle
---   glade    Hydra Glade: when a Citadel stack is really wiped out, Reptilian Hydras are summoned nearby, count = H75CIT_GLADE_H75CT (hero level) / 10, at least 1, once per battle.
---            summons happen at the end of an action or at round start, not in the death callback (adding stacks while an attack resolves crashes mobile clients)

local HYDRA = "h75-citadel:h75CitReptilianHydra"

local function troops(battle, pred)
	return battle:getUnitsIf(function(o) return o:isAlive() and not o:isGhost() and not o:isTurret() and pred(o) end)
end

local function totem(self, server, battle, unit)
	if unit:isTurret() or X.A.markValue(unit, "h75CitTotemDone") then return end
	local side, v, fx = unit:getSide(), self.val or 20, {}
	for _, o in ipairs(troops(battle, function(o) return o:getSide() == side end)) do
		X.A.setMark(server, battle, o, "h75CitTotemDone", 1, nil)
		X.drop(server, battle, o, "h75CitTotem", { "GENERAL_DAMAGE_PREMY", "H75CIT_TOTEM_H75CT" })
		X.add(server, battle, o, { type = "GENERAL_DAMAGE_PREMY", val = v, hidden = true }, "h75CitTotem", 3)
		X.add(server, battle, o, { type = "H75CIT_TOTEM_H75CT", val = v }, "h75CitTotem", 3)
		table.insert(fx, { unit = o })
	end
	if #fx > 0 and server:describeChanges() then
		X.log(server, battle, 34, {}, { v, 3 })
		server:showBattleAnimation(battle, fx, "h75/fx/h75CitTotem", "PROTECTA", 1.0, true)
		server:refreshBattleUnits(battle)
	end
end

local function jungle(self, server, battle, unit)
	if unit:isTurret() then return end
	local side, v, fx = unit:getSide(), self.val or 1, {}
	for _, o in ipairs(troops(battle, function(o) return o:getSide() ~= side and not X.has(o, "SIEGE_WEAPON") end)) do
		if not X.A.markValue(o, "h75CitJungleDone") then
			X.A.setMark(server, battle, o, "h75CitJungleDone", 1, nil)
			X.add(server, battle, o, { type = "STACKS_SPEED", val = -v, hidden = true }, "h75CitJungle")
			X.add(server, battle, o, { type = "MORALE", val = -v, hidden = true }, "h75CitJungle")
			X.add(server, battle, o, { type = "H75CIT_JUNGLE_H75CT", val = v }, "h75CitJungle")
			table.insert(fx, { unit = o })
		end
	end
	if #fx > 0 and server:describeChanges() then
		X.log(server, battle, 35, {}, { v })
		server:showBattleAnimation(battle, fx, "h75/fx/h75CitJungle", "SLOW", 1.0, true)
		server:refreshBattleUnits(battle)
	end
end

local function glade(self, server, battle, unit)
	if X.A.markValue(unit, "h75CitGladeDone") then return end
	local side = unit:getSide()
	local fallen, used = nil, false   -- getUnitsIf results have no corpses, but the condition is called on corpses, so record them there
	battle:getUnitsIf(function(o)
		if o:getSide() ~= side then return false end
		if X.A.markValue(o, "h75CitGladeDone") then used = true end   -- the summoned hydras have no mark, so check the whole army, not only self
		if fallen == nil and not o:isAlive() and X.isCit(o) and X.realDeath(o) then fallen = o end
		return false
	end)
	if used or fallen == nil then return end
	local creature = LIBRARY:getCreatureByName(HYDRA)
	if creature == nil then return end
	local at = battle:getAvailableHex(creature, side, fallen:getPosition())
	if at == nil or not at:isValid() then return end   -- no free hex does not use it up; try again at the next wipe-out
	for _, o in ipairs(battle:getUnitsIf(function(o) return o:getSide() == side end)) do X.A.setMark(server, battle, o, "h75CitGladeDone", 1, nil) end
	local n, before = math.max(1, math.floor(unit:getBonusesValue({ type = "H75CIT_GLADE_H75CT" }) / 10)), {}
	local function hydras() return battle:getUnitsIf(function(o) return o:isAlive() and o:getCreature():getJsonKey() == HYDRA end) end
	for _, c in ipairs(hydras()) do before[c:unitID()] = true end
	server:addUnit(battle, { count = n, type = creature, side = side, position = at, summoned = true })
	for _, c in ipairs(hydras()) do if not before[c:unitID()] then X.A.setMark(server, battle, c, "h75CitGladeDone", 1, nil) end end
	X.log(server, battle, 24, { X.name(fallen) }, { n })
	if server:describeChanges() then
		local fx = {}
		for _, c in ipairs(hydras()) do if not before[c:unitID()] then table.insert(fx, { unit = c }) end end
		if #fx > 0 then server:showBattleAnimation(battle, fx, "h75/fx/h75CitCare", "", 1.0, true) end
		server:refreshBattleUnits(battle)
	end
end

function Script:onBattleStart(server, battle, unit, other, payload)
	if self.kind == "totem" then totem(self, server, battle, unit)
	elseif self.kind == "jungle" then jungle(self, server, battle, unit) end
end

function Script:onActionFinished(server, battle, unit, other, payload)
	if self.kind == "glade" then glade(self, server, battle, unit) end
end

function Script:onRoundStart(server, battle, unit, other, payload)
	if self.kind == "glade" then glade(self, server, battle, unit) end
end

return Script
