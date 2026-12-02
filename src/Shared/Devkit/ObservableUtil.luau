--!strict
--[[
    ObservableUtil (Shared)
    =======================
    Author: Clueless_Dev (1761758398)
    Updated: 26/12/02

    React to changes in Roblox instances or values supplied by your own
    systems. Change listeners deliver the current value during registration
    unless skip is true, then keep listening until you disconnect them.

    When a callback creates resources that belong to the current value, use
    an observe* function. It passes a reusable bin into the callback and
    empties that bin before the next value is delivered. Store its returned
    cleanup function in the owning feature's bin to end the whole observation.

    Player, character, collection, input, and wait helpers live here too.
    Their initial callbacks and cleanup ownership are documented individually.
    CleanupUtil owns disposal; this module owns subscriptions and observation.
]]

const CleanupUtil = require(script.Parent.CleanupUtil)

const CollectionService = game:GetService 'CollectionService'
const Players = game:GetService 'Players'
const StarterPlayer = game:GetService 'StarterPlayer'

const StarterCharacter = StarterPlayer:FindFirstChild 'StarterCharacter'

export type ISource<T> = {
	get: () -> T,
	changed: (handler: (current: T, previous: T) -> ()) -> any,
}
export type IObservable<T> = {
	Value: T,
	Changed: { Connect: (any, (T, T?) -> ()) -> any },
}

type CompletionSignal = {
	Once: ((any, () -> ()) -> { Disconnect: (any) -> () })?,
	Connect: (any, () -> ()) -> { Disconnect: (any) -> () },
}

const ObservableUtil = {}

--[=[
	@private

	onPlayerTouched
	===============

	Touched and TouchEnded share the same character resolution and filtering.
	Keep that filtering consistent while preserving the originating part.
]=]
const function onPlayerTouched(callback: (other: BasePart, player: Player, character: Model, humanoid: Humanoid?) -> ())
	return function(otherPart: BasePart)
		const otherPlayer, otherCharacter, humanoid = ObservableUtil.getPlayerFromPart(otherPart)
		if otherPlayer and otherCharacter then
			callback(otherPart, otherPlayer, otherCharacter, humanoid)
		end
	end
end

--[=[
	getPlayerFromPart
	=================

	Resolve the nearest ancestor Model as a player character. A non-character
	part returns three nil values; an unresolved Humanoid does not discard an
	otherwise valid player and character.
]=]
function ObservableUtil.getPlayerFromPart(part: BasePart): (Player?, Model?, Humanoid?)
	const character = part:FindFirstAncestorWhichIsA 'Model'
	if not character then
		return nil, nil, nil
	end

	const player = Players:GetPlayerFromCharacter(character)
	if not player then
		return nil, nil, nil
	end

	const humanoid = character:FindFirstChildWhichIsA 'Humanoid'

	return player, character, humanoid
end

--[=[
	playerTouched
	=============

	Subscribe to touches made by player character parts. The callback receives
	the touching part, player, character, and an optional Humanoid.
	Non-player touches are ignored; registration does not invoke the callback.

	@return RBXScriptConnection -- Caller owns disconnection.
]=]
function ObservableUtil.playerTouched(
	part: BasePart,
	callback: (other: BasePart, player: Player, character: Model, humanoid: Humanoid?) -> ()
)
	return part.Touched:Connect(onPlayerTouched(callback))
end

--[=[
	playerTouchEnded
	================

	Subscribe to ended touches made by player character parts. Non-player
	parts are ignored; registration does not invoke the callback.

	@return RBXScriptConnection -- Caller owns disconnection.
]=]
function ObservableUtil.playerTouchEnded(
	part: BasePart,
	callback: (other: BasePart, player: Player, character: Model, humanoid: Humanoid?) -> ()
)
	return part.TouchEnded:Connect(onPlayerTouched(callback))
end

