# Fetch Assets Here

[Overview](../README.md) · [The bootloader](bootloader.md) · [Networking with Zap](zap.md)

Which of these islands has a little shack on it?

![Ten island models laid out in Studio. The one with the shack is in the top right.](assets/fah-islands.png)

Now try answering that question with ten models named `Island01` through
`Island10` sitting in `ServerStorage`.

I'm a huge fan of **asset dioramas**. I keep mine in `Workspace.Assets`,
grouped on labelled boards. It keeps things tidy and “the crates in
front of the orange market stall” is a perfectly good way of telling
you which ones I mean.

| A few of the props | The one we're after |
| --- | --- |
| ![Rows of individual props arranged on labelled boards in Studio.](assets/fah-catalogue.png) | ![The Staggered Crate Stack selected among the market stalls and other props.](assets/fah-crate-stack.png) |

## So what's the problem?

I want all ten islands within arm's reach in Studio. If all you want
is a stack of crates, I'd feel a little silly sending you the better
part of the Caribbean.

I could move the whole lot 10,000 studs away from spawn. I'd then
have gone to considerable lengths to make my assets easy to get to,
only to put them 10,000 studs away.

So I use [FAH](../src/Devkit/FAH/init.luau) to put them away at startup
and replicate the ones we need as we go.

## Register the models

In Studio, select the models you want to register and add a tag under
**Properties > Tags**. I use `FAH`. Tag the crate stack as a whole
and leave the board and label alone.

In [`Main.server.luau`](../src/Bootstrap/Main.server.luau), right after
requiring `Devkit`, add this loop.

```lua
const CollectionService = game:GetService("CollectionService")

for _, asset in CollectionService:GetTagged("FAH") do
    Devkit.FAH.registerAsset(asset, true)
end
```

That's it. Give each new model a unique name and tag it. The loop
finds it wherever you put it.

Passing `true` moves the original into `ServerStorage.__assetRegister__`.
The server still holds all ten islands in memory. Roblox doesn't
replicate them from there.

For the diorama, I add `workspace.Assets.Parent = ServerStorage` before
requiring `Devkit` so the boards and labels go away too. To rule out
any initial replication, move `Assets` into `ServerStorage` before
publishing and skip that line. The same loop works either way.

## Asset replication

We've registered ten islands and a stack of crates. Open
`ReplicatedStorage.__AssetPool__` and count how many of them are in
there.

Zero.

Say you click **Preview** on the crates. Once the shop approves the
request, the server makes the model available and sends you its ID
over [Zap](zap.md).

```lua
const assetId = "StaggeredCrateStack"
assert(Devkit.FAH.replicateAsset(assetId), `[CratePreview] Missing {assetId}`)
Network.PreviewReady.Fire(player, assetId)
```

`replicateAsset` copies the template into `ReplicatedStorage.__AssetPool__`
the first time you call it. After that it reuses the same copy. All ten
islands stay in `ServerStorage`.

Your controller can now make a local copy in the `PreviewReady` callback.

```lua
const preview = Devkit.FAH.clonePrefab(assetId)
assert(preview and preview:IsA("Model"), `[CratePreview] Expected model {assetId}`)
```

If you and I are in the same server, **we both get the template**.
Only you get the message to show the preview. When you close it, you
can destroy your copy. The template stays put for the next player.

The message can arrive before the model. `clonePrefab` waits up to
ten seconds for the template and returns `nil` on timeout. Calling it
on the client won't request the asset for you.

<details>
<summary>Try the crate preview in Studio</summary>

Tag an anchored model named `StaggeredCrateStack` and put an anchored
part named `PreviewSpot` in `Workspace` near spawn. Create a
[networked feature](../src/Game/README.md#add-a-networked-feature)
under `src/Game/CratePreview` with these three files.

**Network.zap**

```text
event RequestPreview = {
    from: Client,
    type: Reliable,
    call: SingleAsync,
}

event PreviewReady = {
    from: Server,
    type: Reliable,
    call: SingleAsync,
    data: (AssetId: string.utf8),
}
```

**Service/init.luau**

```lua
--!strict
const Devkit = require(game:GetService("ReplicatedStorage").Devkit)
const FAH = Devkit.FAH
const Network = require(script.Network)
const Service = {}

function Service.onInit()
    Network.RequestPreview.SetCallback(function(player: Player)
        const assetId = "StaggeredCrateStack"
        assert(FAH.replicateAsset(assetId), `[CratePreview] Missing {assetId}`)
        Network.PreviewReady.Fire(player, assetId)
    end)
end

return Service
```

**Controller/init.luau**

```lua
--!strict
const Debris = game:GetService("Debris")
const Devkit = require(game:GetService("ReplicatedStorage").Devkit)
const FAH = Devkit.FAH
const Network = require(script.Network)
const Controller = {}

function Controller.onInit()
    Network.PreviewReady.SetCallback(function(assetId: string)
        const preview = FAH.clonePrefab(assetId)
        assert(preview and preview:IsA("Model"), `[CratePreview] Expected model {assetId}`)

        const spot = workspace:WaitForChild("PreviewSpot", 5)
        assert(spot and spot:IsA("BasePart"), "[CratePreview] Missing PreviewSpot")
        preview:PivotTo(spot.CFrame)
        preview.Parent = workspace
        Debris:AddItem(preview, 5)
    end)
end

function Controller.onReady()
    Network.RequestPreview.Fire()
end

return Controller
```

Run [`Zap.bat`](../Zap.bat), sync and press Play. The crates disappear
after five seconds. Check `ReplicatedStorage.__AssetPool__` and you'll
still see the template. In the shop I'd move `Network.RequestPreview.Fire()`
from `onReady` to the preview button.

</details>

## What if the server needs the island?

For the next round, I can clone `ShackIsland` straight from the registry.

```lua
const island = Devkit.FAH.clonePrefab("ShackIsland", true)
assert(island and island:IsA("Model"), "[Islands] Expected ShackIsland")
island:PivotTo(CFrame.new(0, 0, 0))
island.Parent = workspace
```

Here `true` keeps the template out of the shared pool. Players can see
the island in `Workspace`. They don't need a spare.

[Full FAH documentation](https://github.com/CluelessD3v/FAH)
