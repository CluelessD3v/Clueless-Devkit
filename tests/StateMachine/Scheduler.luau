--!strict
--[[
	StateMachine scheduler checks (Shared)
	Author: Clueless_Dev (1761758398)
	Updated: 27/01/01

	What happens if a timer ends a state while a listener is waiting?
	We try that in Play, then test a hit that stuns the attacker before
	the attack can send them into recovery.
]]
const StateMachine = require(game:GetService("ReplicatedStorage").Devkit.StateMachine)
const create = require(script.Parent.CombatController)

return function(count: number)
	const event = Instance.new("BindableEvent")
	local stale = 0
	local hits = 0
	local entered = 0
	local events = 0
	local normal = 0
	local total = 0
	const function late()
		stale += 1
	end

	const typed = StateMachine.typed :: any
	const states = {
		Active = function(_, state: any)
			state.on(event.Event, function()
				events += 1
				task.wait()
				late()
			end)
			state.delay(0, function()
				entered += 1
				state.enter("Idle")
				task.wait()
				late()
			end)
		end,
		Idle = function() end,
	}

	for _ = 1, count do
		const machine = typed({}, states)
		machine.start("Active")
		event:Fire()
		task.wait()
		machine.destroy()
	end
	event:Destroy()

	for index = 1, count do
		const ctx = {speed = 16}
		const machine = create(ctx)
		machine.enter("Attacking", {
			damage = {amount = 10, knockback = 2}, windup = 0, recovery = 0,
			onHit = function(amount: number, knockback: number)
				hits += 1
				total += amount + knockback
				if index % 2 == 0 then
					machine.enter("Stunned", 0, function() normal += 1 end)
				end
			end,
		})
		if index % 3 == 0 then
			machine.destroy()
		else
			task.wait()
			task.wait()
			task.wait()
			assert(machine.current() == "Idle", "missed return to Idle")
			machine.destroy()
		end
		assert(ctx.speed == 16, "speed leak")
	end
	for _ = 1, 4 do task.wait() end
	assert(hits == count - math.floor(count / 3) and total == hits * 12, "incorrect hit count")
	assert(normal == math.floor(count / 2) - math.floor(count / 6), "stale recovery won")
	assert(stale == 0 and events == count and entered == count, "missed or leaked callbacks")
	return {events = events, timers = entered, stale = stale, hits = hits, stuns = normal}
end
