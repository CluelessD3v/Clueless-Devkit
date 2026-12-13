# Fetch Assets Here

[Overview](../README.md) · [The bootloader](bootloader.md) · [Networking with Zap](zap.md)

[FAH](../src/Devkit/FAH/init.luau) is a little asset registry I wrote.
Give it your assets and it'll tuck them away in `ServerStorage`
for you to retrieve or clone by ID whenever you need them.

That's literally it.

## But... why?

Look, if there's one thing I thoroughly enjoy when working on a game,
it's seeing all the assets I've collected for it laid out in front
of me.

<table>
  <tr>
    <td width="50%"><img src="assets/fah-islands.png" alt="A set of islands laid out side by side on labelled boards in Studio."></td>
    <td width="50%"><img src="assets/fah-catalogue.png" alt="A collection of props grouped by type on display boards in the same place."></td>
  </tr>
</table>

It gives me a sense of progression. Everything's neatly organised
and easy to find. And quite frankly, I think it looks fucking cool.

Now, I'm fairly certain a lot of you share this sentiment, so why
don't we see this more often?

Because it's **fucking cumbersome**.

I always have `StreamingEnabled` on, which means I can't reliably
access my assets from the client if they're sitting somewhere in
`Workspace`.

So where do we usually put them?

`ReplicatedStorage`.

Which is fine! Until you want to make a change to one of them.

You drag it into `Workspace`, make your changes and drag it back
into `ReplicatedStorage`.

Oh, missed something.

Back into `Workspace`.

Back into `ReplicatedStorage`.

In and out, in and out, in and out.

**AHHHHH FUCK THAT.**

And as an added bonus, you've now replicated your entire asset
collection to every player who joins your game.

## So why did I make this?

Because I'm autistic.

And because I firmly believe that a diorama is the superior way of
presenting your assets and it deserves to be viable.

## How does it work?

I keep my dioramas in `Workspace.Assets`. When I want to edit a
model, I edit it right there and leave it alone.

I give all the models I want to register a tag under **Properties > Tags**.
I use `FAH`. You can type `tag:FAH` in Explorer to see what you've
tagged.

![Four models selected under Workspace.Assets.Market in Explorer. The four display boards are unselected.](assets/fah-selected-models.png)

Then, in [`Main.server.luau`](../src/Bootstrap/Main.server.luau),
right after requiring `Devkit`, I do this.

```lua
const CollectionService = game:GetService("CollectionService")
for _, asset in CollectionService:GetTagged("FAH") do
    Devkit.FAH.registerAsset(asset, true)
end
```

Congratulations, you've registered your assets.

There's no science to it. Pass `true` and FAH moves the original into
`ServerStorage.__assetRegister__`. It's literally the same instance.
Leave that argument out and FAH registers a copy instead.

The server still holds all your assets. When you stop the playtest,
everything's right where you left it in Studio.

<details>
<summary>What about the boards and labels?</summary>

I put `workspace.Assets.Parent = ServerStorage` just before requiring
`Devkit`. That puts the whole display away at startup. The loop still
finds the tagged models in `ServerStorage`.

</details>

## Asset retrieval

One particularly convenient side effect of having an asset registry
is that I can reorganise my assets to my heart's content without
breaking half the game because I moved a stupid folder.

FAH uses the asset's name as its ID by default, so give each one a
unique name. Here's how I'd get the original or make a copy on the
server.

```lua
const assetId = "Barrel"
const template = Devkit.FAH.getPrefab(assetId, true)
const copy = Devkit.FAH.clonePrefab(assetId, true)
```

Here `true` means "straight from the registry". Leave it out on the
server and FAH will replicate the template if it hasn't already.

Treat the original as read-only. If you're going to put something
in `Workspace`, use the copy.

## Asset replication

This is where things get a little more interesting.

I can register every asset in the game when the server starts and
wait until someone actually needs one before replicating it.

On the server, that's one line.

```lua
Devkit.FAH.replicateAsset(assetId)
```

FAH puts a copy in `ReplicatedStorage.__AssetPool__`. Ask for it
again and it'll give you the same template.

Anyone in that server can now clone it on their client.

```lua
const copy = Devkit.FAH.clonePrefab("Barrel")
```

On the client, `clonePrefab` waits up to ten seconds by default and
returns `nil` if the template doesn't arrive. Calling it won't
request the asset for you.

As far as asset theft goes, anything you replicate is fair game.
I'd just rather not hand someone my entire collection on the way in.

If you need to guarantee the diorama never reaches a client at join,
move `Assets` into `ServerStorage` **before publishing**. The tag
loop works just the same. You can skip the line that moves the folder
at startup.

## Querying assets

What if I need some information about an asset but have absolutely
no use for the asset itself?

`query` lets you ask the server for properties, attributes and tags
without replicating the models. Say I wanted the `Price` attribute
of everything I tagged earlier.

```lua
const catalogue = Devkit.FAH.query(".FAH", {}, { "Price" }, {})
```

`.FAH` matches the tag. The three lists tell FAH which properties,
attributes and tags to return, in that order. Clients can ask for
other fields too, so keep private data off these models.

Here's what that looks like in a playtest with 400 registered models.
I queried all 400, then replicated one.

| After the query | After `replicateAsset` |
| --- | --- |
| ![The client's ReplicatedStorage with an empty __AssetPool__ folder.](assets/fah-catalogue-pool.png) | ![The same pool now contains just StaggeredCrateStack.](assets/fah-preview-pool.png) |

<details>
<summary>Try it in Studio with a local preview and Zap</summary>

![The stack of crates selected in front of the orange market stall.](assets/fah-crate-stack.png)

With the registration loop in place, tag an anchored model named
`StaggeredCrateStack` with `FAH`. Put an anchored part named `PreviewSpot`
near spawn in `Workspace`, outside of `Assets`.

Give the model a number attribute called `Price` and set it to `75`.
To try the query on its own, run this on the client after startup.

```lua
const Devkit = require(game:GetService("ReplicatedStorage").Devkit)
const catalogue = Devkit.FAH.query(".FAH", {}, { "Price" }, {})
const crates = catalogue.StaggeredCrateStack
if crates then
    print(crates.attributes.Price)
end
```

That prints `75`. The shared pool is still empty.

Now let's replicate the model. If you and I are in the same server,
**we both get the template**. Only you get the [Zap](zap.md) message
to show the preview.

Create a [networked feature](../src/Game/README.md#add-a-networked-feature)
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

[Full FAH documentation](https://github.com/CluelessD3v/FAH)