--[=[
	clicked
	=======

	Listen for clicks from players whose character has a Head and a living
	Humanoid. Clicks without that character state are ignored.
	This filter does not replace server-side gameplay validation.

	@return RBXScriptConnection -- Caller owns disconnection.

	@error "UnparentedDetector" -- The ClickDetector must have a parent.
]=]
function ObservableUtil.clicked(detector: ClickDetector, callback: (player: Player, character: Model, humanoid: Humanoid) -> ())
	const parent = detector.Parent
	if not parent then
		error(`Trying to connect to a ClickDetector {detector:GetFullName()} without a parent!`)
	end

	return detector.MouseClick:Connect(function(player)
		const character = player.Character
		if not character then
			return
		end

		const head = character:FindFirstChild 'Head' :: BasePart
		if not head then
			return
		end

		const humanoid = character:FindFirstChildWhichIsA 'Humanoid'
		if not humanoid or humanoid.Health <= 0 or humanoid:GetState() == Enum.HumanoidStateType.Dead then
			return
		end

		callback(player, character, humanoid)
	end)
end

--[=[
	resumeAfterAll
	==============

	Register completion listeners, defer function inputs, and play supplied
	tweens, sounds, and animation tracks. The caller must coroutine.yield()
	immediately afterward so the final completion can resume it.

	An empty input list never resumes the caller. If an input cannot finish,
	the caller remains suspended. A custom signal without Once disconnects its
	listener when it fires; that fallback listener is not included in the returns.

	@return ...any -- Connections and deferred threads by input position. Store
	    returned handles for teardown; sparse entries retain the legacy unpack
	    behavior and may omit later handles.
]=]
function ObservableUtil.resumeAfterAll(
	...: RBXScriptSignal | Tween | Sound | AnimationTrack | (
	) -> ()
	| CompletionSignal
)
	const args = { ... }
	local count = #args
	const currentThread = coroutine.running()

	const function tryResume()
		count -= 1
		if count == 0 then
			task.spawn(currentThread)
		end
	end

	const connections = {} :: { any }

	for i, v in args do
		if type(v) == 'function' then
			continue
		elseif type(v) == 'table' then
			const signal = v :: CompletionSignal
			if signal.Once then
				connections[i] = signal:Once(tryResume)
			else
				local connection
				connection = signal:Connect(function()
					(connection :: { Disconnect: (any) -> () }):Disconnect()
					tryResume()
				end)
			end
		elseif typeof(v) == 'RBXScriptSignal' then
			connections[i] = (v :: any):Once(tryResume)
		elseif v:IsA 'Tween' then
			connections[i] = v.Completed:Once(tryResume)
		elseif v:IsA 'Sound' then
			connections[i] = v.Ended:Once(tryResume)
		elseif v:IsA 'AnimationTrack' then
			connections[i] = v.Ended:Once(tryResume)
		else
			connections[i] = (v :: any):Once(tryResume)
		end
	end

	for i, v in args do
		if type(v) == 'table' or typeof(v) == 'RBXScriptSignal' then
			continue
		elseif type(v) == 'function' then
			connections[i] = task.defer(function()
				v()
				tryResume()
			end)
		else
			(v :: any):Play()
		end
	end

	return table.unpack(connections)
end

--[=[
	resumeAfterFirst
	================

	Register completion listeners, defer function inputs, and play supplied
	tweens, sounds, and animation tracks. The caller must coroutine.yield()
	immediately after registration.

	The legacy implementation leaves the other inputs active. Later completions
	can attempt to resume the same thread again. A custom signal without Once
	disconnects on firing, but its fallback listener is not returned.

	@return ...any -- Connections and deferred threads by input position. The
	    caller owns returned handles; sparse returns may omit later handles.
]=]
function ObservableUtil.resumeAfterFirst(
	...: RBXScriptSignal | Tween | Sound | AnimationTrack | (
	) -> ()
	| CompletionSignal
)
	const args = { ... }

	const currentThread = coroutine.running()
	const function tryResume()
		task.spawn(currentThread)
	end

	const connections = {} :: { any }

	for i, v in args do
		if type(v) == 'function' then
			continue
		elseif type(v) == 'table' then
			const signal = v :: CompletionSignal
			if signal.Once then
				connections[i] = signal:Once(tryResume)
			else
				local connection
				connection = signal:Connect(function()
					(connection :: { Disconnect: (any) -> () }):Disconnect()
					tryResume()
				end)
			end
		elseif typeof(v) == 'RBXScriptSignal' then
			connections[i] = (v :: any):Once(tryResume)
		elseif v:IsA 'Tween' then
			connections[i] = v.Completed:Once(tryResume)
		elseif v:IsA 'Sound' then
			connections[i] = v.Ended:Once(tryResume)
		elseif v:IsA 'AnimationTrack' then
			connections[i] = v.Ended:Once(tryResume)
		else
			connections[i] = (v :: any):Once(tryResume)
		end
	end

	for i, v in args do
		if type(v) == 'table' or typeof(v) == 'RBXScriptSignal' then
			continue
		elseif type(v) == 'function' then
			connections[i] = task.defer(function()
				v()
				tryResume()
			end)
		else
			(v :: any):Play()
		end
	end

	return table.unpack(connections)
