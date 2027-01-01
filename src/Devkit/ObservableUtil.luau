--!strict
--[[
    ObservableUtil (Shared)
    =======================
    Author: Clueless_Dev (1761758398)
    Updated: 27/01/01

    Compatibility API for games that own individual connections or stop
    functions. New code can pass a bin directly to Observable.Lifecycle
    or Observable.Reactive. See docs/reactivity.md for migration examples.
]]

const Players = game:GetService("Players")
const CollectionService = game:GetService("CollectionService")
const CleanupUtil = require(script.Parent.CleanupUtil)
const Changed = require(script.Parent.Observable.Listeners)
const Util = require(script.Parent.Observable.Util)
const Reactive = require(script.Parent.Observable.Reactive)
const Scope = require(script.Parent.Observable.Scope)
type Bin = CleanupUtil.RCleanupBin
export type ISource<T> = Changed.ISource<T>
export type IObservable<T> = Changed.IObservable<T>

const ObservableUtil = {
    getPlayerFromPart = Util.getPlayerFromPart,
    playerTouched = Util.playerTouched,
    playerTouchEnded = Util.playerTouchEnded,
    clicked = Util.clicked,
    yieldUntilAppearanceLoaded = Util.yieldUntilAppearanceLoaded,
    yieldUntilSignalFires = Util.yieldUntilSignalFires,
    propertyChanged = Changed.propertyChanged,
    attributeChanged = Changed.attributeChanged,
    anyAttributeChanged = Changed.anyAttributeChanged,
    valueChanged = Changed.valueChanged,
    sourceChanged = Changed.sourceChanged,
    observableChanged = Changed.observableChanged,
}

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

function ObservableUtil.observeSource<T>(source: ISource<T>, callback: (bin: Bin, new: T, old: T) -> ())
    const owner: Bin = {}
    Reactive.observeSource(owner, source, callback)
    return function()
        CleanupUtil.empty(owner)
    end
end

function ObservableUtil.observeValue<T>(objectValue: ValueBase, callback: (bin: Bin, new: T, old: T) -> ())
    const owner: Bin = {}
    Reactive.observeValue(owner, objectValue, callback)
    return function()
        CleanupUtil.empty(owner)
    end
end

function ObservableUtil.observeAttribute<T>(instance: Instance, attribute: string, callback: (bin: Bin, new: T, old: T) -> ())
    const owner: Bin = {}
    Reactive.observeAttribute(owner, instance, attribute, callback)
    return function()
        CleanupUtil.empty(owner)
    end
end

function ObservableUtil.observeObservable<T>(observable: IObservable<T>, callback: (bin: Bin, new: T, old: T?) -> ())
    const owner: Bin = {}
    Scope.bind(owner, function(track, active)
        const mount = Scope.items(track, active)
        track(Changed.observableChanged(observable, function(current: T, previous: T?)
            mount(1, true, function(bin)
                callback(bin, current, previous)
            end)
        end))
    end)
    return function()
        CleanupUtil.empty(owner)
    end
end

return ObservableUtil
