--!strict
--[[
	StateMachine (Shared)
	=====================
	Author: Clueless_Dev (1761758398)
	Updated: 27/01/01

	One queue runs transitions in order. A body can request another state
	without nesting the next body inside its own setup.

	Use typed for per-state payloads and scoped work. new and wrapSource
	keep the original self.bin contract for drivers and followers.
]]

const NamedSignal = require(script.Parent.NamedSignal)
const CleanupUtil = require(script.Parent.CleanupUtil)

const StateMachine = {}

-- `A...` is what a transition carries past the state itself: a cause, a reason,
-- whatever was decided at the point the transition was asked for. It rides the
-- queue entry and comes back out of `changed` in dequeue order, which is the
-- only place it can be read in the order the transitions actually happened.
--
-- Usage:
--   type QuestFsm = StateMachine.FollowerFsm<QuestCtx, StateName>
export type FollowerFsm<C, V, A... = ()> = {
	context: C,
	bin: { [any]: any },
	changed: NamedSignal.GenericSignal<(V, V?, A...)>,
	getCurrentState: () -> V,
	start: () -> (),
	destroy: () -> (),
}

-- A machine the caller drives. Written as an intersection rather than a second
-- record so the two cannot drift: `enterState` is the whole of the difference.
-- Safe as one precisely because `FollowerFsm` has no `enterState` of its own --
-- intersecting a second onto a record that already has one makes the field an
-- overload set, and every call against it ambiguous.
--
-- Usage:
--   type CombatFsm = StateMachine.DriverFsm<CombatCtx, StateName, TransitionCause?>
export type DriverFsm<C, V, A... = ()> = FollowerFsm<C, V, A...> & {
	enterState: (state: V, A...) -> (),
}

-- One state's body, named by the machine it is handed.
--
-- `S` is whatever the caller says its machine is, which is what lets a body be
-- written against a machine carrying more than this module builds. It names the
-- machine the bodies agree on, and is not what the constructors return.
--
-- Usage:
--   type GameStateMachine = StateMachine.DriverFsm<GameFsmCtx, StateName>
--   local onMatch: StateMachine.State<GameStateMachine>
export type State<S> = (self: S) -> ()

-- Adapter for state that already belongs to another owner, such as a replica.
-- `changed` must hand back something the bin can clean up: a connection, or a
-- function. Whatever it passes past `previous` rides through to the machine's
-- own `changed`.
export type StateSource<V, A... = ()> = {
	get: () -> V,
	changed: (handler: (current: V, previous: V?, A...) -> ()) -> any,
}

-- Each field is a payload signature. Prepending the literal key gives one
-- overload per state. A union of keys and a union of payloads lose that pairing.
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

-- Derive the body parameters from the same signature. A variadic return
-- allows ordinary functions with no return as well as an exit callback.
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

