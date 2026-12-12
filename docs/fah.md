# Fetch Assets Here

[Overview](../README.md) · [The bootloader](bootloader.md) · [Networking with Zap](zap.md)

Which of these islands has a little shack on it?

![Ten island models laid out in Studio. The one with the shack is in the top right.](assets/fah-islands.png)

Now try answering that question with ten models named `Island01` through
`Island10` sitting in `ServerStorage`.

This is why I'm a huge fan of **asset dioramas**.

Some people keep a separate place for their assets. Others put the
whole lot in `ReplicatedStorage` or scatter them across half a dozen
services. Personally, I like having them laid out in `Workspace`, in
the same place I'm building the game.

I keep the islands together, group the props on labelled boards and
tuck the whole thing under `Workspace.Assets`. It keeps things tidy
and I can fly over, move a palm tree six inches to the left and get
on with my day.

It also means that “the stack of crates in front of the orange market
stall” is a perfectly good way of telling you which asset I mean.

| A few of the props | The one we're after |
| --- | --- |
| ![Rows of individual props arranged on labelled boards in Studio.](assets/fah-catalogue.png) | ![The Staggered Crate Stack selected among the market stalls and other props.](assets/fah-crate-stack.png) |

## So what's the problem?

I want every asset in the game within arm's reach while I'm working.
You shouldn't have to load a single one of them when you join just
because I happen to like asset dioramas.

I could move the whole lot 10,000 studs away from spawn. I'd then
have gone to considerable lengths to make my assets easy to get to,
only to put them 10,000 studs away.

With [instance streaming](https://create.roblox.com/docs/workspace/streaming)
enabled, distant parts can stay off the client until you get close
enough. With streaming off, distance alone won't keep them off the
client. Either way, the entire display is still sitting in the world.

So I move it into [`ServerStorage`](https://create.roblox.com/docs/reference/engine/classes/ServerStorage)
when the server starts. Does the server still have all ten islands in
memory? Yes. The difference is that they're out of the world and Roblox
doesn't replicate them to clients from there.

[FAH](../src/Devkit/FAH/init.luau) lets me register the models by name
and choose which ones to replicate as the game needs them. It's
included in the Devkit as `Devkit.FAH`.

Now, if all you wanted was a stack of crates, I'd feel a little silly
sending you the better part of the Caribbean.

## Put the assets away before the game starts

Open the place you're syncing with Rojo and make a folder called
`Assets` in `Workspace`. The models live in your place. If you're
following along with a fresh copy of the Devkit, a couple of models
made out of anchored parts will do.

| Folder | Contents |
| --- | --- |
| `Assets/Islands` | One model per island. Let's call the one with the shack `ShackIsland`. |
| `Assets/Props` | One model per prop, including `StaggeredCrateStack`. |
| `Assets/Display` | The boards and labels I use to lay everything out in Studio. |

Keep the crate stack together as one model. Register the entire board
and you'll get a very informative plaque with every purchase.

FAH doesn't scan `Workspace` for you. I register the assets in
[`Main.server.luau`](../src/Bootstrap/Main.server.luau) before the
services start. Replace the line that requires `Devkit` with the
following. Both storage services are already defined above it.

```lua
const assets = workspace:FindFirstChild("Assets")
assert(assets and assets:IsA("Folder"), "[Assets] Expected Workspace.Assets")
assets.Parent = ServerStorage

const Devkit = require(ReplicatedStorage.Devkit)
const FAH = Devkit.FAH

for _, groupName in { "Islands", "Props" } do
    const group = assets:FindFirstChild(groupName)
    assert(group and group:IsA("Folder"), `[Assets] Missing {groupName}`)

    for _, asset in group:GetChildren() do
        assert(not FAH.isAssetRegistered(asset.Name), `[Assets] Duplicate {asset.Name}`)
        FAH.registerAsset(asset, true)
    end
end
```

We move the whole display out of the world first, then register each
island and prop individually. The boards stay behind in
`ServerStorage.Assets`. Stop Play and everything's back where you left
it in Studio.

The `true` in `registerAsset(asset, true)` tells FAH to move the
original into `ServerStorage.__assetRegister__`. Leave it out and
you'll keep a second copy of every model.

By default FAH uses the model's name as its ID. The folders are for us,
so two models called `Crate` in different folders would still have the
same ID. That's what the duplicate check catches.

One caveat with `Workspace` is that Roblox can start replicating its
contents before your startup code runs. If you need to rule that out,
move `Assets` to `ServerStorage` before publishing, look it up there
and drop the `assets.Parent = ServerStorage` line.

## All I wanted was a crate

Let's give the player a local preview. To try this, anchor the parts
in `StaggeredCrateStack` and put an anchored part called `PreviewSpot`
directly under `Workspace`, near spawn. That's where we'll put the
model's pivot.

Make a [networked feature](../src/Game/README.md#add-a-networked-feature)
called `CratePreview` under `src/Game`. Put these two events in
`CratePreview/Network.zap` and run [`Zap.bat`](../Zap.bat) once both
`init.luau` files exist.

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

In `CratePreview/Service/init.luau` the server chooses the model. In a
shop, this is where you'd check which items the player can preview.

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

Those last two calls have different audiences. `replicateAsset` puts
one template in `ReplicatedStorage.__AssetPool__`. **Everyone in this
server gets that template**, including players who join later. Calling
it again reuses the same copy. `PreviewReady.Fire(player, assetId)`
tells only the player who asked to display it.

Here's `CratePreview/Controller/init.luau`.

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

Press Play and the crates should appear for five seconds. For the sake
of the example, every client asks for a preview in `onReady`. In the
shop I'd move `Network.RequestPreview.Fire()` into the button's click
handler. If nobody clicks it, the crates stay in `ServerStorage`.

The message can arrive before the model. On the client, `clonePrefab`
waits up to ten seconds for the template and returns `nil` if it times
out. Calling it on its own won't ask the server to replicate anything.

Once the crates disappear, look in `ReplicatedStorage.__AssetPool__`.
There's still a crate stack in there. We destroyed our preview. FAH
keeps the template around for the next one. If we call `replicateAsset`
inside the registration loop, we've just sent everyone the whole
fricking game.

## What if the server needs the island?

Say we've picked the island with the shack for the next round. The
server can put it straight into the world. Here's what I'd do in the
round service, with `FAH` set to `Devkit.FAH` as before.

```lua
const island = FAH.clonePrefab("ShackIsland", true)
assert(island and island:IsA("Model"), "[Islands] Expected ShackIsland")
island:PivotTo(CFrame.new(0, 0, 0))
island.Parent = workspace
```

Here `true` means **clone directly from the server registry**. Leave
it out on the server and FAH will put a template in the shared pool
if one isn't there already. Players can see the island you placed in
`Workspace` through normal Roblox replication. They don't need a spare
island in `ReplicatedStorage` as well.

For custom IDs, querying metadata without sending the models and
refreshing templates, see the [full FAH guide](https://github.com/CluelessD3v/FAH).