end

--[=[
	player
	======

	Subscribe to players joining and leaving. Existing players are delivered
	to added in separate tasks, so one yielding callback does not block the others.
	Disconnecting the returned signals does not cancel already-started callbacks.

	@return RBXScriptConnection?, RBXScriptConnection? -- Added and removing
	    connections, in that order. Caller owns both.
]=]
function ObservableUtil.player(added: ((Player) -> ())?, removing: ((Player) -> ())?): (RBXScriptConnection?, RBXScriptConnection?)
	local removingConnection: RBXScriptConnection?
	if removing then
		removingConnection = Players.PlayerRemoving:Connect(removing :: any)
	end

	local addedConnection: RBXScriptConnection?
	if added then
		addedConnection = Players.PlayerAdded:Connect(added)
		for _, player in Players:GetPlayers() do
			task.spawn(added, player)
		end
	end

	return addedConnection, removingConnection
end

--[=[
	@yields

	yieldUntilAppearanceLoaded
	==========================

	Wait for the character's expected appearance. When a prefab is supplied
	or StarterCharacter exists, wait for each of its direct child names.
	Otherwise wait for CharacterAppearanceLoaded if appearance is not loaded yet.

	There is no timeout. The caller owns the waiting thread.

	@param prefab -- Overrides the StarterCharacter captured when this module loads.

	@error "MissingPlayer" -- The character must belong to a Player.
]=]
function ObservableUtil.yieldUntilAppearanceLoaded(character: Model, prefab: Model?)
	const player = Players:GetPlayerFromCharacter(character)
	if not player then
		error(
			`{if typeof(character) == 'Instance' then character:GetFullName() else tostring(character)} is not a character of any Player!`
		)
	end

	const characterPrefab = prefab or StarterCharacter
	if characterPrefab then
		for _, child in characterPrefab:GetChildren() do
			character:WaitForChild(child.Name)
		end
		return
	end

	if not player:HasAppearanceLoaded() then
		player.CharacterAppearanceLoaded:Wait()
	end
end

--[=[
	@yields

	yieldUntilSignalFires
	=====================

	Legacy polling wait retained with its existing completion behavior.
	It captures only the first signal argument. A truthy result keeps the loop
	running; nil, false, or no firing reaches the timeout. The listener is
	disconnected only when the function returns normally.

	@param timeout -- Defaults to five seconds; polling can overshoot this value.
	@param expected -- Retained for compatibility; currently unused.
	@return ...any? -- Only the captured first argument is returned.
]=]
function ObservableUtil.yieldUntilSignalFires(signal: RBXScriptSignal, timeout: number?, expected: any): ...any?
	timeout = timeout or 5
	local elapsed = 0
	local result = nil
	const c = signal:Once(function(...)
		result = ...
	end)

	while result or elapsed <= (timeout :: number) do
		const dt = task.wait()
		elapsed += dt
	end

	c:Disconnect()

	return result
end

