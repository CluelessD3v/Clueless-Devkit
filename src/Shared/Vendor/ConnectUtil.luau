
local CollectionService = game:GetService 'CollectionService'
local Players = game:GetService 'Players'
local StarterPlayer = game:GetService 'StarterPlayer'

local StarterCharacter = StarterPlayer:FindFirstChild 'StarterCharacter'

export type Table = { [any]: any }
export type Source<T> = {
	get: () -> T,
	changed: (handler: (current: T, previous: T) -> ()) -> any,
}
export type Observable<T> = {
	Value: T,
	Changed: { Connect: (any, (T, T?) -> ()) -> any },
}

local Module = {}

local function onPlayerTouched(callback: (other: BasePart, player: Player, character: Model, humanoid: Humanoid?) -> ())
	return function(otherPart: BasePart)
		local otherPlayer, otherCharacter, humanoid = Module.getPlayerFromPart(otherPart)
		if otherPlayer and otherCharacter then
			callback(otherPart, otherPlayer, otherCharacter, humanoid)
		end
	end
end

--[=[
	If the part is a character part, returns the player who owns that part, that player's character, and the character's humanoid (if present).
]=]
function Module.getPlayerFromPart(part: BasePart): (Player?, Model?, Humanoid?)
	local character = part:FindFirstAncestorWhichIsA 'Model'
	if not character then
		return nil, nil, nil
	end

	local player = Players:GetPlayerFromCharacter(character)
	if not player then
		return nil, nil, nil
	end

	local humanoid = character:FindFirstChildWhichIsA 'Humanoid'

	return player, character, humanoid
end

--[=[
	Listens for Touched on the part.
	`callback` is called only when the part is touched by a character.
]=]
function Module.playerTouched(
	part: BasePart,
	callback: (other: BasePart, player: Player, character: Model, humanoid: Humanoid?) -> ()
)
	return part.Touched:Connect(onPlayerTouched(callback))
end

--[=[
	Listens for TouchEnded on the part.
	`callback` is called only when the part is touched by a character.
]=]
function Module.playerTouchEnded(
	part: BasePart,
	callback: (other: BasePart, player: Player, character: Model, humanoid: Humanoid?) -> ()
)
	return part.TouchEnded:Connect(onPlayerTouched(callback))
end

--[=[
	Listens for the ClickDetector being clicked.
	`callback` is called only when clicked by a player whose character has an alive humanoid.
]=]
function Module.clicked(detector: ClickDetector, callback: (player: Player, character: Model, humanoid: Humanoid) -> ())
	local parent = detector.Parent
	if not parent then
		error(`Trying to connect to a ClickDetector {detector:GetFullName()} without a parent!`)
	end

	return detector.MouseClick:Connect(function(player)
		local character = player.Character
		if not character then
			return
		end

		local head = character:FindFirstChild 'Head' :: BasePart
		if not head then
			return
		end

		local humanoid = character:FindFirstChildWhichIsA 'Humanoid'
		if not humanoid or humanoid.Health <= 0 or humanoid:GetState() == Enum.HumanoidStateType.Dead then
			return
		end

		callback(player, character, humanoid)
	end)
end

--[=[
	Resumes the thread after all passed signals, tweens, sounds, animations, signals, and functions are called, fired, or finished.
	Call `coroutine.yield()` after calling this function to yield the thread, and wait for this to resume it again.
]=]
function Module.resumeAfterAll(
	...: RBXScriptSignal | Tween | Sound | AnimationTrack | (
	) -> ()
	| {
		Once: ((any, () -> ()) -> { Disconnect: (any) -> () })?,
		Connect: (any, () -> ()) -> { Disconnect: (any) -> () },
	}
)
	local args = { ... }
	local count = #args
	local currentThread = coroutine.running()

	local function tryResume()
		count -= 1
		if count == 0 then
			task.spawn(currentThread)
		end
	end

	local connections = {} :: { any }

	for i, v in args do
		if type(v) == 'function' then
			continue
		elseif type(v) == 'table' then
			if v.Once then
				connections[i] = v:Once(tryResume)
			else
				local connection
				connection = v:Connect(function()
					connection:Disconnect()
					tryResume()
				end)
			end
		elseif typeof(v) == 'RBXScriptSignal' then
			connections[i] = v:Once(tryResume)
		elseif v:IsA 'Tween' then
			connections[i] = v.Completed:Once(tryResume)
		elseif v:IsA 'Sound' then
			connections[i] = v.Ended:Once(tryResume)
		elseif v:IsA 'AnimationTrack' then
			connections[i] = v.Ended:Once(tryResume)
		else
			connections[i] = v:Once(tryResume)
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
			v:Play()
		end
	end

	return table.unpack(connections)
