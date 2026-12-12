# Clueless Devkit

Clueless Devkit is a Roblox framework that lets you build a game using a
**pure folder-per-feature architecture**.

Say I hand you a game you've never worked on and ask you to get rid of
the shop. You'll probably find `ShopService` and `ShopController` fairly
quickly. What about the twenty-odd modules sitting in `Shared`? Which
ones belong to the shop? Which ones can you get rid of without taking
the inventory down with it?

I'd much rather tell you to delete `Shop`.

The idea is to keep everything specific to a feature in one folder,
right down to the messages the client and server send each other.
Anything you use elsewhere, like the inventory, has a folder of its
own. If another feature opens the shop, you'll still have to remove
that call.

## What does that look like?

Let's give the shop something to sell. If we were making a game where
you buy furniture and decorate your house, here's how I'd lay out the
shop, the inventory and the placement system in Studio.

<table>
  <thead>
    <tr>
      <th align="left">What we work on</th>
      <th align="left">What the client gets</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td valign="top"><img src="docs/assets/game-server.png" alt="ServerStorage.Game in Studio with Inventory, ItemPlacement and Shop expanded. Shop contains Catalogue, Controller and Service. GrantItem and the server Network are children of Service."></td>
      <td valign="top"><img src="docs/assets/game-client.png" alt="ReplicatedStorage.Game in Studio with the same features. The services and their children are gone. Shop still has Catalogue, Controller and the controller's Network."></td>
    </tr>
  </tbody>
</table>

You only write the one on the left. Rojo puts `src/Game` in
`ServerStorage`. When the server starts, the [bootloader](docs/bootloader.md)
makes a copy, removes **every `Service` and its children** from that
copy, then puts it in `ReplicatedStorage`.

Have a look at `Shop`. Both sides need the `Catalogue` to know what a
chair costs. Only the server needs `GrantItem`, so it lives under
`Service`. Each side has its own `Network` module. We'll get to those
when we cover [Zap](docs/zap.md).

You can also have features within features. `Fences` has its own
`Service` and `Controller` under `ItemPlacement`.

I trust you know what to do if you ever want to get rid of the fences.

## How do I use it?

Let's build the shop. A feature can have a `Service` for the server,
a `Controller` for the client, or both. They're ordinary ModuleScripts.

For now all we want to do is display the price of a chair, so we can
leave the service out. Make a `Shop` folder under [`src/Game`](src/Game)
and put this in `Shop/Catalogue.luau`.

```lua
--!strict
return table.freeze({ chair = 50 })
```

Now add `Shop/Controller.luau`.

```lua
--!strict
const Catalogue = require(script.Parent.Catalogue)
const Controller = {}

function Controller.onReady()
    print(`A chair costs {Catalogue.chair} coins.`)
end

return Controller
```

Sync the project with [Rojo](https://rojo.space/docs/v7/getting-started/installation/)
or [build a place](#try-it-in-studio) and press Play. You should see
`A chair costs 50 coins.` in the client Output. The bootloader found
`Controller` and called `onReady` for you.

At some point we'd like the player to actually buy the chair. The server
can require the same catalogue, look up the price itself and check the
player's balance. Here's how the shop might look once we've added
[networking with Zap](docs/zap.md).

| File under `src/Game/Shop/` | What goes in it |
| --- | --- |
| `Catalogue.luau` | The items we sell and their prices. |
| `Service/init.luau` | Check the player's balance and handle the purchase. |
| `Service/GrantItem.luau` | Give the player the item. Only the server can require this. |
| `Controller/init.luau` | Draw the catalogue and ask to buy the selected item. |
| `Network.zap` | Describe the purchase request and the reply. |

We've moved `Controller.luau` to `Controller/init.luau` so it can have
a generated `Network` child. Rojo still gives us a ModuleScript named
`Controller`. The path to `Catalogue` stays exactly the same.

The service can now call `require(script.GrantItem)`. Put `GrantItem.luau`
**beside** `Service` and you've sent it to everyone. Calling it
`GrantItemServer.luau` won't help.

## How does this compare to a Service/Controller framework?

We still use Services and Controllers. The server decides whether you
can buy the chair. The client draws the shop and asks to buy it. What
changes is where you go looking for the code.

| What you're looking for | Grouped by module type | Grouped by feature |
| --- | --- | --- |
| Purchase logic | `Services/ShopService` | `Shop/Service` |
| Shop UI | `Controllers/ShopController` | `Shop/Controller` |
| Prices | `Configs/ShopCatalogue` | `Shop/Catalogue` |
| Messages | `Network/Shop.zap` | `Shop/Network.zap` |

Grouping by type is handy when you want to browse all the services in
a game. Most of the time I'm trying to figure out why I paid for a chair
twice and still don't own a chair. I'd like to have both ends of that
transaction open side by side.

The downside is that every service is called `Service`. Search by folder
name when you're looking for one in particular. It's also why the
bootloader includes the full path when a hook fails.

## Try it in Studio

[DiceExample](src/Game/DiceExample) is a small feature that comes with
the project. The client asks to roll a die, the server rolls it and the
client prints the result. It's disabled by default.

1. To include the dice example, set `Enabled` to `true` in
   [`DiceExample/Service/init.meta.json`](src/Game/DiceExample/Service/init.meta.json).
2. From the root of your local copy, run
   `rojo build default.project.json -o Dice.rbxlx`. If Rojo is already
   syncing your place, skip the build.
3. Open `Dice.rbxlx` or use the synced place. Press Play in Studio and
   check the client Output. With the example enabled, you should see
   something along the lines of `[DiceExample] You rolled a 4.`

The generated network modules are checked in. You can play the example
without installing Zap.

## Read the guide

1. [The bootloader](docs/bootloader.md) explains how two scripts start
   the whole game and what keeps your services off the client.
2. [Networking with Zap](docs/zap.md) follows one roll from the client
   to the server and back. Then we'll give the die twenty sides.
3. [Fetch Assets Here](docs/fah.md) shows how I lay out the assets in
   `Workspace` and use `Devkit.FAH` to preview a stack of crates without
   replicating ten islands in the process.
4. [Working on a feature](src/Game/README.md) covers nested features,
   [player data](src/Game/README.md#player-data) and the
   [shoulder camera](src/Game/README.md#looking-over-your-shoulder).
