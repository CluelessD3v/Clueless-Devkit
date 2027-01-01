--!strict
--[[
	StateMachine checks (Server)
	Author: Clueless_Dev (1761758398)
	Updated: 27/01/01

	Run these checks from the server command bar in Play. See tests/README.md.
]]

const cases = require(script.Parent.StateMachine_Test)
const scheduler = require(script.Parent.Scheduler)
const stress = require(script.Parent.Stress)

--[=[
	@server
	@yields

	run
	===

	Call results.remaining() again after garbage collection to see how
	many of the tables we passed to Live are still reachable.
]=]
const function run()
	local passed = 0
	const function equal(actual: any, expected: any)
		assert(actual == expected, `Expected {expected}, got {actual}`)
	end
	cases({
		test = function(name: string, callback: () -> ())
			const ok, err = pcall(callback)
			assert(ok, `{name}: {err}`)
			passed += 1
		end,
		expect = {
			equal = equal,
			truthy = function(value: any) assert(value) end,
			falsy = function(value: any) assert(not value) end,
			throws = function(callback: () -> ()) assert(not pcall(callback)) end,
			deepEqual = function(actual: {any}, expected: {any})
				equal(#actual, #expected)
				for index, item in expected do
					equal(actual[index], item)
				end
			end,
		},
	})
	const races = scheduler(90)
	const stats, remaining = stress(10000)
	return {passed = passed, races = races, stats = stats, remaining = remaining}
end

return run