--[=[
	@yields

	appearance
	==========

	Subscribe to a player's characters after their appearance loads, and to
	character removal. An existing character is processed inline, which may yield.
	Disconnecting the signals does not cancel an already-waiting callback.

	@return RBXScriptConnection?, RBXScriptConnection? -- CharacterAdded and
	    CharacterRemoving connections, in that order. Caller owns both.
]=]
function ObservableUtil.appearance(
	player: Player,
	added: ((character: Model, player: Player) -> ())?,
	removing: ((character: Model, player: Player) -> ())?
)
	local removingConnection: RBXScriptConnection?
	if removing then
		removingConnection = player.CharacterRemoving:Connect(function(character)
			removing(character, player)
		end)
	end

	local addedConnection: RBXScriptConnection?
	if added then
		const function callAdded(character)
			ObservableUtil.yieldUntilAppearanceLoaded(character)
			added(character, player)
		end

		addedConnection = player.CharacterAdded:Connect(callAdded)

		const character = player.Character
		if character then
			callAdded(character)
		end
	end

	return addedConnection, removingConnection
end

--[=[
	character
	=========

	Subscribe to character addition and removal. If a character already exists,
	added runs inline during registration and may yield with the caller.
	Already-running callbacks continue after the signals are disconnected.

	@return RBXScriptConnection?, RBXScriptConnection? -- Added and removing
	    connections, in that order. Caller owns both.
]=]
function ObservableUtil.character(
	player: Player,
	added: ((character: Model, player: Player) -> ())?,
	removing: ((character: Model, player: Player) -> ())?
): (RBXScriptConnection?, RBXScriptConnection?)
	local removingConnection: RBXScriptConnection?
	if removing then
		removingConnection = player.CharacterRemoving:Connect(function(character)
			removing(character, player)
		end)
	end

	local addedConnection: RBXScriptConnection?
	if added then
		addedConnection = player.CharacterAdded:Connect(function(character)
			added(character, player)
		end)

		const character = player.Character
		if character then
			added(character, player)
		end
	end

	return addedConnection, removingConnection
end

--[=[
	@yields

	humanoid
	========

	Wait for the character's Humanoid and deliver it to added inline.
	Call removing once when the Humanoid dies or leaves the character;
	either event disconnects both removal listeners.

	@return RBXScriptConnection?, RBXScriptConnection? -- Ancestry and death
	    connections, in that order. Caller owns both until removal fires.

	@error "MissingPlayer" -- The character must belong to a Player.
]=]
function ObservableUtil.humanoid(
	character: Model,
	added: ((humanoid: Humanoid, character: Model, player: Player) -> ())?,
	removing: ((humanoid: Humanoid, character: Model, player: Player) -> ())?
): (RBXScriptConnection?, RBXScriptConnection?)
	const player = Players:GetPlayerFromCharacter(character)
	if not player then
		error(
			`{if typeof(character) == 'Instance' then character:GetFullName() else tostring(character)} is not a character of any Player!`
		)
	end

	const humanoid = character:WaitForChild 'Humanoid' :: Humanoid
	if added then
		added(humanoid, character, player)
	end

	local diedConnection: RBXScriptConnection?, removedConnection: RBXScriptConnection?
	if removing then
		diedConnection = humanoid.Died:Once(function()
			const activeRemovedConnection = removedConnection :: RBXScriptConnection
			activeRemovedConnection:Disconnect()
			removing(humanoid, character, player)
		end)

		--? Not using the parent parameter because humanoid.Parent == workspace.My_Character, but parent == workspace. Terrible, I don't know why this happens.
		removedConnection = humanoid.AncestryChanged:Connect(function()
			if humanoid.Parent ~= character then
				const activeDiedConnection = diedConnection :: RBXScriptConnection
				const activeRemovedConnection = removedConnection :: RBXScriptConnection
				activeDiedConnection:Disconnect()
				activeRemovedConnection:Disconnect()
				removing(humanoid, character, player)
			end
		end)
	end

	return removedConnection, diedConnection
end

