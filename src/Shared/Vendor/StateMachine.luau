--!strict
--[=[
	StateMachine
	============

	Runs a different block of code depending on what “state” a game object is in,
	and automatically cleans up the previous block whenever the state changes.

	A state is just a value (string, number, etc.) stored on a Roblox instance —
	either as an attribute (`:GetAttribute`) or a ValueObject (`.Value`). When
	that value changes, StateMachine calls the handler you registered for the new
	state. Before it does, it empties a cleanup table (“bin”) so any connections,
	loops, or tasks the previous handler created are discarded automatically.

	Also exposes stand-alone listeners (`attributeChanged`, `valueChanged`,
	`stateChanged`) that give the same automatic cleanup to code that reacts to
	changes from the outside, without owning a state machine.
]=]

local LemonSignal = require(script.Parent.LemonSignal)
local ConnectUtil = require(script.Parent.ConnectUtil)
local Observable = require(script.Parent.Observable)

local StateMachine = {}

type BindableType<A...> = {
	Connect: (self: BindableType<A...>, fn: (A...) -> ()) -> RBXScriptConnection,
}

export type Fsm<C, V> = {
	context: C,
	previousState: V?,
	bin: { [any]: any },
	changed: LemonSignal.Signal<any, V, V>,
	enterState: (state: V) -> (),
	getCurrentState: () -> V,
	destroy: () -> (),
}


-- Single-param convenience alias — pass the Fsm type directly.
-- Both self.context and self.previousState are fully typed.
--
-- Usage:
--   type GameStateMachine = StateMachineUtil.Fsm<GameFsmCtx, StateName>
--   local onMatch: StateMachineUtil.State<GameStateMachine>
export type State<T> = (self:(T)) -> ()

export type ValueObject =
	BoolValue
| IntValue
| NumberValue
| StringValue
| ObjectValue
| BrickColorValue
| Color3Value
| CFrameValue
| Vector3Value

local function makeFsm<C, V>(context: C, binRoot: { [any]: any }): Fsm<C, V>
	return {
		context = context,
		bin = ConnectUtil.nest(binRoot),
		changed = LemonSignal.new(),
	} :: any
end

local function bindTransitions<C, V>(
	self: Fsm<C, V>,
	binRoot: { [any]: any },
	getStateFn: (state: V) -> State<Fsm<C, V>>?,
	onChangedConnect: (handler: (current: V, previous: V) -> ()) -> any,
	skipInit: boolean
)
	local function runState(current: V, previous: V)
		ConnectUtil.empty(self.bin)
		local stateFn = getStateFn(current)
		if not stateFn then
			return
		end

		self.previousState = previous
		self.changed:Fire(self, current, previous)

		table.insert(self.bin, task.defer(function()
			stateFn(self)
		end))
	end

	-- Hook state changes
	table.insert(binRoot, onChangedConnect(function(current: V, previous: V)
		runState(current, previous)
	end))


	-- Provide destroy that also cancels the pending task
	local destroyed = false
	function self.destroy()
		if destroyed then
			return
		end
		destroyed = true
		ConnectUtil.empty(binRoot)
	end
end