end

--[=[
	Resumes the thread after the first passed signals, tweens, sounds, animations, signals, and functions are called, fired, or finished.
	Call `coroutine.yield()` after calling this function to yield the thread, and wait for this to resume it again.
]=]
function Module.resumeAfterFirst(
	...: RBXScriptSignal | Tween | Sound | AnimationTrack | (
	) -> ()
	| {
		Once: ((any, () -> ()) -> { Disconnect: (any) -> () })?,
		Connect: (any, () -> ()) -> { Disconnect: (any) -> () },
	}
)
	local args = { ... }

	local currentThread = coroutine.running()
	local function tryResume()
		task.spawn(currentThread)
	end

	local connections = {} :: { any }

	for i, v in args do
		if type(v) == 'function' then
			continue
		elseif type(v) == 'table' then
			if v.Once then
				connections[i] = v:Once(tryResume)
			else
				local connection
				connection = v:Connect(function()
					connection:Disconnect()
					tryResume()
				end)
			end
		elseif typeof(v) == 'RBXScriptSignal' then
			connections[i] = v:Once(tryResume)
		elseif v:IsA 'Tween' then
			connections[i] = v.Completed:Once(tryResume)
		elseif v:IsA 'Sound' then
			connections[i] = v.Ended:Once(tryResume)
		elseif v:IsA 'AnimationTrack' then
			connections[i] = v.Ended:Once(tryResume)
		else
			connections[i] = v:Once(tryResume)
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
			v:Play()
		end
	end

	return table.unpack(connections)
end

--[=[
	Calls `added` when a player is added, and calls `removing` when a player is removing.
	Players already in the game are each handed to `added` in their own thread, the same
	as `PlayerAdded` would, so a yielding `added` holds up neither the caller nor the rest.
	If `added` is specified, returns the `PlayerAdded` connection as the first return value.
	If `removing` is specified, returns the `PlayerRemoving` connection as the second return value.
]=]
function Module.player(added: (Player) -> ()?, removing: (Player) -> ()?): (RBXScriptConnection?, RBXScriptConnection?)
	local removingConnection: RBXScriptConnection?
	if removing then
		removingConnection = Players.PlayerRemoving:Connect(removing)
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
	Yields until each child instance in the `prefab` Model is present in the character.
	If `prefab` is not passed, uses the `StarterPlayer.StarterCharacter` if present.
	Will error if the passed character doesn't belong to a player.
]=]
function Module.yieldUntilAppearanceLoaded(character: Model, prefab: Model?)
	local player = Players:GetPlayerFromCharacter(character)
	if not player then
		error(
			`{if typeof(character) == 'Instance' then character:GetFullName() else tostring(character)} is not a character of any Player!`
		)
	end

	local characterPrefab = prefab or StarterCharacter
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

function Module.yieldUntilSignalFires(signal: RBXScriptSignal, timeout: number?, expected: any): ...any?
	timeout = timeout or 5
	local elapsed = 0
	local result = nil
	local c = signal:Once(function(...)
		result = ...
	end)

	while result or elapsed <= (timeout :: number) do
		local dt = task.wait()
		elapsed += dt
	end

	c:Disconnect()
	
	return result
end

--[=[
	Calls `added` whenever the player's character appearance has loaded, and calls `removing` whenever the player's character is being removed.
	If `added` is specified, returns the `CharacterAdded` connection as the first return value.
	If `removing` is specified, returns the `CharacterRemoving` connection as the second return value.
]=]
function Module.appearance(
	player: Player,
	added: (character: Model, player: Player) -> ()?,
	removing: (character: Model, player: Player) -> ()?
)
	local removingConnection: RBXScriptConnection?
	if removing then
		removingConnection = player.CharacterRemoving:Connect(function(character)
			removing(character, player)
		end)
	end

	local addedConnection: RBXScriptConnection?
	if added then
		local function callAdded(character)
			Module.yieldUntilAppearanceLoaded(character)
			added(character, player)
		end

		addedConnection = player.CharacterAdded:Connect(callAdded)

		local character = player.Character
		if character then
			callAdded(character)
		end
	end

	return addedConnection, removingConnection