--[=[
	tag
	===

	Listen for a tag across instances. Existing tagged instances are delivered
	to added inline after subscribing. The callbacks can yield with the caller
	during that initial delivery.

	@return RBXScriptConnection?, RBXScriptConnection? -- Added and removed
	    connections, in that order. Caller owns both.
]=]
function ObservableUtil.tag(tag: string, added: ((Instance) -> ())?, removed: ((Instance) -> ())?)
	local removedConnection: RBXScriptConnection? = nil
	if removed then
		removedConnection = CollectionService:GetInstanceRemovedSignal(tag):Connect(removed)
	end

	local addedConnection: RBXScriptConnection? = nil
	if added then
		addedConnection = CollectionService:GetInstanceAddedSignal(tag):Connect(added)
		for _, tagged in CollectionService:GetTagged(tag) do
			added(tagged)
		end
	end

	return addedConnection, removedConnection
end

--[=[
	team
	====

	Listen for players joining or leaving a Team. Existing members are delivered
	to added inline after subscribing.

	@return RBXScriptConnection?, RBXScriptConnection? -- Added and removed
	    connections, in that order. Caller owns both.
]=]
function ObservableUtil.team(team: Team, added: ((Player) -> ())?, removed: ((Player) -> ())?)
	local removedConnection: RBXScriptConnection? = nil
	if removed then
		removedConnection = team.PlayerRemoved:Connect(removed)
	end

	local addedConnection: RBXScriptConnection? = nil
	if added then
		addedConnection = team.PlayerAdded:Connect(added)
		for _, player in team:GetPlayers() do
			added(player :: Player)
		end
	end

	return addedConnection, removedConnection
end

--[=[
	tagInstance
	===========

	Observe a tag on one instance. Unless skip is true, registration invokes
	added if the instance has the tag, or removed if it does not.

	@return RBXScriptConnection?, RBXScriptConnection? -- Added and removed
	    connections, in that order. Caller owns both.
]=]
function ObservableUtil.tagInstance(instance: Instance, tag: string, added: ((Instance) -> ())?, removed: ((Instance) -> ())?, skip: boolean?)
	local removedConnection: RBXScriptConnection?
	if removed then
		removedConnection = CollectionService:GetInstanceRemovedSignal(tag):Connect(function(other)
			if other == instance then
				removed(instance)
			end
		end)
	end

	local addedConnection: RBXScriptConnection?
	if added then
		addedConnection = CollectionService:GetInstanceAddedSignal(tag):Connect(function(other)
			if other == instance then
				added(instance)
			end
		end)
	end

	if not skip then
		if instance:HasTag(tag) then
			if added then added(instance) end
		else
			if removed then removed(instance) end
		end
	end

	return addedConnection, removedConnection
end

--[=[
	child
	=====

	Deliver existing direct children to added inline, then subscribe to additions
	and removals. Initial callbacks run before subscription; changes made during
	that delivery are not replayed.

	@return RBXScriptConnection?, RBXScriptConnection? -- Added and removed
	    connections, in that order. Caller owns both.
]=]
function ObservableUtil.child(parent: Instance, added: ((child: Instance) -> ())?, removed: ((child: Instance) -> ())?)
	local addedConnection: RBXScriptConnection?, removedConnection: RBXScriptConnection?
	if added then
		for _, child in parent:GetChildren() do
			added(child)
		end
		addedConnection = parent.ChildAdded:Connect(added)
	end

	if removed then
		removedConnection = parent.ChildRemoved:Connect(removed)
	end

	return addedConnection, removedConnection
end

--[=[
	descendant
	==========

	Deliver existing descendants to added inline, then subscribe to additions
	and removals. Initial callbacks run before subscription; changes made during
	that delivery are not replayed.

	@return RBXScriptConnection?, RBXScriptConnection? -- Added and removing
	    connections, in that order. Caller owns both.
]=]
function ObservableUtil.descendant(ancestor: Instance, added: ((descendant: Instance) -> ())?, removed: ((descendant: Instance) -> ())?)
	local addedConnection: RBXScriptConnection?, removedConnection: RBXScriptConnection?
	if added then
		for _, descendant in ancestor:GetDescendants() do
			added(descendant)
		end
		addedConnection = ancestor.DescendantAdded:Connect(added)
	end

	if removed then
		removedConnection = ancestor.DescendantRemoving:Connect(removed)
	end

	return addedConnection, removedConnection
