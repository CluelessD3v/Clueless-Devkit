--!strict
--[[
    Util (Shared)
    =============
    Author: Clueless_Dev (1761758398)
    Updated: 27/01/01

    Helpers for player interaction and waiting on Roblox signals.
]]

const Players = game:GetService("Players")
const StarterCharacter = game:GetService("StarterPlayer"):FindFirstChild("StarterCharacter")

const Util = {}

--[=[
    @private

    onPlayerTouched
    ===============

    Touched and TouchEnded share the same character resolution and filtering.
    Keep that filtering consistent while preserving the originating part.
]=]
const function onPlayerTouched(callback: (other: BasePart, player: Player, character: Model, humanoid: Humanoid?) -> ())
    return function(otherPart: BasePart)
        const otherPlayer, otherCharacter, humanoid = Util.getPlayerFromPart(otherPart)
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
function Util.getPlayerFromPart(part: BasePart): (Player?, Model?, Humanoid?)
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
function Util.playerTouched(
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
function Util.playerTouchEnded(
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
function Util.clicked(detector: ClickDetector, callback: (player: Player, character: Model, humanoid: Humanoid) -> ())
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
function Util.yieldUntilAppearanceLoaded(character: Model, prefab: Model?)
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

    Wait for the first matching delivery, up to five seconds by default.
    Supply expected to filter by the first argument, including false.
    Omit it to accept any arguments. A timeout returns zero values.
    Use table.pack(...).n to distinguish one nil argument from a timeout.
]=]
function Util.yieldUntilSignalFires(signal: RBXScriptSignal, timeout: number?, expected: any?): ...any
    const seconds = timeout or 5
    assert(seconds >= 0 and seconds < math.huge, "[Observable] Expected a finite timeout")
    const waiting = coroutine.running()
    local connection: RBXScriptConnection
    local timer: thread
    local finished = false

    const function finish(timedOut: boolean, ...: any)
        if finished then
            return
        end
        finished = true
        connection:Disconnect()
        if not timedOut then
            task.cancel(timer)
        end
        if coroutine.status(waiting) == "suspended" then
            task.spawn(waiting, ...)
        end
    end

    connection = signal:Connect(function(...)
        if expected == nil or select(1, ...) == expected then
            finish(false, ...)
        end
    end)
    timer = task.delay(seconds, finish, true)
    return coroutine.yield()
end

return Util
