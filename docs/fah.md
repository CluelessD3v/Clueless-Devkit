# Fetch Assets Here

[Overview](../README.md) · [The bootloader](bootloader.md) · [Networking with Zap](zap.md)

[FAH](../src/Devkit/FAH/init.luau) is a little library I wrote to
register assets on the server and decide which ones get replicated to
the client and when.

Say I've got 400 items for sale. I can show you what all 400 cost
and wait until you click **Preview** on one of them to send you a
single model.

## Why did I make this?

Because I'm autistic.

I'm also a huge fan of asset dioramas.

<table>
  <tr>
    <td width="50%"><img src="assets/fah-islands.png" alt="A set of islands laid out side by side on labelled boards in Studio."></td>
    <td width="50%"><img src="assets/fah-catalogue.png" alt="A collection of props grouped by type on display boards in the same place."></td>
  </tr>
</table>

Typically, you'd have your assets in `ReplicatedStorage`, scattered
across a handful of services or in an entirely different place.

I like having mine laid out in `Workspace.Assets`. It keeps things tidy
and "the crates in front of the orange market stall" is a perfectly
good way of telling you which ones I mean.

![The stack of crates selected in front of the orange market stall.](assets/fah-crate-stack.png)

I'd also quite like to join the game without loading the whole
fricking thing.

I could move the lot 10,000 studs away from spawn. I'd then have gone
to considerable lengths to make my assets easy to get to, only to put
them 10,000 studs away.

So I leave everything exactly where I want it in Studio and have FAH
put the models away when I press Play.

## How does it work?

Select the models you want to register and give them a tag under
**Properties > Tags**. I use `FAH`. Here I've selected four models
and left the display boards alone. You can type `tag:FAH` in Explorer
to check what you've tagged.

![Four models selected under Workspace.Assets.Market in Explorer. The four display boards are unselected.](assets/fah-selected-models.png)

In [`Main.server.luau`](../src/Bootstrap/Main.server.luau), right
after requiring `Devkit`, I do this.

```lua
const CollectionService = game:GetService("CollectionService")
for _, asset in CollectionService:GetTagged("FAH") do
    Devkit.FAH.registerAsset(asset, true)
end
```

That's it. FAH uses the model's name as its ID by default, so give
each one a unique name. I can now rearrange the entire diorama without
having to fix a single reference to `StaggeredCrateStack`.

Passing `true` moves the original into `ServerStorage.__assetRegister__`.
Leave it out and FAH stores a copy, leaving the original where it was.
The server still holds all 400 models either way.

<details>
<summary>What about the boards and labels?</summary>

I put `workspace.Assets.Parent = ServerStorage` just before requiring
`Devkit`. That puts the whole display away at startup. The loop still
finds the tagged models in `ServerStorage`.

If you want to guarantee none of it replicates when a player joins,
move `Assets` into `ServerStorage` **before publishing** and skip that
line. The same loop works either way.

</details>

## What if I just want the prices?

Give each model a number attribute called `Price`. Let's say the
crates cost `75`. Here's how I'd get the price list in a controller.

```lua
const Devkit = require(game:GetService("ReplicatedStorage").Devkit)
const catalogue = Devkit.FAH.query(".FAH", {}, { "Price" }, {})
const crates = catalogue.StaggeredCrateStack
if crates then
    print(crates.attributes.Price)
end
```

`.FAH` matches everything in the registry with the `FAH` tag. The
three lists tell FAH which properties, attributes and tags to return.
Here we only want the `Price` attribute.

That prints `75`. We've got the entire price list in one trip to the
server. How many models has FAH replicated so far?

Zero.

Clients can ask for other attributes too, so keep private data off
these models.

## Asset replication

You click **Preview** on the crates. Now we need the model, so the
server calls `replicateAsset`.

```lua
Devkit.FAH.replicateAsset("StaggeredCrateStack")
```

Here's what that looks like on the client.

| After looking up 400 prices | After clicking Preview |
| --- | --- |
| ![The client's ReplicatedStorage with an empty __AssetPool__ folder.](assets/fah-catalogue-pool.png) | ![The same pool now contains just StaggeredCrateStack.](assets/fah-preview-pool.png) |

`replicateAsset` puts a copy in `ReplicatedStorage.__AssetPool__`.
Call it again and you get the same template back. The other 399
models can stay where they are.

If you and I are in the same server, **we both get the template**.
Only you get the [Zap](zap.md) message to show the preview. Your
controller then makes a local copy.

```lua
const preview = Devkit.FAH.clonePrefab("StaggeredCrateStack")
```

The message can arrive before the model. On the client, `clonePrefab`
waits up to ten seconds by default and returns `nil` on timeout. It
won't request the model for you.

When you close the preview, destroy your copy. The template stays put
for the next player.

<details>
<summary>Try the crate preview in Studio</summary>

With the registration loop in place, tag an anchored model named
`StaggeredCrateStack` with `FAH`. Put an anchored part named `PreviewSpot`
near spawn in `Workspace`, outside of `Assets`. Create a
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
still see the template. To try it with a button, move
`Network.RequestPreview.Fire()` from `onReady` to the button's `Activated`
callback.

</details>

## What if only the server needs a copy?

Say I'm putting a barrel next to the stall. I can clone it straight
from the registry on the server.

```lua
const barrel = Devkit.FAH.clonePrefab("Barrel", true)
```

Here `true` keeps the template out of the shared pool. Once I put the
barrel in `Workspace`, you can see the barrel. You don't need a spare.

[Full FAH documentation](https://github.com/CluelessD3v/FAH)
