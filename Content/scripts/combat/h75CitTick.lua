local Base = require("battleEvent/battleEvent")
local X = require("h75-citadel:combat/h75CitLib")
local Script = setmetatable({}, {__index = Base})
Script.__index = Script

--- Heroes VII 7.5 Citadel: battlefield-wide script (attached by h75CitLib.ensureTracker at the first poisoning; one copy runs on every stack of both sides).
--- At each round start (from round 2) resolve own poisons and reduce rounds left by 1; at the end of own action pass Volatile Poison to adjacent allies.

local WAIT = "h75CitTickWait"

function Script:onRoundStart(server, battle, unit, other, payload)
	if unit:isAlive() then X.tickPoisons(server, battle, unit) end
end

function Script:onWait(server, battle, unit, other, payload) X.waitHook(server, battle, unit, WAIT) end
function Script:onUnitSpellcast(server, battle, unit, other, payload) X.castHook(server, battle, unit, WAIT) end

function Script:onActionFinished(server, battle, unit, other, payload)
	if not X.turnEnded(server, battle, unit, other, WAIT) then return end
	X.spread(server, battle, unit)
end

return Script
