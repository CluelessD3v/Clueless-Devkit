--!strict
--[[
	StateMachine (Shared)
	=====================
	Author: Clueless_Dev (1761758398)
	Updated: 27/01/01

	StateMachine lets you keep the code that starts an action and the
	code that stops it in the same function.

	Say it takes half a second for a sword swing to land. What happens
	if someone stuns you a quarter of a second in?

	In a typed state, give the hit timer to state.add. If you switch
	from Attacking to Stunned before the hit lands, the machine cancels
	the timer for you. If you also slowed the character down, return a
	function that restores their speed.

	The handy bit is that you can write Stunned without knowing how
	to cancel a single attack.

	See docs/state-machine.md for the full example.
]]

const NamedSignal = require(script.Parent.NamedSignal)
const CleanupUtil = require(script.Parent.CleanupUtil)

const StateMachine = {}

-- A follower reads its state from a source. If the source tells you why
-- the state changed, A... describes those extra arguments on changed.
export type FollowerFsm<C, V, A... = ()> = {
	context: C,
	bin: { [any]: any },
	changed: NamedSignal.GenericSignal<(V, V?, A...)>,
	getCurrentState: () -> V,
	start: () -> (),
	destroy: () -> (),
}

-- Only a driver lets you change the state yourself. Keep enterState off
-- the follower so Luau can catch attempts to change a replicated value.
export type DriverFsm<C, V, A... = ()> = FollowerFsm<C, V, A...> & {
	enterState: (state: V, A...) -> (),
}

-- For new and wrapSource, S is the type of self in a state function.
-- Use States<Context, Moves> below for the table you pass to typed.
export type State<S> = (self: S) -> ()

-- get reads the current value. changed subscribes to later updates and
-- returns a connection or cleanup function so destroy can unsubscribe.
export type StateSource<V, A... = ()> = {
	get: () -> V,
	changed: (handler: (current: V, previous: V?, A...) -> ()) -> any,
}

