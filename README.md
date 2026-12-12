# Clueless Devkit

Clueless Devkit is a Roblox framework that lets you build games using a
**pure folder-per-feature architecture**.

It's also home to a collection of libraries and utilities I've accumulated
over the years, some of which I've written myself and others I've
shamelessly borrowed from people considerably smarter than me.

## Why another framework?

If you've worked on a few Roblox games, chances are you've come across
something along these lines.

![Studio Explorer with shared modules and remotes in ReplicatedStorage, services in ServerScriptService and controllers in StarterPlayerScripts.](docs/assets/by-type.png)

You've got your services in `ServerScriptService`, your controllers
somewhere under `StarterPlayer` or `ReplicatedStorage` and a handful of
utilities in `ReplicatedStorage`.

Which is fine! I've organised plenty of projects this way myself.

What I find a little odd is that I can tell you exactly where to find
every controller in the game, but if you ask me where the placement
system is, I'll have to point at three different places in Explorer.

Then there's `Shared`. Shared between the client and the server? Several
features? Both? Does anything even use this anymore?

Say I hand you a game you've never worked on and ask you to get rid of
the shop. You'll probably find `ShopService` and `ShopController` fairly
quickly. What about the twenty-odd modules sitting in `Shared`? Which
ones can you get rid of without taking the inventory down with it?

I'd much rather tell you to delete `Shop`.

## Folder-per-feature architecture

I've yet to sit down and think to myself, *"Right, today I'll be working
on all the controllers."*

I'm usually working on a particular feature. I'd like to open one folder
and have everything specific to it sitting right there, down to the
messages the client and server send each other.

If several features use the inventory, give `Inventory` a folder of its
own. And yes, if you've got a button in the lobby that opens the shop,
you'll still have to do something about the button.

## What does that look like?

Here's the same little furniture game laid out by feature.

![ServerStorage.Game in Studio. Inventory, ItemPlacement and Shop each contain their own Service and Controller. Fences is a feature inside ItemPlacement.](docs/assets/game-server.png)

Have a look at `ItemPlacement`. Say I want to put a chair next to the
table. As I move my mouse around, I'd like to see where the chair's
going to end up before I place it.

<table>
  <thead>
    <tr>
      <th align="left">What I see while moving the mouse</th>
      <th align="left">Where the chair ends up</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td width="50%"><img src="docs/assets/placement-preview.jpg" alt="A translucent chair snaps to the grid beside the breakfast table."></td>
      <td width="50%"><img src="docs/assets/placement-result.jpg" alt="The wooden chair sits on the same tile, facing the table."></td>
    </tr>
  </tbody>
</table>

The `Controller` draws the preview. The `Service` checks that I own the
chair, that this is my plot and that I'm allowed to put it there.

Now, which of the two should know how to snap a chair to a grid?

Well, both. Preferably to the same square.

That's what `PlacementSolver` is doing in there. It's a plain ModuleScript
that both can require. I gave it a two-stud grid and tried the same
position on the client and the server. Both snapped `(3.7, 0, 1.8)` to
`(4, 0, 2)` relative to the plot.

It's shared, sure, but the only thing in the entire game that cares
about it is `ItemPlacement`.

You can nest features, too. Dragging out a length of fence is different
enough from placing a chair to warrant its own `Service` and `Controller`.
I'd still go looking for `Fences` under `ItemPlacement`.

By now you may have noticed something a little unorthodox. We've put
the service and the controller right next to each other.

Where exactly do we put the bloody folder?

Put it in `ReplicatedStorage` and everyone gets a copy of our server
code. Put it in `ServerStorage` and the client can't get to its own
controller.

If you paid particularly close attention to the screenshot above,
you'll notice I've gone with the latter.

## Enter the bootloader

[Rojo](default.project.json) puts `src/Game` in `ServerStorage`. That's
where we work on the game, and that's where the server runs its services.

Before any of those services run, the server makes a copy of `Game`.
While the copy is still unparented, it removes every `Service` and
everything underneath it. Once the services have initialised, it puts
what's left in `ReplicatedStorage` for the client.

<table>
  <thead>
    <tr>
      <th align="left">Before Play · What we write</th>
      <th align="left">In Play · What the client gets</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td valign="top"><img src="docs/assets/game-server.png" alt="The original Game in ServerStorage with all four services and their children."></td>
      <td valign="top"><img src="docs/assets/game-client.png" alt="The client sees Game in ReplicatedStorage. PlacementSolver and both placement controllers remain. All services and their children are gone."></td>
    </tr>
  </tbody>
</table>

Have another look at `PlacementSolver`. It's still right next to the
controller on the client and right next to the service on the server.
We can write the exact same line in both.

```lua
const PlacementSolver = require(script.Parent.PlacementSolver)
```

Now look at `GrantItem`. It disappeared along with the service it
belongs to. **If something's private to the server, put it under
`Service`.** Put it beside `Service` and you've sent it to everyone.

Calling it `SuperSecretServerOnlyModule` won't help.

[The bootloader](docs/bootloader.md) goes into what happens when you
press Play, including why you'll see two copies of `Game` on the server.

## How does this compare to a Service/Controller framework?