end

--[=[
	Calls `added` whenever the player's character is added, and calls `removing` whenever the player's character is being removed.
	If `added` is specified, returns the `CharacterAdded` connection as the first return value.
	If `removing` is specified, returns the `CharacterRemoving` connection as the second return value.
]=]
function Module.character(
	player: Player,
	added: (character: Model, player: Player) -> ()?,
	removing: (character: Model, player: Player) -> ()?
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

		local character = player.Character
		if character then
			added(character, player)
		end
	end

	return addedConnection, removingConnection
end

--[=[
	Calls `added` once a Humanoid exists under the character, and calls `removing` *once* when either the Humanoid dies or is removed.
	If `removing` is provided, returns the removed and death connections in order.
	Will error if the passed character doesn't belong to a player.
]=]
function Module.humanoid(
	character: Model,
	added: (humanoid: Humanoid, character: Model, player: Player) -> ()?,
	removing: (humanoid: Humanoid, character: Model, player: Player) -> ()?
): (RBXScriptConnection?, RBXScriptConnection?)
	local player = Players:GetPlayerFromCharacter(character)
	if not player then
		error(
			`{if typeof(character) == 'Instance' then character:GetFullName() else tostring(character)} is not a character of any Player!`
		)
	end

	local humanoid = character:WaitForChild 'Humanoid' :: Humanoid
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
	Listens for a tag being added to and removed from instances.
	The `added` callback is called with every tagged instance immediately.
	If `added` is specified, returns the `InstanceAdded` connection as the first return value.
	If `removing` is specified, returns the `InstanceRemoved` connection as the second return value.
]=]
function Module.tag(tag: string, added: (Instance) -> ()?, removed: (Instance) -> ()?)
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
	Listens for players being added to and removed from teams.
	The `added` callback is called with every player in the team immediately.
	If `added` is specified, returns the `InstanceAdded` connection as the first return value.
	If `removing` is specified, returns the `InstanceRemoved` connection as the second return value.
]=]
function Module.team(team: Team, added: (Player) -> ()?, removed: (Player) -> ()?)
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
	Listens for the specified tag being added to and removed from the instance.
	Unless `skip` is true, fires one callback immediately based on current state:
	`added` if the instance is already tagged, `removed` if it is not.
	If `added` is specified, returns the `InstanceAdded` connection as the first return value.
	If `removing` is specified, returns the `InstanceRemoved` connection as the second return value.
]=]
function Module.tagInstance(instance: Instance, tag: string, added: (Instance) -> ()?, removed: (Instance) -> ()?, skip: boolean?)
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
	Listens for children being added to and removed from the instance.
	The `added` callback is called immediately for all children of the instance.
	If `added` is specified, returns the `InstanceAdded` connection as the first return value.
	If `removing` is specified, returns the `InstanceRemoved` connection as the second return value.
]=]
function Module.child(parent: Instance, added: (child: Instance) -> ()?, removed: (child: Instance) -> ()?)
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
	Listens for descendants being added to and removed from the instance.
	The `added` callback is called immediately for all children of the instance.
	If `added` is specified, returns the `InstanceAdded` connection as the first return value.
	If `removing` is specified, returns the `InstanceRemoved` connection as the second return value.
]=]
function Module.descendant(ancestor: Instance, added: (descendant: Instance) -> ()?, removed: (descendant: Instance) -> ()?)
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
	Listens for the specified property being changed on the instance.
	The value from the last time the property was changed is passed to the callback.
	The callback is called with the current value immediately (passing the current value for the old one), unless `skip` is set to true.
]=]
function Module.propertyChanged<T>(instance: Instance, property: string, callback: (new: T, old: T) -> (), skip: boolean?)
	const instanceProperties = instance :: any
	local old = instanceProperties[property] :: T
	local connection = instance:GetPropertyChangedSignal(property):Connect(function()
		local new = instanceProperties[property] :: T
		callback(new, old)
		old = new
	end)
	if not skip then
		callback(old, old)
	end
	return connection
