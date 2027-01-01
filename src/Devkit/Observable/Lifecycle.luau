--!strict
--[[
    Lifecycle (Shared)
    ==================
    Author: Clueless_Dev (1761758398)
    Updated: 27/01/01

    Each callback receives a plain scope and the object it belongs to.
    Removal cancels suspended setup, cleans the scope and calls any
    function you returned. Store the subscription's stop function if
    you want to end observation before the session ends.
]]

const CollectionService = game:GetService("CollectionService")
const Players = game:GetService("Players")
const CleanupUtil = require(script.Parent.Parent.CleanupUtil)
const Scope = require(script.Parent.Scope)
const Util = require(script.Parent.Util)
type Setup<T> = (CleanupUtil.Scope, T) -> ...Scope.Cleanup?

const Lifecycle = {}

-- Subscribe before taking the snapshot. If a queued addition also appears
-- in the snapshot, the item's existing scope makes the second delivery a no-op.
const function follow<T>(
    added: RBXScriptSignal,
    removed: RBXScriptSignal,
    snapshot: () -> {T},
    setup: Setup<T>
)
    return Scope.bind(function(track, active)
        const mount, remove = Scope.items(track, active)
        const function add(item: T)
            mount(item, false, function(scope)
                return setup(scope, item)
            end)
        end
        track(removed:Connect(function(item)
            remove(item)
        end))
        track(added:Connect(add))
        for _, item in snapshot() do
            add(item)
        end
    end)
end

--[=[
    player
    ======

    Give each player a scope until PlayerRemoving. Existing players can
    yield independently while the rest of the server joins.
]=]
function Lifecycle.player(setup: Setup<Player>)
    return follow(Players.PlayerAdded, Players.PlayerRemoving, function()
        return Players:GetPlayers()
    end, setup)
end

--[=[
    character
    =========

    Follow one player's current character across respawns. The character
    scope ends on removal or replacement, whichever happens first.
]=]
function Lifecycle.character(player: Player, setup: Setup<Model>)
    return Scope.bind(function(track, active)
        const mount, remove = Scope.items(track, active)
        local current: Model? = nil
        const function add(character: Model)
            if character == current or player.Character ~= character then
                return
            end
            current = character
            mount(1, true, function(scope)
                return setup(scope, character)
            end)
        end

        track(player.CharacterRemoving:Connect(function(character)
            if current == character then
                current = nil
                remove(1)
            end
        end))
        track(player.CharacterAdded:Connect(add))
        if player.Character then
            add(player.Character)
        end
    end)
end

--[=[
    appearance
    ==========

    Start once the character's appearance is ready. Removing the
    character ends the wait even if its appearance never loads.
]=]
function Lifecycle.appearance(player: Player, setup: Setup<Model>)
    return Lifecycle.character(player, function(scope, character)
        Util.yieldUntilAppearanceLoaded(character)
        if player.Character == character then
            return setup(scope, character)
        end
    end)
end

--[=[
    child
    =====

    Follow direct children until they leave this parent.
]=]
function Lifecycle.child(parent: Instance, setup: Setup<Instance>)
    return follow(parent.ChildAdded, parent.ChildRemoved, function()
        return parent:GetChildren()
    end, setup)
end

--[=[
    humanoid
    ========

    Follow living Humanoids under the character, including replacements.
    Death ends the scope even when the body stays in the game.
]=]
function Lifecycle.humanoid(character: Model, setup: Setup<Humanoid>)
    return Scope.bind(function(track, active)
        const mount, remove = Scope.items(track, active)
        const function add(child: Instance)
            if not child:IsA("Humanoid") or child.Health <= 0 then
                return
            end
            mount(child, false, function(scope)
                table.insert(scope, child.Died:Once(function()
                    remove(child)
                end))
                return setup(scope, child)
            end)
        end
        track(character.ChildRemoved:Connect(remove))
        track(character.ChildAdded:Connect(add))
        for _, child in character:GetChildren() do
            add(child)
        end
    end)
end

--[=[
    descendant
    ==========

    Follow descendants until they leave this tree.
]=]
function Lifecycle.descendant(parent: Instance, setup: Setup<Instance>)
    return follow(parent.DescendantAdded, parent.DescendantRemoving, function()
        return parent:GetDescendants()
    end, setup)
end

--[=[
    tag
    ===

    Keep one scope per instance while CollectionService reports the tag.
]=]
function Lifecycle.tag(tag: string, setup: Setup<Instance>)
    return follow(CollectionService:GetInstanceAddedSignal(tag), CollectionService:GetInstanceRemovedSignal(tag), function()
        return CollectionService:GetTagged(tag)
    end, setup)
end

--[=[
    tagInstance
    ===========

    Follow a single instance for as long as it carries the tag in the game.
]=]
function Lifecycle.tagInstance(instance: Instance, tag: string, setup: Setup<Instance>)
    return Scope.bind(function(track, active)
        const mount, remove = Scope.items(track, active)
        const function add(other: Instance)
            if other == instance then
                mount(instance, false, function(scope)
                    return setup(scope, instance)
                end)
            end
        end
        track(CollectionService:GetInstanceAddedSignal(tag):Connect(add))
        track(CollectionService:GetInstanceRemovedSignal(tag):Connect(function(other)
            if other == instance then
                remove(instance)
            end
        end))
        if instance:IsDescendantOf(game) and instance:HasTag(tag) then
            add(instance)
        end
    end)
end

--[=[
    team
    ====

    Each team member keeps their scope until they leave the team.
]=]
function Lifecycle.team(team: Team, setup: Setup<Player>)
    return follow(team.PlayerAdded, team.PlayerRemoved, function()
        return team:GetPlayers()
    end, setup)
end

return table.freeze(Lifecycle)