end

--[=[
	propertyChanged
	===============

	Subscribe to one property and track its previous value. Unless skip is true,
	registration invokes the callback inline with the current value in both slots.

	@param property -- Must name a readable property of the supplied instance.
	@return RBXScriptConnection -- Caller owns disconnection.
]=]
function ObservableUtil.propertyChanged<T>(instance: Instance, property: string, callback: (new: T, old: T) -> (), skip: boolean?)
	const instanceProperties = instance :: any
	local old = instanceProperties[property] :: T
	const connection = instance:GetPropertyChangedSignal(property):Connect(function()
		const new = instanceProperties[property] :: T
		callback(new, old)
		old = new
	end)
	if not skip then
		callback(old, old)
	end
	return connection
end

--[=[
	@tag Attribute

	attributeChanged
	================

	Subscribe to one attribute and track its previous value. Unless skip is true,
	registration invokes the callback inline with the current value in both slots.
	A missing or removed attribute is delivered as nil.

	@return RBXScriptConnection -- Caller owns disconnection.
]=]
function ObservableUtil.attributeChanged(
	instance: Instance,
	attribute: string,
	callback: (new: any, old: any) -> (),
	skip: boolean?
)
	local old = instance:GetAttribute(attribute)
	const connection = instance:GetAttributeChangedSignal(attribute):Connect(function()
		const new = instance:GetAttribute(attribute)
		callback(new, old)
		old = new
	end)
	if not skip then
		callback(old, old)
	end
	return connection
end

--[=[
	@tag Attribute

	anyAttributeChanged
	===================

	Track all attributes, delivering the attribute name with its new and previous
	values. Unless skip is true, existing attributes are delivered inline during
	registration with the same value in both slots. Removed attributes deliver nil.

	@return RBXScriptConnection -- Caller owns disconnection.
]=]
function ObservableUtil.anyAttributeChanged(
	instance: Instance,
	callback: (attribute: string, new: any, old: any) -> (),
	skip: boolean?
)
	const old = {}
	for attribute, value in instance:GetAttributes() do
		old[attribute] = value
	end

	const connection = instance.AttributeChanged:Connect(function(attribute)
		const new = instance:GetAttribute(attribute)
		callback(attribute, new, old[attribute])
		old[attribute] = new
	end)

	if not skip then
		for attribute, value in instance:GetAttributes() do
			callback(attribute, value, old[attribute])
		end
	end

	return connection
end

--[=[
	@tag ValueObject

	valueChanged
	============

	Subscribe to a ValueObject and track its previous Value. Unless skip is true,
	registration invokes the callback inline with the current value in both slots.

	@return RBXScriptConnection -- Caller owns disconnection.
]=]
function ObservableUtil.valueChanged<T>(instance: ValueBase, callback: (new: T, old: T) -> (), skip: boolean?)
	local old = (instance :: any).Value :: T
	const connection = instance.Changed:Connect(function(new: any)
		callback(new, old)
		old = new
	end)

	if not skip then
		callback(old, old)
	end
	return connection
end

--[=[
	sourceChanged
	=============

	Subscribe through source.changed, then read source.get for the initial
	delivery unless skip is true. That initial callback receives the current
	value in both slots; subsequent values are supplied by the source.

	@return any -- Cleanup handle supplied by source.changed; caller owns it.

	@error "MissingCleanup" -- source.changed must return a non-nil cleanup handle.
]=]
function ObservableUtil.sourceChanged<T>(source: ISource<T>, callback: (new: T, old: T) -> (), skip: boolean?)
	const cleanup = source.changed(callback)
	assert(cleanup ~= nil, '[ObservableUtil] source.changed must return a bin-compatible cleanup')

	if not skip then
		const current = source.get()
		callback(current, current)
	end

	return cleanup
end

