--!strict
--[[
	StateMachine type checks
	Author: Clueless_Dev (1761758398)
	Updated: 27/01/01

	Remove the REJECT comments in a copy. Luau should flag all nine calls.
]]
const create = require(script.Parent.CombatController)
const machine = create({speed = 16})
machine.enter("Idle")
machine.enter("Attacking", {
	damage = {amount = 15, knockback = 5},
	windup = 0.1,
	recovery = 0.2,
	onHit = function(amount: number, knockback: number)
		print(amount, knockback)
	end,
})
machine.enter("Stunned", 2, function() end)
machine.enter("Recovering", 0.3)
-- REJECT machine.enter("Idle", 1)
-- REJECT machine.enter("Attacking")
-- REJECT machine.enter("Attacking", 3)
-- REJECT machine.enter("Recovering", "fast")
-- REJECT machine.enter("Stunned", 2)
-- REJECT machine.enter("Stunned", 2, false)
-- REJECT machine.enter("Missing")
-- REJECT machine.start("Attacking", false)
-- REJECT machine.enter("Attacking", {damage = {amount = true, knockback = 1}, windup = 1, recovery = 1, onHit = function() end})
machine.destroy()
return true