--[=[
	wrapValue(value, context, states, enterStateNow?)
	===============================================

	Watches a Roblox ValueObject and runs a different handler each time its
	`.Value` changes. Before running the new handler, any connections or tasks
	created by the previous handler are cleaned up automatically.

	Params:
		- value (ValueObject)
			A Roblox value instance (e.g. StringValue, IntValue) whose `.Value`
			property represents the current state.
		- context (C)
			Arbitrary data you want available inside every handler, accessed via
			`self.context`. Useful for sharing references (e.g. a player, a UI frame).
		- states ({[V]: (self) -> ()})
			Table mapping each possible state value to the function that should run
			when the machine enters that state. Unknown values are silently ignored.
		- enterStateNow (true?) [optional]
			Pass `true` to run the handler for the current `.Value` immediately.
			Omit to only start reacting on the next change.

	Behavior:
		- On each `.Value` change, cleans up the previous handler’s bin, then runs
		  the new handler in a deferred task (next frame).
		- If the state changes again before the deferred task fires, that task is
		  cancelled — the skipped handler never runs.
		- Fires `self.changed(self, current, previous)` just before entering the new state.
		- Destroys itself automatically when `value` is destroyed.
		
	Returns:
		- fsm (Fsm<C, V>)
			Has:
				- enterState(state)    -> sets value.Value to trigger a transition
				- getCurrentState()    -> returns the current value.Value
				- changed              -> signal fired on every valid transition
				- destroy()            -> stops listening and cleans everything up
]=]
function StateMachine.wrapValue<C, V>(
	value: ValueObject,
	context: C,
	states: { [any & V]: State<Fsm<C, V>> },
	enterStateNow: true?
): Fsm<C, V>
	local binRoot: { [any]: any } = {}
	local self = makeFsm(context, binRoot) :: Fsm<C, V>

	function self.enterState(state: V)
		(value :: any).Value = state
	end

	function self.getCurrentState(): V
		return ((value :: any).Value :: any) :: V
	end

	local function getState(state: V): State<Fsm<C, V>>?
		return states[state]
	end

	bindTransitions(
		self,
		binRoot,
		getState,
		function(handler: (current: V, previous: V) -> ())
			-- Vendor.connectUtil.valueChanged's skipInit is inverted in your usage,
			-- keep the same behavior: pass "not enterStateNow".
			return ConnectUtil.valueChanged(value, handler, not enterStateNow)
		end,
		not enterStateNow
	)

	table.insert(binRoot, value.Destroying:Connect(function()
		self.destroy()
	end))

	return self
end


--[=[
	wrapAttribute(source, attribute, context, states, enterStateNow?)
	================================================================

	Watches a custom attribute on any Roblox Instance and runs a different
	handler each time that attribute's value changes. Before running the new
	handler, any connections or tasks created by the previous handler are
	cleaned up automatically.

	This is the attribute-based counterpart to `wrapValue`: instead of a
	dedicated ValueObject, the state lives as an attribute (`:GetAttribute` /
	`:SetAttribute`) directly on the instance you already have.

	Params:
		- source (Instance)
			The instance that owns the attribute (e.g. a player, a part, GameState).
		- attribute (string)
			Name of the attribute whose value represents the current state.
		- context (C)
			Arbitrary data you want available inside every handler, accessed via
			`self.context`. Useful for sharing references (e.g. a player, a UI frame).
		- states ({[V]: (self) -> ()})
			Table mapping each possible state value to the function that should run
			when the machine enters that state. Unknown values are silently ignored.
		- enterStateNow (true?) [optional]
			Pass `true` to run the handler for the current attribute value immediately.
			Omit to only start reacting on the next change.

	Behavior:
		- On each attribute change, cleans up the previous handler's bin, then runs
		  the new handler in a deferred task (next frame).
		- If the state changes again before the deferred task fires, that task is
		  cancelled — the skipped handler never runs.
		- Fires `self.changed(self, current, previous)` just before entering the new state.
		- Destroys itself automatically when `source` is destroyed.

	Returns:
		- fsm (Fsm<C, V>)
			Has:
				- enterState(state)    -> calls source:SetAttribute(attribute, state)
				- getCurrentState()    -> returns source:GetAttribute(attribute)
				- changed              -> signal fired on every valid transition
				- destroy()            -> stops listening and cleans everything up
]=]

function StateMachine.wrapAttribute<C, V>(
	source: Instance,
	attribute: string,
	context: C,
	states: { [any & V]: State<Fsm<C, V>> },
	enterStateNow: true?
): Fsm<C, V>
	local binRoot: { [any]: any } = {}
	local self = makeFsm(context, binRoot) :: Fsm<C, V>

	function self.enterState(state: V)
		source:SetAttribute(attribute, state)
	end

	function self.getCurrentState(): V
		return (source:GetAttribute(attribute) :: any) :: V
	end

	local function getState(state: V): State<Fsm<C, V>>?
		return states[state]
	end

	bindTransitions(
		self,
		binRoot,
		getState,
		function(handler: (current: V, previous: V) -> ())
			return ConnectUtil.attributeChanged(source, attribute, handler, not enterStateNow)
		end,
		not enterStateNow
	)

	table.insert(binRoot, source.Destroying:Connect(function()
		self.destroy()
	end))

	return self