export type IScope<M> = {
	enter: Enter<M>,
	isActive: () -> boolean,
	add: (resource: Instance | RBXScriptConnection | thread | Cleanup | CleanupUtil.RCleanupBin) -> (),
	on: (signal: RBXScriptSignal, callback: (...any) -> ()) -> RBXScriptConnection,
	spawn: (callback: () -> ()) -> (),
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

-- Run setup and teardown without ever parking the queue. A bad disposer
-- must not prevent the remaining resources from being released.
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

-- A callback may transition its own machine. Roblox cannot cancel the
-- current thread or a running parent. Retry once when that stack unwinds.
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

-- One scope per entry, including A -> B -> A. Checking the name alone
-- would let callbacks from the first A mutate the second visit.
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

	-- Register before scheduling. spawn can run immediately, yield, or
	-- destroy its own machine before task.spawn returns.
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

--[[
	Builds the parts every machine has and hands back the machine alongside the
	handles a constructor needs to feed it.

	`enqueue` is the only way into the queue. What a constructor puts in front of
	it -- a public `enterState`, a subscription to somebody else's source -- is
	the whole of what makes the machine a driver or a follower.
]]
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

	--[[
		Drains the queue.

		A re-entrant call returns straight away, which is what turns a transition
		from inside a body into an append rather than a dispatch beneath it: the
		body finishes, and the loop picks the next entry up. The destroyed check
		is on the loop rather than around it, so a body that destroys the machine
		takes the rest of the queue with it.
	]]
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

			-- Fired before the body, so a listener reading the machine back sees
			-- the state whose body is about to start, and fired whether or not
			-- there is a body: the transition happened either way.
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

		-- Compared against the tail rather than the running state, so a burst
		-- decides its own no-ops: `A -> B -> A` is three transitions, and only a
		-- repeat of what was last asked for is nothing.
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

	--[[
		Runs the initial state's body.

		Separate from construction because a body running inside the constructor
		runs before the caller has finished wiring the machine it is being handed,
		and several callers hold that machine in an upvalue their bodies read
		back. `start()` is where they say the wiring is done.
	]]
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

		-- Cleared rather than drained: what is queued was decided for a machine
		-- that was still running.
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
	new(initialState, context, states)
	=================================

	Creates a machine that owns its own state. Nothing changes it but
	`enterState`, and every call to that runs the new state's body before the
	call returns -- including calls made from inside a body, which are queued and
	run in the order they were asked for once the body that asked finishes.

	Params:
		- initialState (V)
			The state the machine starts in. Its body does not run until
			`start()`.
		- context (C)
			Arbitrary data every body reads through `self.context`. Useful for
			sharing references such as a player or a frame.
		- states ({[V]: State<S>})
			Table mapping each state to the body that runs on entering it. A
			state with no body is entered and announced like any other, it simply
			has nothing to run. The type it names is the machine its bodies are
			written against, which may carry more than this constructor returns.

	Behaviour:
		- Every transition runs its body exactly once, in the order transitions
		  were decided. None is skipped and none nests.
		- On each transition the previous body's bin is emptied, `changed` fires,
		  and then the new body runs.
		- Transitioning to the state last asked for is a no-op.
		- A body must not yield; one that does raises and its thread is cancelled.
		- A body that errors is reported and the queue keeps draining.
		- There is no automatic destroy -- call `destroy()` when the owning
		  context shuts down.

	Errors:
		- `enterState` before `start()`.

	Returns:
		- fsm (DriverFsm<C, V>)
			The machine. A caller whose machine carries transition arguments or
			verbs of its own casts it to that type at the call site.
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
	wrapSource(source, context, states)
	==================================

	Creates a machine that follows state owned somewhere else, and runs a body
	each time that source reports a new one. Use it when truth already lives in a
	system this machine has no business writing -- a replica is the case it
	exists for.

	The machine cannot be driven: there is no `enterState`, and the source owner
	is the only thing that moves it. What the machine owns is the lifecycle
	around what the source says, not the saying of it.

	Params:
		- source (StateSource<V, A...>)
			`get()` for the current state and `changed(handler)` for later ones.
			`changed` must return something bin-compatible, such as a connection
			or a cleanup function.
		- context (C)
			Arbitrary data every body reads through `self.context`.
		- states ({[V]: State<S>})
			Table mapping each state to the body that runs on entering it, named
			by the machine those bodies are written against, as `new` describes.

	Behaviour:
		- Every state the source reports runs its body, in the order reported. A
		  source that delivers several in one frame -- remotes firing together --
		  runs all of them.
		- What the source coalesced before the machine saw it is gone: a mutable
		  cell holds a value, not a sequence.
		- Otherwise as `new`: bin emptied, `changed` fired, body run, no nesting.

	Returns:
		- fsm (FollowerFsm<C, V, A...>)
			The machine, carrying whatever the source reports past `previous`.
]=]
function StateMachine.wrapSource<C, V, S, A...>(
	source: StateSource<V, A...>,
	context: C,
	states: { [V]: State<S> }
): FollowerFsm<C, V, A...>
	const binRoot: { [any]: any } = {}
	const self, control = build(source.get(), context, states, binRoot)

	-- The source's own `previous` is dropped. This machine reports the
	-- transition *it* made, and if the source coalesced two of them upstream the
	-- state it names as previous is one this machine was never in.
	table.insert(binRoot, source.changed(function(current: V, _previous: V?, ...: any)
		control.enqueue(current, ...)
	end))

	return (self :: any) :: FollowerFsm<C, V, A...>
end

--[=[
	@tag Cleanup

	typed
	=====

	Declare a record of payload signatures and annotate the handler table with
	`States<Context, Moves>`. Call `StateMachine.typed<<Context, Moves>>(ctx, states)`
	and supply the initial name and payload to `start`. See docs/state-machine.md.

	Setup and returned cleanup must finish synchronously. Use the entry's
	`on`, `spawn`, `delay` and `add` for work that should stop on exit.
	Repeated requests for the same state are ignored even with new arguments.
	An untyped caller is responsible for validating payloads at runtime.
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