--[=[
	observableChanged
	=================

	Subscribe to Changed on an object exposing Value. Unless skip is true,
	registration delivers Value inline with nil as the previous value.
	Later new and previous values are forwarded from the observable's signal.

	@return any -- Connection returned by Changed:Connect; caller owns it.
]=]
function ObservableUtil.observableChanged<T>(
	observable: IObservable<T>,
	callback:   (new: T, old: T?) -> (),
	skip:       boolean?
)
	const conn = observable.Changed:Connect(function(new: T, old: T?)
		callback(new, old)
	end)
	if not skip then
		callback(observable.Value, nil)
	end
	return conn
end

--[=[
	@tag Cleanup

	observeSource
	=============

	Observe a source whose callback owns resources for the current value.
	The callback runs immediately with the same current and previous value.
	Before each later call, CleanupUtil empties the previous callback's bin.
	The bin table is reused; put only resources owned by this observation in it.

	@return () -> () -- Caller-owned cleanup; ends the subscription and empties
	    the state bin. Cleanup callbacks can yield or raise.
]=]
function ObservableUtil.observeSource<T>(source: ISource<T>, callback: (bin: CleanupUtil.RCleanupBin, new: T, old: T) -> ())
	const bin = {}
	const stateBin = CleanupUtil.nest(bin)
	table.insert(bin, ObservableUtil.sourceChanged(source, function(curr: T, prev: T)
		CleanupUtil.empty(stateBin)
		callback(stateBin, curr, prev)
	end))

	return function()
		CleanupUtil.empty(bin)
	end
end

--[=[
	@tag Cleanup
	@tag ValueObject

	observeValue
	============

	Observe a ValueObject with a bin for the resources created by each callback.
	The callback runs immediately with the same current and previous value.
	CleanupUtil empties the bin before every later delivery, reusing its table.

	@return () -> () -- Caller-owned cleanup; disconnects the listener and cleans
	    the current value's resources. Cleanup callbacks can yield or raise.
]=]
function ObservableUtil.observeValue<T>(objectValue: ValueBase, callback: (bin: CleanupUtil.RCleanupBin, new: T, old: T) -> ())
	const bin = {}
	const stateBin = CleanupUtil.nest(bin)
	table.insert(bin, ObservableUtil.valueChanged(objectValue, function(curr: T, prev: T)
		CleanupUtil.empty(stateBin)
		callback(stateBin, curr, prev)
	end))

	return function()
		CleanupUtil.empty(bin)
	end
end

--[=[
	@tag Cleanup
	@tag Attribute

	observeAttribute
	================

	Observe an attribute with a bin for the resources created by each callback.
	The callback runs immediately, including when the attribute is absent.
	CleanupUtil empties the bin before every later delivery, reusing its table.
	The initial previous value equals the current value.

	@return () -> () -- Caller-owned cleanup; disconnects the listener and cleans
	    the current value's resources. Cleanup callbacks can yield or raise.
]=]
function ObservableUtil.observeAttribute<T>(instance: Instance, attribute: string, callback: (bin: CleanupUtil.RCleanupBin, new: T, old: T) -> ())
	const bin = {}
	const stateBin = CleanupUtil.nest(bin)
	table.insert(bin, ObservableUtil.attributeChanged(instance, attribute, function(curr: T, prev: T)
		CleanupUtil.empty(stateBin)
		callback(stateBin, curr, prev)
	end))

	return function()
		CleanupUtil.empty(bin)
	end
end

--[=[
	@tag Cleanup

	observeObservable
	=================

	Observe an object exposing Value and Changed, with a bin for each callback's
	resources. The callback runs immediately with nil as its previous value.
	CleanupUtil empties the bin before later deliveries, reusing its table.

	@return () -> () -- Caller-owned cleanup; disconnects the listener and cleans
	    the current value's resources. Cleanup callbacks can yield or raise.
]=]
function ObservableUtil.observeObservable<T>(observable: IObservable<T>, callback: (bin: CleanupUtil.RCleanupBin, new: T, old: T?) -> ())
	const bin = {}
	const stateBin = CleanupUtil.nest(bin)
	table.insert(bin, ObservableUtil.observableChanged(observable, function(curr: T, prev: T?)
		CleanupUtil.empty(stateBin)
		callback(stateBin, curr, prev)
	end))

	return function()
		CleanupUtil.empty(bin)
	end
end


return ObservableUtil