end

--[=[
	Listens for the specified attribute being changed on the instance.
	The value from the last time the attribute was changed is passed to the callback.
	The callback is called with the current value immediately (passing the current value for the old one), unless `skip` is set to true.
]=]
function Module.attributeChanged(
	instance: Instance,
	attribute: string,
	callback: (new: any, old: any) -> (),
	skip: boolean?
)
	local old = instance:GetAttribute(attribute)
	local connection = instance:GetAttributeChangedSignal(attribute):Connect(function()
		local new = instance:GetAttribute(attribute)
		callback(new, old)
		old = new
	end)
	if not skip then
		callback(old, old)
	end
	return connection
end

--[=[
	Listens for any attribute being changed on the instance.
	The value from the last time an attribute was changed is passed to the callback.
	The callback is called with the current value of every attribute immediately (passing the current value for the old one), unless `skip` is set to true.
]=]
function Module.anyAttributeChanged(
	instance: Instance,
	callback: (attribute: string, new: any, old: any) -> (),
	skip: boolean?
)
	local old = {}
	for attribute, value in instance:GetAttributes() do
		old[attribute] = value
	end

	local connection = instance.AttributeChanged:Connect(function(attribute)
		local new = instance:GetAttribute(attribute)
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
	Listens for the Value instance being changed.
	The value from the last time the `Changed` event fired is passed to the callback.
	The callback is called with the current value immediately (passing the current value for the old one), unless `skip` is set to true.
]=]
function Module.valueChanged<T>(instance: ValueBase, callback: (new: T, old: T) -> (), skip: boolean?)
	local old = (instance :: any).Value :: T
	local connection = instance.Changed:Connect(function(new: any)
		callback(new, old)
		old = new
	end)

	if not skip then
		callback(old, old)
	end
	return connection
end

--[=[
	Listens for a generic source changing.
	The source must expose `get()` for the current value and `changed(callback)` for future transitions.
	The callback is called with the current value immediately (passing the current value for the old one), unless `skip` is set to true.
]=]
function Module.sourceChanged<T>(source: Source<T>, callback: (new: T, old: T) -> (), skip: boolean?)
	const cleanup = source.changed(callback)
	assert(cleanup ~= nil, '[ConnectUtil] source.changed must return a bin-compatible cleanup')

	if not skip then
		const current = source.get()
		callback(current, current)
	end

	return cleanup
end

--[=[
	Disconnects the connection.
]=]
local function disconnect(connection: any)
	if
		typeof(connection) == 'RBXScriptConnection'
		or type(connection) == 'table' and type(connection.Disconnect) == 'function'
	then
		const disconnectableConnection = connection :: RBXScriptConnection
		disconnectableConnection:Disconnect()
	elseif typeof(connection) == 'thread' then
		if connection == coroutine.running() then
			task.defer(task.cancel, connection)
		else
			pcall(function()
				task.cancel(connection)
			end)
		end
	elseif typeof(connection) == 'Instance' then
		if connection:IsA 'Tween' then
			connection:Pause()
		end
		if connection:IsA 'AnimationTrack' then
			connection:Stop()
		end
		pcall(connection.Destroy, connection)
	elseif typeof(connection) == 'function' then
		connection()
	end
end

--[=[
	Recursively disconnects all connections in the table. Removes all entries except for nested tables.
	Warning: If the table contains a yielding function, this function will yield!
]=]
function Module.clean(connections: Table)
	for key, connection in connections do
		if type(connection) == 'table' and type(connection.Disconnect) ~= 'function' then
			Module.clean(connection)
		else
			disconnect(connection)
			connections[key] = nil
		end
	end
end

--[=[
	Similar to `clean`, but removes nested tables.
	Warning: If the table contains a yielding function, this function will yield!
]=]
function Module.empty(connections: Table)
	Module.clean(connections)
	table.clear(connections)
end