end


--[=[
	new(initialState, context, states, enterStateNow?)
	==================================================

	Creates a standalone state machine that is not tied to any Roblox instance.
	You control all transitions yourself by calling `enterState`. Like the other
	constructors, it automatically cleans up the previous handler's connections
	and tasks each time the state changes.

	Use this when there is no natural Roblox instance to hang the state on, or
	when you want to drive transitions purely from code rather than attribute/value
	changes.

	Params:
		- initialState (V)
			The state the machine starts in.
		- context (C)
			Arbitrary data you want available inside every handler, accessed via
			`self.context`. Useful for sharing references (e.g. a player, a UI frame).
		- states ({[V]: (self) -> ()})
			Table mapping each possible state value to the function that should run
			when the machine enters that state. Unknown values are silently ignored.
		- enterStateNow (true?) [optional]
			Pass `true` to run the handler for `initialState` immediately on creation.
			Omit to wait for the first explicit `enterState` call.

	Behavior:
		- Transitioning to the state the machine is already in is a no-op (no re-entry).
		- On each transition, cleans up the previous handler's bin, then runs
		  the new handler in a deferred task (next frame).
		- Fires `self.changed(self, current, previous)` just before entering the new state.
		- There is no automatic destroy — call `fsm.destroy()` manually when done.

	Returns:
		- fsm (Fsm<C, V>)
			Has:
				- enterState(state)    -> transitions to a new state
				- getCurrentState()    -> returns the current state value
				- changed              -> signal fired on every valid transition
				- destroy()            -> stops listening and cleans everything up
]=]
function StateMachine.new<C, V>(
	initialState: V,
	context: C,
	states: { [any & V]: State<Fsm<C, V>> },
	enterStateNow: true?
): Fsm<C, V>
	local binRoot: { [any]: any } = {}
	local self = makeFsm(context, binRoot) :: Fsm<C, V>

	local obs = Observable.new(initialState, nil, true) -- skip initial Changed fire

	function self.enterState(state: V)
		obs.Value = state
	end

	function self.getCurrentState(): V
		return (obs.Value :: any) :: V
	end

	bindTransitions(
		self,
		binRoot,
		function(state: V): State<Fsm<C, V>>?
			return states[state]
		end,
		function(handler: (current: V, previous: V) -> ())
			local conn = obs.Changed:Connect(function(new: any, old: any)
				handler(new, old)
			end)
			if enterStateNow then
				handler(obs.Value :: any, obs.Value :: any)
			end
			return function()
				conn:Disconnect()
			end
		end,
		not enterStateNow
	)

	table.insert(binRoot, function()
		obs:Destroy()
	end)

	return self
end


--[=[
	stateChanged(fsm, callback, skip?)
	===================================

	Reacts to a state machine's transitions from the outside — useful when your
	code lives in a different module and does not own the state machine itself.

	Each time the state machine transitions, `callback` receives a fresh cleanup
	table (`bin`) along with the new and previous state values. Whatever you put
	into `bin` (connections, threads, cleanup functions) is discarded automatically
	before `callback` is called again on the next transition. This means you never
	have to manually track what to clean up between state changes.

	By default `callback` is called once immediately with the machine's current
	state so your code is in sync from the start. Pass `skip = true` to suppress
	that initial call.

	Params:
		- fsm      (Fsm<any, V>)                        The state machine to observe.
		- callback ((bin: {any}, new: V, old: V) -> ())
		           Called on every transition. `bin` is emptied before each call.
		- skip     (boolean?) [optional]                Pass `true` to skip the
		           immediate call on registration.

	Returns: `() -> ()` — call this function to stop listening and clean up.
]=]
function StateMachine.stateChanged<V>(
	fsm: Fsm<any, V>,
	callback: (bin: {any}, new: V, old: V) -> (),
	skip: boolean?
)
	local bin = {}
	local stateBin = ConnectUtil.nest(bin)

	table.insert(bin, fsm.changed:Connect(function(_self: any, current: V, previous: V)
		ConnectUtil.empty(stateBin)
		callback(stateBin, current, previous)
	end))

	if not skip then
		local current = fsm.getCurrentState()
		callback(stateBin, current, current)
	end

	return function()
		ConnectUtil.empty(bin)
	end
