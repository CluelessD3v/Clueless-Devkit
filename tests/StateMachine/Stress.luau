--!strict
--[[
	StateMachine stress probe
	Author: Clueless_Dev (1761758398)
	Updated: 27/01/01

	Run in an isolated Studio playtest. Observe actual scheduler resumes,
	signal delivery and GC reachability independently of process memory.
]]
const StateMachine = require(game:GetService("ReplicatedStorage").Devkit.StateMachine)

return function(count: number)
	const weak = setmetatable({}, {__mode = "v"}) :: any
	const signal = Instance.new("BindableEvent")
	const stats: {[string]: number} = {
		count = count, exits = 0, stale = 0, bursts = 0, resumed = 0,
		beforeKB = gcinfo(), frames = 0, cpu = 0,
	}
	const function tickAfterExit()
		stats.stale += 1
	end
	const function suspend(token: {value: number})
		task.wait()
		stats.resumed += token.value
	end
	const states = {
		Live = function(_, state: any, token: {value: number})
			state.on(signal.Event, tickAfterExit)
			state.spawn(function() suspend(token) end)
			state.delay(0, function() stats.stale += token.value end)
			state.delay(60, function() stats.stale += token.value end)
			state.add(task.delay(0, tickAfterExit))
			state.add(function() stats.exits += 1 end)
			return function()
				assert(not state.isActive())
				stats.exits += 1
			end
		end,
		Idle = function() end,
	}
	for index = 1, count do
		if index % 200 == 1 then
			task.wait()
			stats.frames += 1
			debug.profilebegin("DevkitStateBurst")
		end
		const start = os.clock()
		const token = {value = 1}
		weak[index] = token
		const machine = (StateMachine.typed :: any)({}, states)
		machine.start("Live", token)
		machine.enter("Idle")
		machine.enter("Live", token)
		machine.destroy()
		machine.destroy()
		stats.cpu += os.clock() - start
		if index % 200 == 0 or index == count then
			debug.profileend()
			signal:Fire()
			stats.bursts += 1
		end
	end
	stats.afterKB = gcinfo()
	for _ = 1, 10 do
		signal:Fire()
		task.wait()
	end
	signal:Destroy()
	stats.settledKB = gcinfo()
	const function remaining()
		local retained = 0
		for _ in weak do
			retained += 1
		end
		return retained
	end
	stats.retained = remaining()
	assert(stats.exits == count * 4 and stats.stale == 0 and stats.resumed == 0, "teardown failed")
	return stats, remaining
end