--[=[
	Calls `clean` on the value at the specified keys. Does nothing if the value is nil.
	Does not remove the connection if it's a nested table.
	Warning: If the table contains a yielding function, this function will yield!
]=]
function Module.cleanKeys(connections: Table, ...: any)
	-- Type ... as generic so user code gets a warning when it doesn't specify the parameter
	-- However, don't give the `connections` table an indexer of `[T]`, since that screws with
	-- the type inference of tables passed to this function

	-- Walked by index rather than iterated: table.pack also carries an `n` field,
	-- and generalized iteration hands that count over as if it were a key, which
	-- cleans whatever the caller happens to be holding at that array position.
	const keys = table.pack(...)
	for index = 1, keys.n do
		const key: any = keys[index]
		local connection = connections[key]
		if type(connection) == 'table' and type(connection.Disconnect) ~= 'function' then
			Module.clean(connection)
		elseif connection then
			disconnect(connection)
			connections[key] = nil
		end
	end
end

--[=[
	Similar to `cleanKeys`, but removes the connection regardless of if it's a nested table.
	Warning: If the table contains a yielding function, this function will yield!
]=]
function Module.emptyKeys(connections: Table, ...: any)
	Module.cleanKeys(connections, ...)

	const keys = table.pack(...)
	for index = 1, keys.n do
		connections[keys[index]] = nil
	end
end

--[=[
	Create and add a new connection table to a pre-existing one. The created
	table will be removed from the parent table when cleaned up.
]=]
function Module.extend(connections: Table): Table
	local newConnections = {}

	connections[newConnections] = newConnections
	table.insert(newConnections, function()
		connections[newConnections] = nil
	end)

	return newConnections
end

--[=[
	Create and add a new connection table to a pre-existing one.
]=]
function Module.nest(connections: Table, key: any?): Table
	local newConnections = {}
	if key then
		connections[key] = newConnections
	else		
		table.insert(connections, newConnections)
	end
	return newConnections
end


--[=[
	Listens for a duck-typed observable's value changing.
	The observable must expose a `Value` field and a `Changed` signal that fires with (new, old).
	The callback is called immediately with the current value (passing nil for old), unless `skip` is true.
]=]
function Module.observableChanged<T>(
	observable: Observable<T>,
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
	Observes a generic source and passes a fresh cleanup bin to every transition.
	This is for callbacks that create per-state connections, tasks, animations, or other lifecycle.
]=]
function Module.observeSource<T>(source: Source<T>, callback: (bin: { any }, new: T, old: T) -> ())
	const bin = {}
	const stateBin = Module.nest(bin)
	table.insert(bin, Module.sourceChanged(source, function(curr: T, prev: T)
		Module.empty(stateBin)
		callback(stateBin, curr, prev)
	end))

	return function()
		Module.empty(bin)
	end
end

--[=[
	Observes a ValueObject and passes a fresh cleanup bin to every value change.
	This is for callbacks that create per-state connections, tasks, animations, or other lifecycle.
]=]
function Module.observeValue<T>(objectValue: ValueBase, callback: (bin: { any }, new: T, old: T) -> ())
	const bin = {}
	const stateBin = Module.nest(bin)
	table.insert(bin, Module.valueChanged(objectValue, function(curr: T, prev: T)
		Module.empty(stateBin)
		callback(stateBin, curr, prev)
	end))

	return function()
		Module.empty(bin)
	end
end

--[=[
	Observes an Instance attribute and passes a fresh cleanup bin to every attribute change.
	This is for callbacks that create per-state connections, tasks, animations, or other lifecycle.
]=]
function Module.observeAttribute<T>(instance: Instance, attribute: string, callback: (bin: { any }, new: T, old: T) -> ())
	const bin = {}
	const stateBin = Module.nest(bin)
	table.insert(bin, Module.attributeChanged(instance, attribute, function(curr: T, prev: T)
		Module.empty(stateBin)
		callback(stateBin, curr, prev)
	end))

	return function()
		Module.empty(bin)
	end
end

--[=[
	Observes a duck-typed Observable and passes a fresh cleanup bin to every value change.
	This is the Observable shorthand for the same scoped-bin observer pattern.
]=]
function Module.observeObservable<T>(observable: Observable<T>, callback: (bin: { any }, new: T, old: T?) -> ())
	const bin = {}
	const stateBin = Module.nest(bin)
	table.insert(bin, Module.observableChanged(observable, function(curr: T, prev: T?)
		Module.empty(stateBin)
		callback(stateBin, curr, prev)
	end))

	return function()
		Module.empty(bin)
	end
end


return Module