end


--[=[
	attributeChanged(instance, attribute, callback, skip?)
	=======================================================

	Reacts to an Instance attribute changing, with automatic cleanup between
	changes. Use this instead of a raw `AttributeChanged` connection when
	the callback itself creates connections or loops that need to be torn down
	the next time the attribute changes.

	Each time the attribute changes, `callback` receives a fresh cleanup table
	(`bin`) along with the new and previous values. Whatever you put into `bin`
	(connections, threads, cleanup functions) is discarded automatically before
	`callback` fires again. This means you never have to manually track what to
	clean up between changes.

	By default `callback` is called once immediately with the current value so
	your code is in sync from the start. Pass `skip = true` to suppress that
	initial call.

	Params:
		- instance  (Instance)
		- attribute (string)      Name of the attribute to watch.
		- callback  ((bin: {any}, new: T, old: T) -> ())
		            Called on every change. `bin` is emptied before each call.
		- skip      (boolean?) [optional]   Pass `true` to skip the immediate call
		            on registration.

	Returns: `() -> ()` — call this function to stop listening and clean up.
]=]
function StateMachine.attributeChanged<T>(
	instance: Instance,
	attribute: string,
	callback: (bin: {any}, new: T, old: T) -> (),
	skip: boolean?
)
	local bin = {}
	local stateBin = ConnectUtil.nest(bin)

	table.insert(bin, ConnectUtil.attributeChanged(instance, attribute, function(curr: T, prev: T)
		ConnectUtil.empty(stateBin)
		callback(stateBin, curr, prev)
	end, skip))

	return function()
		ConnectUtil.empty(bin)
	end
end


--[=[
	valueChanged(value, callback, skip?)
	=====================================

	Reacts to a Roblox ValueObject's `.Value` changing, with automatic cleanup
	between changes. Use this instead of a raw `Changed` connection when the
	callback itself creates connections or loops that need to be torn down the
	next time the value changes.

	Each time `.Value` changes, `callback` receives a fresh cleanup table (`bin`)
	along with the new and previous values. Whatever you put into `bin`
	(connections, threads, cleanup functions) is discarded automatically before
	`callback` fires again. This means you never have to manually track what to
	clean up between changes.

	By default `callback` is called once immediately with the current value so
	your code is in sync from the start. Pass `skip = true` to suppress that
	initial call.

	Params:
		- value    (ValueObject)   A Roblox value instance (e.g. StringValue, IntValue).
		- callback ((bin: {any}, new: T, old: T) -> ())
		           Called on every change. `bin` is emptied before each call.
		- skip     (boolean?) [optional]   Pass `true` to skip the immediate call
		           on registration.

	Returns: `() -> ()` — call this function to stop listening and clean up.
]=]
function StateMachine.valueChanged<T>(
	value: ValueObject,
	callback: (bin: {any}, new: T, old: T) -> (),
	skip: boolean?
)
	local bin = {}
	local stateBin = ConnectUtil.nest(bin)

	table.insert(bin, ConnectUtil.valueChanged(value, function(curr: T, prev: T)
		ConnectUtil.empty(stateBin)
		callback(stateBin, curr, prev)
	end, skip))

	return function()
		ConnectUtil.empty(bin)
	end
end


return StateMachine