We still use services and controllers. Here's where I'd go looking for
the code if the preview snapped to the wrong square.

| What I'm looking for | Grouped by type | Grouped by feature |
| --- | --- | --- |
| The preview | `Controllers/ItemPlacementController` | `ItemPlacement/Controller` |
| The grid math | `Shared/PlacementSolver` | `ItemPlacement/PlacementSolver` |
| The final placement | `Services/ItemPlacementService` | `ItemPlacement/Service` |
| The bit specific to fence previews | `Controllers/FenceController` | `ItemPlacement/Fences/Controller` |

There's a perfectly reasonable downside to this. Try searching for
`Service` in a game with fifty features.

I tend to search for the folder instead.

## A word on service gore

Unfortunately, putting things in folders does very little to stop you
from writing this.

```mermaid
flowchart TD
    Loot["LootDropService"] -->|requires| Reward["RewardService"]
    Reward -->|grants XP| XP["ExperienceService"]
    Reward -->|grants an item| Inventory["InventoryService"]
    Inventory -->|looks up the owner| Player["PlayerService"]
    Player -->|loads the collection| Index["IndexService"]
    Index -.->|looks up drop sources| Loot
```

We wanted to give someone a mushroom. We've gone on a lovely little
tour of the codebase and somehow ended up back where we started.

Each arrow here is a `require`. The last one closes the loop because
the index wants to tell you where to find the mushroom. That's a fair
thing to want to know. Requiring the entire loot drop system to find
out is where we've gone a little astray.

I'd put the drop locations in a table both features can read. And
since the loot system already knows who picked up the mushroom, it
can pass the player along when it adds the item, updates the index
and awards XP. Now I can read the whole sequence in one place.

```mermaid
flowchart TD
    Pickup["Player collects a drop"] --> Loot["LootDrops / Service"]
    Loot -->|add the item| Inventory["Inventory / Service"]
    Loot -->|record the discovery| Index["Index / Service"]
    Loot -->|award XP| XP["Experience / Service"]
    Loot -->|where to spawn it| Locations["DropLocations"]
    Index -->|where to find it| Locations
```

The inventory needs to know how to add an item. It has very little
business knowing whether that item came from a monster, a daily reward
or a particularly generous administrator.

## How do I use it?

Let's start with a round system. Make a folder called `Rounds` under
[`src/Game`](src/Game) and put this in `Rounds/Service.luau`.

```lua
--!strict
const Service = {}

function Service.onReady()
    print("Ready to start a round!")
end

return Service
```

Sync with [Rojo](https://rojo.space/docs/v7/getting-started/installation/)
or [build a place](#try-it-in-studio), press Play and check the server
Output. You should see `Ready to start a round!`

That's the entire feature so far. The bootloader found `Service` and
called `onReady` for us. We can leave it at that until we actually
have something for the client to do.

<table>
  <thead>
    <tr>
      <th align="left">Our first round system</th>
      <th align="left">A few rounds later</th>
    </tr>
  </thead>
  <tbody>
    <tr>
      <td valign="top"><img src="docs/assets/rounds-first.png" alt="Rounds starts with a single Service ModuleScript."></td>
      <td valign="top"><img src="docs/assets/rounds-expanded.png" alt="Rounds now has an Intermission feature, a Controller, a Service with MapSelection, two Network modules and shared Settings."></td>
    </tr>
  </tbody>
</table>

Now we'd like to show a timer, pick a map and give everyone a breather
between rounds. The timer gives us a reason to add a `Controller`.
`Settings` can tell both sides how long a round lasts. Only the server
picks the map, so `MapSelection` goes under `Service`.

To give the service children in Rojo, move `Service.luau` to
`Service/init.luau`. You still get a ModuleScript called `Service` in
Studio. [Zap](docs/zap.md) generates the two `Network` modules from a
single `Rounds/Network.zap` file.

I staged the furniture and rounds examples in Studio for this guide.
As for the game that actually ships with the project, I've spared no
expense.

## Try it in Studio

[DiceExample](src/Game/DiceExample) lets you roll a die.

1. Set `Enabled` to `true` in
   [`DiceExample/Service/init.meta.json`](src/Game/DiceExample/Service/init.meta.json).
2. From the project root, run `rojo build default.project.json -o Dice.rbxlx`
   and open `Dice.rbxlx` in Studio. If Rojo is already syncing your
   place, skip this step.
3. Press Play and check the client Output. You should see something
   along the lines of `[DiceExample] You rolled a 4.`

Riveting gameplay.

The generated network modules are checked in, so you can run the
example without installing Zap.

## Read the guide

1. [The bootloader](docs/bootloader.md) covers how the game starts
   and why waiting for a second player can leave the first one staring
   at a blank screen.
2. [Networking with Zap](docs/zap.md) follows one roll from the client
   to the server and back. Then we'll give the die twenty sides.
3. [Fetch Assets Here](docs/fah.md) shows how I lay out my assets in
   `Workspace` and preview a stack of crates without replicating ten
   islands in the process.
4. [Working on a feature](src/Game/README.md) covers nested features,
   [player data](src/Game/README.md#player-data) and the
   [shoulder camera](src/Game/README.md#looking-over-your-shoulder).