-- If we type the name and arguments separately, Luau might accept
-- enter("Idle", 2) just because Stunned takes a number. Give each name
-- its own overload so the checker knows which arguments go with it.
type function Enter(moves: type)
	assert(moves:is("table") and not moves:indexer(), "Expected a record of state signatures")
	const overloads: {type} = {}
	for name, field in moves:properties() do
		const signature = field.read
		assert(signature and signature:is("function"), "Each state needs a function signature")
		const params = signature:parameters()
		const head = params.head or {} :: {type}
		table.insert(head, 1, name)
		params.head = head
		table.insert(overloads, types.newfunction(params))
	end
	assert(#overloads > 0, "Provide at least one state")
	return if #overloads == 1 then overloads[1] else types.intersectionof(table.unpack(overloads))
end

-- Stunned takes (seconds, onReady) at the call site. Its handler also
-- receives ctx and state. The return pack lets you omit a return entirely
-- or return a function to run when you leave.
type function Bodies(ctx: type, scope: type, moves: type, cleanup: type)
	const result = types.newtable()
	for name, field in moves:properties() do
		const params = (field.read :: type):parameters()
		const head = params.head or {} :: {type}
		table.insert(head, 1, scope)
		table.insert(head, 1, ctx)
		params.head = head
		result:setproperty(name, types.newfunction(params, {tail = cleanup}))
	end
	return result
end

type Cleanup = () -> ()

-- Each time you enter Attacking you get a fresh scope. An old callback
-- can check isActive() before changing anything on the character.
export type IScope<M> = {
	enter: Enter<M>,
	isActive: () -> boolean,
	-- Give add the resource you want cleaned up when you leave.
	add: (resource: Instance | RBXScriptConnection | thread | Cleanup | CleanupUtil.RCleanupBin) -> (),
	-- Unlike disconnecting alone, on also tracks callbacks that are waiting.
	on: (signal: RBXScriptSignal, callback: (...any) -> ()) -> RBXScriptConnection,
	-- task.spawn can run your callback before add gets the thread.
	-- spawn registers it first and drops it when the callback finishes.
	spawn: (callback: () -> ()) -> (),
	-- Useful when many short timers finish before the state ends.
	delay: (seconds: number, callback: () -> ()) -> (),
}

export type States<C, M> = Bodies<C, IScope<M>, M, Cleanup?>

export type IMachine<M> = {
	start: Enter<M>,
	enter: Enter<M>,
	current: () -> keyof<M>?,
	changed: NamedSignal.GenericSignal<(keyof<M>, keyof<M>?, ...unknown)>,
	destroy: () -> (),
}

type QueueEntry<V> = {
	state: V,
	args: { n: number, [number]: any },
}

type Control<V> = {
	enqueue: (state: V, ...any) -> (),
	isStarted: () -> boolean,
}

-- A task.wait() in setup would hold up every state waiting to run.
-- Resume the function once on its own thread so we can catch a yield.
-- Report errors separately so one failed cleanup doesn't skip the next.
const function runSync(label: string, callback: (...any) -> ...any, ...: any): (boolean, any)
	const worker = coroutine.create(callback)
	const ok, result = coroutine.resume(worker, ...)
	if not ok then
		task.spawn(error, `[StateMachine] {label} errored: {result}\n{debug.traceback(worker)}`)
		return false, nil
	end
	if coroutine.status(worker) ~= "dead" then
		const trace = debug.traceback(worker)
		pcall(task.cancel, worker)
		task.spawn(error, `[StateMachine] {label} yielded. Use state.spawn or state.delay.\n{trace}`)
		return false, nil
	end
	return true, result
end

-- A timer can be the very thing that ends the state. Roblox can't
-- cancel a thread while it's running or resuming another thread, so
-- give it a chance to yield before trying once more.
const function cancel(worker: thread)
	if coroutine.status(worker) ~= "dead" and not pcall(task.cancel, worker) then
		task.defer(function()
			if coroutine.status(worker) ~= "dead" then
				pcall(task.cancel, worker)
			end
		end)
	end
end

const function dispose(resource: any)
	if type(resource) == "thread" then
		cancel(resource)
	elseif type(resource) == "function" then
		runSync("cleanup", resource)
	else
		runSync("resource cleanup", CleanupUtil.empty, {resource})
	end
end

-- A character can start a second swing before the first hit was due.
-- Checking current() == "Attacking" would let both swings deal damage.
const function openScope(enter: (string, ...any) -> ())
	local active = true
	const connections: {RBXScriptConnection} = {}
	const pending: {[thread]: boolean} = {}
	const resources: {any} = {}
	const scope = {}

	function scope.isActive()
		return active
	end

	function scope.enter(name: string, ...: any)
		if active then
			enter(name, ...)
		end
	end

	function scope.add(resource: any)
		if not active then
			dispose(resource)
			return
		end
		table.insert(resources, resource)
	end

	-- task.spawn can run the callback all the way through destroy() before
	-- it returns. The thread needs to be in pending by then.
	const function schedule(seconds: number?, callback: (...any) -> (), ...: any)
		if not active then
			return
		end
		const worker = coroutine.create(function(...: any)
			const ok, err = pcall(callback, ...)
			pending[coroutine.running()] = nil
			if not ok then
				error(err, 0)
			end
		end)
		pending[worker] = true
		if seconds == nil then
			task.spawn(worker, ...)
		else
			task.delay(seconds, worker, ...)
		end
	end

	function scope.spawn(callback: () -> ())
		schedule(nil, callback)
	end

	function scope.delay(seconds: number, callback: () -> ())
		schedule(seconds, callback)
	end

	function scope.on(signal: RBXScriptSignal, callback: (...any) -> ())
		assert(active, "[StateMachine] Cannot connect to an expired scope")
		const connection = signal:Connect(function(...)
			schedule(nil, callback, ...)
		end)
		table.insert(connections, connection)
		return connection
	end

	-- Cleanup can fire events itself. For example, stopping an animation
	-- can fire Stopped. Disconnect our listeners before calling user code.
	const function close()
		active = false
		for _, connection in connections do
			connection:Disconnect()
		end
		table.clear(connections)
		for worker in pending do
			cancel(worker)
		end
		table.clear(pending)
		for _, resource in resources do
			dispose(resource)
		end
		table.clear(resources)
	end

	return scope, close
end

-- All three constructors use the same queue. Keeping enqueue private
-- lets wrapSource feed it updates without giving callers a way to
-- override the source.
const function build<C, V, S>(
	initialState: V,
	context: C,
	states: { [V]: State<S> },
	binRoot: { [any]: any },
	typed: boolean?
): (any, Control<V>)
	const self = {
		context = context,
		bin = CleanupUtil.nest(binRoot),
		changed = NamedSignal.new(),
	} :: any

	const queue: { QueueEntry<V> } = {}

	local currentState: V = initialState
	local entered = false
	local started = false
	local destroyed = false
	local draining = false

	local closeScope: Cleanup? = nil

	const function exit()
		const close = closeScope
		closeScope = nil
		if close then
			close()
		elseif not typed then
			CleanupUtil.empty(self.bin)
		end
	end

	-- A handler can request another state before it returns its cleanup.
	-- Let it finish registering that cleanup before we leave the state.
	const function drain()
		if draining then
			return
		end
		draining = true

		while #queue > 0 and not destroyed do
			const entry = table.remove(queue, 1) :: QueueEntry<V>
			const previous: V? = if entered then currentState else nil

			entered = true
			currentState = entry.state

			exit()
			if destroyed then
				break
			end

			-- A listener can read the new name here, but the new handler
			-- hasn't run yet. The listener can even destroy the machine.
			self.changed:Fire(entry.state, previous, table.unpack(entry.args, 1, entry.args.n))

			if destroyed then
				break
			end

			const stateFn = states[entry.state]
			if typed then
				const scope, close = openScope(self.enter)
				closeScope = close
				const ok, cleanup = runSync(tostring(entry.state), stateFn :: any, context, scope,
					table.unpack(entry.args, 1, entry.args.n))
				if not ok then
					exit()
				elseif type(cleanup) == "function" then
					scope.add(cleanup)
				elseif cleanup ~= nil then
					exit()
					task.spawn(error, "[StateMachine] Expected a cleanup function or nil")
				end
			elseif stateFn then
				runSync(tostring(entry.state), stateFn :: any, self)
			end
		end

		draining = false
	end

	const function enqueue(state: V, ...: any)
		if destroyed then
			return
		end

		if typed then
			assert(type(states[state]) == "function", `[StateMachine] Unknown state {tostring(state)}`)
		end

		-- If we're in A and B is already queued, asking for A means we
		-- want to come back after B. Only a second B is redundant.
		const tail = if #queue > 0 then queue[#queue].state else currentState
		if tail == state then
			return
		end

		table.insert(queue, { state = state, args = table.pack(...) })
		drain()
	end

	function self.getCurrentState(): V
		return currentState
	end

	-- Waiting for start() gives you time to connect to changed and
	-- capture the machine in callbacks before the first handler runs.
	function self.start(name: any, ...: any)
		if started or destroyed then
			return
		end
		if typed then
			assert(type(states[name]) == "function", `[StateMachine] Unknown initial state {tostring(name)}`)
		end
		started = true

		table.insert(queue, {
			state = if typed then name else currentState,
			args = if typed then table.pack(...) else table.pack(),
		})
		drain()
	end

	function self.destroy()
		if destroyed then
			return
		end
		destroyed = true

		-- A handler may have queued more states before calling destroy().
		-- Drop their arguments now, including any callbacks they hold.
		table.clear(queue)
		self.changed:Destroy()
		if typed then
			exit()
		end
		CleanupUtil.empty(binRoot)
	end

	const control: Control<V> = {
		enqueue = enqueue,
		isStarted = function()
			return started
		end,
	}

	return self, control
end

--[=[
	@tag Cleanup

	new
	===

	Use this when you want to change states yourself and keep each state's
	connections and tasks in a cleanup bin.

	Call `machine.start()` to run the initial handler. After that, call
	`machine.enterState(name)` to switch states. Each handler receives the
	machine as `self`. Read shared data from `self.context` and put anything
	that should stop when you leave in `self.bin`.

	When you switch states, the machine empties the bin, fires `changed`
	and runs the next handler. A state without a handler still fires
	`changed`. Asking for the same state twice in a row does nothing.

	Handlers must finish without yielding. If a handler calls `enterState`,
	it gets to finish before the next handler runs. If it raises an error,
	the machine reports it and continues with any queued requests.

	@return DriverFsm -- Call `destroy()` when you're done to empty the last bin
	    and disconnect listeners.

	@error "before start()" -- Raised if you call `enterState` before `start`.
]=]
function StateMachine.new<C, V, S>(
	initialState: V,
	context: C,
	states: { [V]: State<S> }
): DriverFsm<C, V>
	const binRoot: { [any]: any } = {}
	const self, control = build(initialState, context, states, binRoot)

	function self.enterState(state: V, ...: any)
		assert(
			control.isStarted(),
			`[StateMachine] enterState({tostring(state)}) before start()`
		)

		control.enqueue(state, ...)
	end

	return (self :: any) :: DriverFsm<C, V>
end

--[=[
	@tag Cleanup

	wrapSource
	==========

	Use this when another system decides which state you're in. For
	example, the server can start a round while the client follows
	along and removes the lobby countdown.

	`wrapSource` calls `source.get()` and subscribes to `source.changed`
	immediately. Call `start()` to run the current handler. An update
	that arrives before `start()` can already run a handler.

	Handlers use `self.context` and `self.bin` just as they do with `new`.
	Only the source can change the state. If it skips an intermediate
	value, the machine has no way to recover it.

	@param source -- Its `changed(handler)` must return a connection or a
	    function that unsubscribes the handler.
	@return FollowerFsm -- Call `destroy()` to unsubscribe and clean up the
	    current state.
]=]
function StateMachine.wrapSource<C, V, S, A...>(
	source: StateSource<V, A...>,
	context: C,
	states: { [V]: State<S> }
): FollowerFsm<C, V, A...>
	const binRoot: { [any]: any } = {}
	const self, control = build(source.get(), context, states, binRoot)

	-- If the source went A -> B -> C and only told us about C, our
	-- previous state was A even if the source reports B.
	table.insert(binRoot, source.changed(function(current: V, _previous: V?, ...: any)
		control.enqueue(current, ...)
	end))

	return (self :: any) :: FollowerFsm<C, V, A...>
end

--[=[
	@tag Cleanup

	typed
	=====

	Use `typed` when each state needs different arguments. For example,
	`machine.enter("Attacking", attack)` needs an attack, while
	`machine.enter("Idle")` needs only the name.

	In the combat example, `Moves` lists the arguments. Annotate the
	handlers with `StateMachine.States<Context, Moves>`, then create the
	machine with `StateMachine.typed<<Context, Moves>>(ctx, states)`.
	Luau checks both the calls and the handlers. See docs/state-machine.md
	for a complete combat controller.

	Call `machine.start("Idle")` to enter the first state. Each handler
	receives the shared context, a fresh scope and the arguments for that
	state. Give `state.add` any tasks and connections that should stop
	when you leave. You can also return a cleanup function.

	The helpers are optional. Use `state.spawn` to register a thread before
	it runs, `state.delay` to release finished timers as you go and
	`state.on` to track callbacks that might still be waiting on exit.

	Neither the handler nor its cleanup may yield. Asking for the same
	state twice in a row won't restart it, even if the arguments change.

	@return IMachine -- Call `destroy()` to clean up the active state and
	    discard any requests still waiting to run.

	@error "Call start before enter" -- Raised if you call `enter` before `start`.
	@error "Unknown state" -- Raised if the requested state has no handler.
]=]
function StateMachine.typed<C, M>(context: C, states: States<C, M>): IMachine<M>
	const self, control = build(nil :: any, context, states :: any, {}, true)

	function self.enter(name: string, ...: any)
		assert(control.isStarted(), "[StateMachine] Call start before enter")
		control.enqueue(name, ...)
	end

	self.current = self.getCurrentState
	return self
end

return StateMachine
