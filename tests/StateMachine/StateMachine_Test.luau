--!strict
--[[
	StateMachine tests (Server)
	Author: Clueless_Dev (1761758398)
	Updated: 27/01/01

	Runtime contract cases for a Studio t.test runner. Static cases live in Types.
]]
const StateMachine = require(game:GetService("ReplicatedStorage").Devkit.StateMachine)
const create = require(script.Parent.CombatController)

return function(t: any)
	const expect = t.expect
	-- Exercise the runtime boundary separately from the static fixtures.
	const typed = StateMachine.typed :: any

	-- Queued arguments are associated with a specific entry, including nil holes.
	t.test("preserves callbacks and nils in FIFO order", function()
		const log = {}
		const machine = typed(log, {
			A = function(ctx, state: any)
				state.enter("B", 5, nil, table.insert)
				state.enter("C")
				table.insert(ctx, "end A")
				return function() table.insert(ctx, "exit A") end
			end,
			B = function(ctx, _, n, gap, push)
				push(ctx, if gap == nil then n else 0)
			end,
			C = function(ctx) table.insert(ctx, "C") end,
		})
		machine.start("A")
		machine.destroy()
		expect.deepEqual(log, {"end A", "exit A", 5, "C"})
	end)

	-- Same-state transitions coalesce even with a new payload.
	t.test("start forwards its payload exactly once", function()
		const seen = {}
		const machine = typed(seen, {
			A = function(ctx, _, number) table.insert(ctx, number) end,
		})
		machine.start("A", 3)
		machine.start("A", 5)
		machine.enter("A", 8)
		machine.destroy()
		expect.deepEqual(seen, {3})
	end)

	-- Old handles stay invalid even when the name matches again.
	t.test("expires each visit independently", function()
		const scopes = {}
		const machine = typed(scopes, {
			A = function(ctx, state) table.insert(ctx, state) end,
			B = function() end,
		})
		machine.start("A")
		machine.enter("B")
		machine.enter("A")
		scopes[1].enter("B")
		expect.equal(machine.current(), "A")
		expect.falsy(scopes[1].isActive())
		expect.truthy(scopes[2].isActive())
		machine.destroy()
		expect.falsy(scopes[2].isActive())
	end)

	-- Destruction during setup cannot lose the returned disposer.
	t.test("cleans late registrations and drops queued states", function()
		local calls = 0
		local machine: any
		machine = typed({}, {
			A = function(_, state)
				state.enter("B")
				machine.destroy()
				state.add(function() calls += 1 end)
				return function() calls += 1 end
			end,
			B = function() calls += 100 end,
		})
		machine.start("A")
		machine.destroy()
		expect.equal(calls, 2)
	end)

	-- Immediate changed listeners can destroy before dispatch.
	t.test("destroy in changed skips setup", function()
		local calls = 0
		const machine = typed({}, { A = function() calls += 1 end })
		machine.changed:Connect(machine.destroy)
		machine.start("A")
		expect.equal(calls, 0)
	end)

	-- Cleanup can trigger the very signal being observed.
	t.test("disconnects before the returned exit callback", function()
		const signal = Instance.new("BindableEvent")
		local disconnected = false
		const machine = typed({}, {
			A = function(_, state)
				const connection = state.on(signal.Event, function() end)
				return function() disconnected = not connection.Connected end
			end,
		})
		machine.start("A")
		machine.destroy()
		signal:Destroy()
		expect.truthy(disconnected)
	end)

	-- Errors at the public boundary leave the machine usable.
	t.test("rejects unknown states and early entry", function()
		const machine = typed({}, { Idle = function() end })
		expect.throws(function() machine.enter("Idle") end)
		expect.throws(function() machine.start("Bad") end)
		machine.start("Idle")
		expect.throws(function() machine.enter("Bad") end)
		expect.equal(machine.current(), "Idle")
		machine.destroy()
	end)

	-- Interrupting a combat action restores the previous movement speed.
	t.test("restores speed after attack and stun", function()
		const ctx = {speed = 25}
		const machine = create(ctx)
		machine.enter("Attacking", {
			damage = {amount = 10, knockback = 3}, windup = 60, recovery = 0,
			onHit = function(_: number, _: number): () error("unexpected hit") end,
		})
		expect.equal(ctx.speed, 0)
		machine.enter("Stunned", 60, function(): () error("unexpected recovery") end)
		machine.destroy()
		expect.equal(ctx.speed, 25)
	end)

	-- The old driver still receives self and keeps its reusable bin.
	t.test("preserves existing drivers", function()
		local exits = 0
		const machine = StateMachine.new("A", {}, {
			A = function(self: any)
				table.insert(self.bin, function() exits += 1 end)
				self.enterState("B")
			end,
			B = function() end,
		})
		machine.start()
		expect.equal(machine.getCurrentState(), "B")
		expect.equal(exits, 1)
		machine.destroy()
	end)

	-- External sources keep ownership of state and detach on teardown.
	t.test("preserves followers and disconnects once", function()
		local notify: any
		local exits = 0
		const machine = StateMachine.wrapSource({
			get = function(): string return "A" end,
			changed = function(handler: (string, string?) -> ())
				notify = handler
				return function() exits += 1 end
			end,
		}, {}, {})
		machine.start()
		notify("B", "A")
		expect.equal(machine.getCurrentState(), "B")
		machine.destroy()
		machine.destroy()
		expect.equal(exits, 1)
	end)
end
