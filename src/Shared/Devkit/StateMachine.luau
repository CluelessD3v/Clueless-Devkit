--[[
	StateMachine (Shared)
	=====================
	Author: Clueless_Dev (1761758398)
	Updated: 26/12/02

	Runs one body per state, and empties that body's cleanup bin before the next
	one runs.

	Every transition runs its body, exactly once, in the order the transitions
	were decided -- `docs/adr/0004-every-transition-runs-its-body.md`. Transitions
	are queued and drained by one pump, so `enterState` from inside a body
	appends and returns rather than dispatching beneath itself: the body
	finishes, and the next state is entered after it. Nothing is skipped and
	nothing nests.

	A body is a setup function. It registers what its state owns into `self.bin`
	and returns; anything with a duration goes into the bin as a task or a
	connection for the next transition to clean up. A body that yields is a
	mistake the pump raises on, because the pump owns the thread it runs on.

	Truth lives in one of two places and the type says which. A `DriverFsm` owns
	its state and is the only thing that changes it. A `FollowerFsm` follows a
	source that owns it elsewhere -- a replica -- and cannot be driven at all. A
	caller that wants the state published to an attribute writes it from
	`changed`.

	Both constructors return the machine this module actually builds. A caller
	whose machine carries more than that -- its own verbs, a transition pack --
	names it in a cast at the call site, and the cast is checked: a machine
	widens only into one it already satisfies.
]]

const LemonSignal = require(script.Parent.Parent.Vendor.LemonSignal)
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
	changed: LemonSignal.Signal<(V, V?, A...)>,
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

type QueueEntry<V> = {
	state: V,
	args: { n: number, [number]: any },
}

type Control<V> = {
	enqueue: (state: V, ...any) -> (),
	isStarted: () -> boolean,
}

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
	binRoot: { [any]: any }
): (any, Control<V>)
	const self = {
		context = context,
		bin = CleanupUtil.nest(binRoot),
		changed = LemonSignal.new(),
	} :: any

	const queue: { QueueEntry<V> } = {}

	local currentState: V = initialState
	local entered = false
	local started = false
	local destroyed = false
	local draining = false

	--[[
		Runs one body on a thread of its own, so a yield is caught here rather
		than silently outliving the state that started it.

		The pump owns this thread. A body that parks would either stall the queue
		behind it or wake to a machine that has moved on, and a half-run body
		leaves half a bin -- some of what the state owns registered for cleanup
		and the rest of it not. Failing the transition loudly is the better of
		the two.
	]]
	const function runBody(stateFn: State<S>, state: V)
		const thread = coroutine.create(stateFn)
		const ok, err = coroutine.resume(thread, self)

		if not ok then
			task.spawn(
				error,
				`[StateMachine] {tostring(state)} errored: {err}\n{debug.traceback(thread)}`
			)

			return
		end

		if coroutine.status(thread) == "dead" then
			return
		end

		pcall(task.cancel, thread)
		task.spawn(
			error,
			`[StateMachine] {tostring(state)} yielded; a body registers into the bin and returns\n{debug.traceback(thread)}`
		)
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

			CleanupUtil.empty(self.bin)

			-- Fired before the body, so a listener reading the machine back sees
			-- the state whose body is about to start, and fired whether or not
			-- there is a body: the transition happened either way.
			self.changed:Fire(entry.state, previous, table.unpack(entry.args, 1, entry.args.n))

			const stateFn = states[entry.state]
			if stateFn then
				runBody(stateFn, entry.state)
			end
		end

		draining = false
	end

	const function enqueue(state: V, ...: any)
		if destroyed then
			return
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
	function self.start()
		if started or destroyed then
			return
		end
		started = true

		table.insert(queue, { state = currentState, args = table.pack() })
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

return StateMachine
