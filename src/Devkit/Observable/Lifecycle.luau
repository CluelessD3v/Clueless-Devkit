--!strict
--[[
    Lifecycle (Shared)
    ==================
    Author: Clueless_Dev (1761758398)
    Updated: 27/01/01

    Pass a bin and a callback to follow each matching object, including
    those already present. The callback gets a child bin that ends when
    the object leaves. Empty the owner's bin to stop watching all of them.
    Setup can yield. Removal cancels suspended setup. Put any independent
    connections or tasks you create in the child bin.
]]

const CollectionService = game:GetService("CollectionService")
const Players = game:GetService("Players")
const CleanupUtil = require(script.Parent.Parent.CleanupUtil)
const Scope = require(script.Parent.Scope)
const Util = require(script.Parent.Util)
type Bin = CleanupUtil.RCleanupBin
type Setup<T> = (Bin, T) -> ()

const Lifecycle = {}

-- Subscribe before taking the snapshot. If a queued addition also appears
-- in the snapshot, the item's existing bin makes the second delivery a no-op.
const function follow<T>(
    owner: Bin,
    added: RBXScriptSignal,
    removed: RBXScriptSignal,
    snapshot: () -> {T},
    setup: Setup<T>
)
    Scope.bind(owner, function(track, active)
        const mount, remove = Scope.items(track, active)
        const function add(item: T)
            mount(item, false, function(bin)
                setup(bin, item)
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

    Give each player a bin until PlayerRemoving. Existing players can
    yield independently while the rest of the server joins.
]=]
function Lifecycle.player(owner: Bin, setup: Setup<Player>)
    follow(owner, Players.PlayerAdded, Players.PlayerRemoving, function()
        return Players:GetPlayers()
    end, setup)
end

--[=[
    character
    =========

    Follow one player's current character across respawns. The character
    bin ends on removal or replacement, whichever happens first.
]=]
function Lifecycle.character(owner: Bin, player: Player, setup: Setup<Model>)
    Scope.bind(owner, function(track, active)
        const mount, remove = Scope.items(track, active)
        local current: Model? = nil
        const function add(character: Model)
            if character == current or player.Character ~= character then
                return
            end
            current = character
            mount(1, true, function(bin)
                setup(bin, character)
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
function Lifecycle.appearance(owner: Bin, player: Player, setup: Setup<Model>)
    Lifecycle.character(owner, player, function(bin, character)
        Util.yieldUntilAppearanceLoaded(character)
        if player.Character == character then
            setup(bin, character)
        end
    end)
end

--[=[
    child
    =====

    Follow direct children until they leave this parent.
]=]
function Lifecycle.child(owner: Bin, parent: Instance, setup: Setup<Instance>)
    follow(owner, parent.ChildAdded, parent.ChildRemoved, function()
        return parent:GetChildren()
    end, setup)
end

--[=[
    humanoid
    ========

    Follow living Humanoids under the character, including replacements.
    Death ends the bin even when the body stays in the game.
]=]
function Lifecycle.humanoid(owner: Bin, character: Model, setup: Setup<Humanoid>)
    Scope.bind(owner, function(track, active)
        const mount, remove = Scope.items(track, active)
        const function add(child: Instance)
            if not child:IsA("Humanoid") or child.Health <= 0 then
                return
            end
            mount(child, false, function(bin)
                table.insert(bin, child.Died:Once(function()
                    remove(child)
                end))
                setup(bin, child)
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
function Lifecycle.descendant(owner: Bin, parent: Instance, setup: Setup<Instance>)
    follow(owner, parent.DescendantAdded, parent.DescendantRemoving, function()
        return parent:GetDescendants()
    end, setup)
end

--[=[
    tag
    ===

    Keep one bin per instance while CollectionService reports the tag.
]=]
function Lifecycle.tag(owner: Bin, tag: string, setup: Setup<Instance>)
    follow(owner, CollectionService:GetInstanceAddedSignal(tag), CollectionService:GetInstanceRemovedSignal(tag), function()
        return CollectionService:GetTagged(tag)
    end, setup)
end

--[=[
    tagInstance
    ===========

    Follow a single instance for as long as it carries the tag in the game.
]=]
function Lifecycle.tagInstance(owner: Bin, instance: Instance, tag: string, setup: Setup<Instance>)
    Scope.bind(owner, function(track, active)
        const mount, remove = Scope.items(track, active)
        const function add(other: Instance)
            if other == instance then
                mount(instance, false, function(bin)
                    setup(bin, instance)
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

    Each team member keeps their bin until they leave the team.
]=]
function Lifecycle.team(owner: Bin, team: Team, setup: Setup<Player>)
    follow(owner, team.PlayerAdded, team.PlayerRemoved, function()
        return team:GetPlayers()
    end, setup)
end

return table.freeze(Lifecycle)
